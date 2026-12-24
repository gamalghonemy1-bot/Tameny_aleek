import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';
import 'local_db.dart';
import 'repo.dart';

class _Fix {
  final double lat;
  final double lng;
  final double acc;
  final double? speed; // m/s, null when unknown
  const _Fix(this.lat, this.lng, this.acc, [this.speed]);
}

/// Current position: a fresh GPS reading, or the location the system reported with the event.
Future<_Fix?> _currentFix({Location? hint}) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  try {
    // Android uses the fused provider (GPS + Wi-Fi + cell towers) when Google Play services exist.
    final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 12)));
    await LocalDb.setMeta('fix_info', '$now|${p.accuracy}|gps');
    return _Fix(p.latitude, p.longitude, p.accuracy, p.speed >= 0 ? p.speed : null);
  } catch (_) {}
  // Weak signal / no fresh GPS: use the system's last known position if it is recent.
  try {
    final l = await Geolocator.getLastKnownPosition();
    if (l != null && now - l.timestamp.millisecondsSinceEpoch < 300000 && l.accuracy <= 100) {
      await LocalDb.setMeta('fix_info', '$now|${l.accuracy}|last');
      return _Fix(l.latitude, l.longitude, l.accuracy, l.speed >= 0 ? l.speed : null);
    }
  } catch (_) {}
  if (hint != null) {
    await LocalDb.setMeta('fix_info', '$now|150|hint');
    return _Fix(hint.latitude, hint.longitude, 150);
  }
  await LocalDb.setMeta('fix_info', '$now|-1|none');
  return null;
}

/// Kalman smoothing of the position: a weighted average where accurate fixes count more.
/// When the phone is (almost) still the filter trusts its old estimate more, so GPS wander
/// while standing in one place is flattened. Restarts when the last estimate is older than 2 min.
Future<_Fix> _smooth(_Fix f) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final still = f.speed != null && f.speed! < 0.6;
  final q = still ? 0.3 : 3.0; // process noise, m/s
  final acc = math.max(f.acc, 3.0);
  try {
    final p = ((await LocalDb.getMeta('kf')) ?? '').split('|');
    if (p.length == 4) {
      final lat0 = double.tryParse(p[0]);
      final lng0 = double.tryParse(p[1]);
      final v0 = double.tryParse(p[2]);
      final ts = int.tryParse(p[3]);
      if (lat0 != null && lng0 != null && v0 != null && ts != null) {
        final dt = (now - ts) / 1000.0;
        if (dt > 0 && dt <= 120) {
          final v1 = v0 + dt * q * q;
          final k = v1 / (v1 + acc * acc);
          final la = lat0 + k * (f.lat - lat0);
          final ln = lng0 + k * (f.lng - lng0);
          final v2 = (1 - k) * v1;
          await LocalDb.setMeta('kf', '$la|$ln|$v2|$now');
          return _Fix(la, ln, math.max(math.sqrt(v2), 5.0), f.speed);
        }
      }
    }
  } catch (_) {}
  await LocalDb.setMeta('kf', '${f.lat}|${f.lng}|${acc * acc}|$now');
  return f;
}

/// BSSID (router id) of the Wi-Fi network the phone is connected to, or null.
Future<String?> _currentBssid() async {
  try {
    final b = (await NetworkInfo().getWifiBSSID())?.trim().toLowerCase();
    if (b == null || b.isEmpty || b == '02:00:00:00:00:00' || b == 'null') return null;
    return b;
  } catch (_) {
    return null;
  }
}

