import 'dart:async';
import 'package:camera/camera.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'local_db.dart';
import 'repo.dart';

typedef OnStep = void Function(String key, String text, bool? ok);
typedef OnCamera = void Function(CameraController? c);

/// SOS logic: message + location + 3 photos, all in parallel, retrying when the connection is weak.
class SosService {
  static const message = 'أنا بخير، محتاج التواصل معكم';
  static Timer? _live;

  static Future<bool> _retry(Future<dynamic> Function() f,
      {int tries = 24, void Function()? onFirstFail}) async {
    for (var i = 0; i < tries; i++) {
      try {
        await f();
        return true;
      } catch (_) {
        if (i == 0) onFirstFail?.call();
        await Future.delayed(const Duration(seconds: 5));
      }
    }
    return false;
  }

  static Future<Position?> _lastKnown() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  static Future<Position?> _current() async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
      return await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 8)));
    } catch (_) {
      return null;
    }
  }

  static Future<void> _send(String id, Position? p) => sb.rpc('send_sos', params: {
        'p_id': id,
        'p_lat': p?.latitude,
        'p_lng': p?.longitude,
        'p_acc': p?.accuracy,
      });

  static void stopLive() {
    _live?.cancel();
    _live = null;
  }

  /// Live location: update every 10 seconds for 5 minutes (while the app is open)
  static void _startLive(String id) {
    stopLive();
    var n = 0;
    _live = Timer.periodic(const Duration(seconds: 10), (t) async {
      if (++n > 30) {
        t.cancel();
        return;
      }
      final p = await _current();
      if (p != null) {
        try {
          // update-only: if the parent deleted this alert, stop instead of re-creating it
          final r = await sb.rpc('sos_live', params: {
            'p_id': id,
            'p_lat': p.latitude,
            'p_lng': p.longitude,
            'p_acc': p.accuracy,
          });
          if (r == false) t.cancel();
        } catch (_) {}
      }
    });
  }

  /// 3 consecutive photos with the back camera
  static Future<List<XFile>> _capture(OnStep onStep, OnCamera onCamera) async {
    final shots = <XFile>[];
    CameraController? c;
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        onStep('cam', 'لا توجد كاميرا في الجهاز', false);
        return shots;
      }
      final desc = cams.firstWhere((x) => x.lensDirection == CameraLensDirection.back,
          orElse: () => cams.first);
      c = CameraController(desc, ResolutionPreset.medium, enableAudio: false);
      await c.initialize();
      onCamera(c);
      for (var i = 0; i < 3; i++) {
        final f = await c.takePicture();
        shots.add(f);
        onStep('cam', 'تم التقاط ${i + 1} من 3 صور', i == 2 ? true : null);
        // a real pause so the three photos are different shots
        if (i < 2) await Future.delayed(const Duration(milliseconds: 2500));
      }
    } catch (_) {
      onStep('cam', 'تعذر تشغيل الكاميرا. اسمح بإذن الكاميرا من إعدادات التطبيق', false);
    } finally {
      onCamera(null);
      await Future.delayed(const Duration(milliseconds: 150));
      try {
        await c?.dispose();
      } catch (_) {}
    }
    return shots;
  }

  static Future<void> _upload(String id, List<XFile> shots, OnStep onStep) async {
    final uid = Repo.uid;
    final paths = <String>[];
    onStep('up', 'جاري رفع الصور...', null);
    for (var i = 0; i < shots.length; i++) {
      final bytes = await shots[i].readAsBytes();
      final path = '$uid/$id-${i + 1}.jpg';
      final ok = await _retry(() => sb.storage.from('sos-photos').uploadBinary(path, bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true)));
      if (!ok) {
        onStep('up', 'تعذر رفع الصور الآن', false);
        return;
      }
      paths.add(path);
      await _retry(() => sb.rpc('sos_add_photos', params: {'p_id': id, 'p_photos': paths}));
      onStep('up', 'تم إرسال ${paths.length} من ${shots.length} صور',
          paths.length == shots.length ? true : null);
    }
  }

  static Future<void> trigger({required OnStep onStep, required OnCamera onCamera}) async {
    final id = newUuid();
    stopLive();

    // 1) The message immediately, with the last known location
    final last = await _lastKnown();
    final msgDone = _retry(() => _send(id, last),
            onFirstFail: () => onStep('msg', 'لا يوجد إنترنت، سنعيد الإرسال تلقائياً', null))
        .then((ok) {
      onStep('msg', ok ? 'أُرسلت رسالتك: «$message»' : 'تعذر إرسال الرسالة، تأكد من الإنترنت', ok);
      return ok;
    });

    // 2) The precise location in parallel
    final locDone = () async {
      final p = await _current();
      if (p == null) {
        onStep('loc', 'تعذر تحديد الموقع. فعّل GPS', false);
        return;
      }
      await msgDone;
      final ok = await _retry(() => _send(id, p));
      onStep('loc', ok ? 'تم إرسال موقعك (±${p.accuracy.round()} م) ويتجدد كل 10 ثواني' : 'تعذر إرسال الموقع', ok);
      if (ok) _startLive(id);
    }();

    // 3) The camera in parallel
    final shots = await _capture(onStep, onCamera);

    // 4) Upload photos after the message arrives
    if (shots.isEmpty) {
      onStep('up', 'لا توجد صور للإرسال', false);
    } else if (await msgDone) {
      await _upload(id, shots, onStep);
    } else {
      onStep('up', 'لم تُرسل الصور لأن الرسالة لم تصل', false);
    }
    await locDone;
  }
}