/// Rejects physically impossible jumps (GPS drift / multipath): a fix far from the last trusted
/// one that would need more than ~60 m/s (216 km/h) is ignored. After 5 minutes any fix is accepted.
Future<_Fix?> _sane(_Fix? f) async {
  if (f == null) return null;
  final now = DateTime.now().millisecondsSinceEpoch;
  try {
    final raw = await LocalDb.getMeta('trusted_fix');
    final p = (raw ?? '').split('|');
    if (p.length >= 4) {
      final lat = double.tryParse(p[0]);
      final lng = double.tryParse(p[1]);
      final acc = double.tryParse(p[2]);
      final ts = int.tryParse(p[3]);
      if (lat != null && lng != null && acc != null && ts != null) {
        final dt = (now - ts) / 1000.0;
        if (dt > 0 && dt <= 300) {
          final d = Geolocator.distanceBetween(lat, lng, f.lat, f.lng);
          // A phone that reports "not moving" cannot have moved 100+ m in a few minutes: drift.
          final still = f.speed != null && f.speed! < 0.5;
          if (d > acc + f.acc + 60 * dt + 150 || (still && d > math.max(100.0, acc + f.acc + 50))) {
            await LocalDb.setMeta('jump_rejected', '$now|${d.round()}|${dt.round()}');
            await _log('قراءة مرفوضة: قفزة ${d.round()} م في ${dt.round()} ث');
            return null;
          }
        }
      }
    }
  } catch (_) {}
  await LocalDb.setMeta('trusted_fix', '${f.lat}|${f.lng}|${f.acc}|$now');
  return _smooth(f);
}

/// Dwell time before a change decided by GPS is recorded: arriving is cheap, LEAVING needs more proof.
const _dwellMs = 12000;
const _exitDwellMs = 40000;
int _recheckMs = 14000; // how long _reconcileConfirmed waits before the second look

/// Last 25 decisions, kept so the reason behind any event can be read on the child's screen.
Future<void> _log(String m) async {
  try {
    final old =
        ((await LocalDb.getMeta('dlog')) ?? '').split('\n').where((e) => e.isNotEmpty).toList();
    old.add('${DateTime.now().toIso8601String().substring(11, 19)} $m');
    await LocalDb.setMeta('dlog', (old.length > 25 ? old.sublist(old.length - 25) : old).join('\n'));
  } catch (_) {}
}

/// Samples the accelerometer for 3 s. true = the phone is lying still, false = it is moving,
/// null = unknown (sensor unavailable): unknown never blocks anything.
Future<bool?> _isStill() async {
  try {
    final samples = <double>[];
    final sub = userAccelerometerEventStream(samplingPeriod: const Duration(milliseconds: 100))
        .listen((e) => samples.add(math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z)));
    await Future.delayed(const Duration(seconds: 3));
    await sub.cancel();
    if (samples.length < 10) return null;
    final rms = math.sqrt(samples.map((v) => v * v).reduce((a, b) => a + b) / samples.length);
    return rms < 0.15;
  } catch (_) {
    return null;
  }
}

/// Reconciles, and when a change is still waiting for confirmation (ENTERING / EXITING),
/// waits a few seconds, takes a new fix and checks again.
Future<void> _reconcileConfirmed({_Fix? fix, Map<String, String> hints = const {}}) async {
  final again = await _reconcile(fix: fix, hints: hints);
  if (again) {
    await Future.delayed(Duration(milliseconds: _recheckMs));
    final f2 = await _currentFix();
    await _reconcile(fix: f2, hints: hints);
  }
}

/// The heart of detection. It decides, for EVERY place, whether the child is inside or outside,
/// and records an event only when the state really changes.
///  - A reliable GPS fix (accuracy <= 100 m) wins over the system's hint:
///      inside when distance <= radius, outside when distance >= radius + margin,
///      and in between (the boundary zone) nothing changes (hysteresis against GPS jitter).
///  - In the boundary zone, or without a reliable fix, the system's report decides.
///  - Because every place is re-evaluated each time, a missed event is repaired by the next one.
Future<bool> _reconcile({_Fix? fix, Map<String, String> hints = const {}}) async {
  final owner = await LocalDb.owner();
  if (owner == null) return false;
  fix = await _sane(fix);
  var needsRecheck = false;
  final bssid = await _currentBssid();
  final places = await LocalDb.allPlaces();
  if (fix != null) {
    // Remembered so the parent can see where the child is now (uploaded by pushLastLocation)
    await LocalDb.setMeta(
        'last_fix', '${fix.lat}|${fix.lng}|${fix.acc}|${DateTime.now().millisecondsSinceEpoch}');
  }
  for (final pl in places) {
    final id = pl['id'] as String;
    final name = (pl['name'] as String?) ?? 'مكان';
    final lat = (pl['lat'] as num?)?.toDouble();
    final lng = (pl['lng'] as num?)?.toDouble();
    final radius = (pl['radius'] as num?)?.toDouble();
    if (lat == null || lng == null || radius == null) continue;

    final wasInside = await LocalDb.insideState(id);
    final f = fix;
    double? dist;
    bool? target; // true = inside, false = outside, null = undecided
    var viaFix = false;
    if (f != null) {
      dist = Geolocator.distanceBetween(lat, lng, f.lat, f.lng);
      // Small places need a sharper fix: a 20 m place cannot be judged with a 90 m error.
      final gate = radius < 100 ? math.max(radius, 30.0) : 100.0;
      if (f.acc <= gate) {
        final margin = math.max(40.0, 2 * f.acc);
        // Arriving is judged with the uncertainty of the reading in mind: a fix that says
        // "just outside" but may be off by its own accuracy counts as inside (a missed arrival
        // is worse than an early one). The band is always narrower than the leaving margin.
        if (dist <= radius + math.min(f.acc, 50.0)) {
          target = true;
          viaFix = true;
        } else if (dist >= radius + margin) {
          target = false;
          viaFix = true;
        }
      }
    }
    if (target == null) {
      final h = hints[id];
      if (h == 'ENTER') target = true;
      if (h == 'EXIT') {
        if (wasInside == true) {
          // The system's own geofence drifts with the same weak network location, so an EXIT
          // report alone never records a departure: it only asks for a fresh, reliable look.
          needsRecheck = true;
          _recheckMs = 20000;
          await _log('EXIT من النظام لـ $name تجاهلته (لا قراءة موثوقة)');
        } else {
          target = false;
        }
      }
    }

    // Wi-Fi of the place: connected to its router = inside, whatever the GPS says.
    final savedWifi = await LocalDb.getMeta('wifi_$id');
    if (bssid != null && savedWifi != null && savedWifi.isNotEmpty && savedWifi == bssid) {
      target = true;
      viaFix = false;
    }

    // Dwell: a GPS-decided change is only recorded once it is seen again after _dwellMs
    // (pending = ENTERING / EXITING). The pending mark expires after 10 minutes.
    final pk = 'pend_$id';
    if (viaFix && target != null && target != wasInside) {
      final want = target;
      final dwell = want ? _dwellMs : _exitDwellMs;
      final now = DateTime.now().millisecondsSinceEpoch;
      final p = ((await LocalDb.getMeta(pk)) ?? '').split('|');
      int? first;
      if (p.length == 2 && p[0] == (want ? '1' : '0')) first = int.tryParse(p[1]);
      if (first == null || now - first > 600000) {
        await LocalDb.setMeta(pk, '${want ? 1 : 0}|$now');
        needsRecheck = true;
        _recheckMs = want ? _dwellMs + 2000 : _exitDwellMs + 2000;
        await _log('${want ? 'دخول' : 'خروج'} محتمل لـ $name (بُعد ${dist?.round()} م، دقة ±${f?.acc.round()}) بانتظار التأكيد');
        target = null;
      } else if (now - first < dwell) {
        needsRecheck = true;
        _recheckMs = dwell - (now - first) + 2000;
        target = null;
      } else {
        await LocalDb.setMeta(pk, '');
        // Leaving while the phone lies perfectly still, and only a little way outside = GPS drift.
        if (!want && wasInside == true && dist != null && dist < radius + 500) {
          final still = await _isStill();
          if (still == true) {
            await _log('خروج لـ $name مرفوض: الجهاز ثابت (بُعد ${dist.round()} م) = انحراف GPS');
            target = null;
          }
        }
      }
    } else if (viaFix && (await LocalDb.getMeta(pk) ?? '').isNotEmpty) {
      await LocalDb.setMeta(pk, '');
    }

    bool? nowInside = wasInside;
    if (target == true && wasInside != true) {
      await LocalDb.addEvent(id, name, 'ENTER', f?.lat, f?.lng);
      await _log('وصل $name (بُعد ${dist?.round()} م، دقة ±${f?.acc.round()}، ${viaFix ? 'GPS' : 'نظام/واي فاي'})');
      nowInside = true;
    } else if (target == false) {
      if (wasInside == true) {
        await LocalDb.addEvent(id, name, 'EXIT', f?.lat, f?.lng);
        await _log('غادر $name (بُعد ${dist?.round()} م، دقة ±${f?.acc.round()}، ${viaFix ? 'GPS' : 'نظام'})');
      }
      nowInside = false;
    }
    await LocalDb.setInside(id, nowInside, dist, f?.acc);
  }
  return needsRecheck;
}

/// Uploads unsynced events right away, even when the app is closed (if there is internet).
/// The result is stored so the child's screen can show whether background upload works.
Future<void> _backgroundSync() async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey)
          .timeout(const Duration(seconds: 15));
    } catch (_) {}
    final owner = await LocalDb.owner();
    if (owner == null) return;
    if (sb.auth.currentUser?.id != owner) {
      await LocalDb.setMeta(
          'bg_sync', '${DateTime.now().toIso8601String()}|لا توجد جلسة دخول في الخلفية');
      return;
    }
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final pending = await LocalDb.unsynced(owner);
        if (pending.isNotEmpty) {
          final done = await Repo.syncEvents(pending);
          await LocalDb.markSynced(done);
        }
        await GeoService.pushLastLocation();
        await LocalDb.setMeta('bg_sync', '${DateTime.now().toIso8601String()}|ok');
        return;
      } catch (e) {
        lastError = e;
        await Future.delayed(const Duration(seconds: 5));
      }
    }
    final msg = '$lastError';
    await LocalDb.setMeta('bg_sync',
        '${DateTime.now().toIso8601String()}|${msg.length > 100 ? msg.substring(0, 100) : msg}');
  } catch (_) {
    // Offline: the events stay stored and are uploaded later
  }
}

/// Called by the system when the child crosses a place boundary (even when the app is closed).
@pragma('vm:entry-point')
Future<void> geofenceTriggered(GeofenceCallbackParams params) async {
  DartPluginRegistrant.ensureInitialized();
  final type = params.event == GeofenceEvent.enter
      ? 'ENTER'
      : params.event == GeofenceEvent.exit
          ? 'EXIT'
          : null;
  if (type == null) return;
  final hints = <String, String>{};
  for (final g in params.geofences) {
    hints[g.id] = type;
  }
  final fix = await _currentFix(hint: params.location);
  await _reconcileConfirmed(fix: fix, hints: hints);
  await _backgroundSync();
}

class GeoService {
  static bool _busy = false;

  /// True when the phone really reaches the internet (a DNS lookup, 3 s limit).
  static Future<bool> isOnline() async {
    try {
      final r = await InternetAddress.lookup('www.google.com').timeout(const Duration(seconds: 3));
      return r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Links the Wi-Fi network this phone is connected to with [placeId] (e.g. home / school).
  static Future<String> bindWifi(String placeId) async {
    final b = await _currentBssid();
    if (b == null) return 'اتصل بشبكة الواي فاي الخاصة بالمكان أولاً (وتأكد أن الموقع شغال)';
    await LocalDb.setMeta('wifi_$placeId', b);
    return 'تم ربط شبكة الواي فاي بهذا المكان';
  }

  static Future<void> unbindWifi(String placeId) => LocalDb.setMeta('wifi_$placeId', '');

  static Future<bool> hasWifi(String placeId) async =>
      ((await LocalDb.getMeta('wifi_$placeId')) ?? '').isNotEmpty;

  /// Returns null if everything is fine, or a message explaining the problem.
  static Future<String?> ensurePermissions() async {
    final loc = await Permission.location.request();
    if (!loc.isGranted) return 'اسمح للتطبيق بالوصول إلى الموقع';
    // Android 12+: the user may have granted only "approximate" location.
    try {
      if (await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced) {
        await openAppSettings();
        return 'فعّل «استخدام الموقع الدقيق» من إعدادات التطبيق ← الأذونات ← الموقع';
      }
    } catch (_) {}
    final always = await Permission.locationAlways.request();
    if (!always.isGranted) {
      return 'اختر «السماح طوال الوقت» لإذن الموقع من إعدادات التطبيق';
    }
    try {
      await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
    return null;
  }

  /// Uploads the child's latest known position so the parent sees where the child is now.
  static Future<void> pushLastLocation() async {
    try {
      final raw = await LocalDb.getMeta('last_fix');
      if (raw == null || raw.isEmpty) return;
      final p = raw.split('|');
      if (p.length < 4) return;
      final ts = int.tryParse(p[3]) ?? 0;
      final sent = int.tryParse(await LocalDb.getMeta('last_fix_sent') ?? '') ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - ts;
      if (ts <= sent || age > 180000) return;
      await sb.rpc('update_my_location', params: {
        'p_lat': double.parse(p[0]),
        'p_lng': double.parse(p[1]),
        'p_acc': double.parse(p[2]),
      });
      await LocalDb.setMeta('last_fix_sent', '$ts');
    } catch (_) {}
  }

  /// Runs about every 15 minutes in the background (WorkManager): refreshes the position,
  /// repairs missed events and uploads anything pending, even if the app was closed for hours.
  static Future<void> periodicJob() async {
    WidgetsFlutterBinding.ensureInitialized();
    final owner = await LocalDb.owner();
    if (owner == null) return; // signed out or not a child device
    await reconcileNow();
    await _backgroundSync();
    await LocalDb.setMeta('periodic_run', DateTime.now().toIso8601String());
  }

  /// Re-checks every place against a fresh location (used while the app is open).
  static Future<void> reconcileNow() async {
    if (_busy) return;
    _busy = true;
    try {
      final fix = await _currentFix();
      await _reconcileConfirmed(fix: fix);
    } catch (_) {}
    _busy = false;
  }

  /// Starts tracking for the child account [ownerUid] on [places].
  static Future<String?> start(List<Map<String, dynamic>> places, String ownerUid) async {
    final err = await ensurePermissions();
    if (err != null) return err;
    try {
      await NativeGeofenceManager.instance.initialize();
      await NativeGeofenceManager.instance.removeAllGeofences();
      final prev = await LocalDb.owner();
      if (prev != ownerUid) await LocalDb.clearStates();
      await LocalDb.setOwner(ownerUid);
      await LocalDb.savePlaces(places);
      for (final x in places) {
        await NativeGeofenceManager.instance.createGeofence(
          Geofence(
            id: x['id'] as String,
            location: Location(
                latitude: (x['lat'] as num).toDouble(),
                longitude: (x['lng'] as num).toDouble()),
            radiusMeters: (x['radius_m'] as num).toDouble(),
            triggers: {GeofenceEvent.enter, GeofenceEvent.exit},
            iosSettings: IosGeofenceSettings(initialTrigger: true),
            androidSettings: AndroidGeofenceSettings(
              initialTriggers: {GeofenceEvent.enter},
              expiration: const Duration(days: 365),
              notificationResponsiveness: const Duration(seconds: 15),
            ),
          ),
          geofenceTriggered,
        );
      }
      await reconcileNow(); // learn the current inside/outside state right away
      return null;
    } catch (e) {
      return 'تعذر تفعيل المتابعة: $e';
    }
  }

  /// When the child signs out: stop tracking so no events are recorded under another account.
  static Future<void> stop() async {
    try {
      await NativeGeofenceManager.instance.initialize();
      await NativeGeofenceManager.instance.removeAllGeofences();
    } catch (_) {}
    try {
      await LocalDb.setOwner(null);
      await LocalDb.clearStates();
    } catch (_) {}
  }
}
