import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';
import 'local_db.dart';
import 'repo.dart';

class _Fix {
  final double lat;
  final double lng;
  final double acc;
  const _Fix(this.lat, this.lng, this.acc);
}

/// Current position: a fresh GPS reading, or the location the system reported with the event.
Future<_Fix?> _currentFix({Location? hint}) async {
  try {
    final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
    return _Fix(p.latitude, p.longitude, p.accuracy);
  } catch (_) {}
  if (hint != null) return _Fix(hint.latitude, hint.longitude, 80);
  return null;
}

/// The heart of detection. It decides, for EVERY place, whether the child is inside or outside,
/// and records an event only when the state really changes.
///  - A reliable GPS fix (accuracy <= 100 m) wins over the system's hint:
///      inside when distance <= radius, outside when distance >= radius + margin,
///      and in between (the boundary zone) nothing changes (hysteresis against GPS jitter).
///  - In the boundary zone, or without a reliable fix, the system's report decides.
///  - Because every place is re-evaluated each time, a missed event is repaired by the next one.
Future<void> _reconcile({_Fix? fix, Map<String, String> hints = const {}}) async {
  final owner = await LocalDb.owner();
  if (owner == null) return;
  final places = await LocalDb.allPlaces();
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
    if (f != null) {
      dist = Geolocator.distanceBetween(lat, lng, f.lat, f.lng);
      if (f.acc <= 100) {
        final margin = math.max(40.0, f.acc);
        if (dist <= radius) {
          target = true;
        } else if (dist >= radius + margin) {
          target = false;
        }
      }
    }
    if (target == null) {
      final h = hints[id];
      if (h == 'ENTER') target = true;
      if (h == 'EXIT') target = false;
    }

    bool? nowInside = wasInside;
    if (target == true && wasInside != true) {
      await LocalDb.addEvent(id, name, 'ENTER', f?.lat, f?.lng);
      nowInside = true;
    } else if (target == false) {
      if (wasInside == true) {
        await LocalDb.addEvent(id, name, 'EXIT', f?.lat, f?.lng);
      }
      nowInside = false;
    }
    await LocalDb.setInside(id, nowInside, dist, f?.acc);
  }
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
  await _reconcile(fix: fix, hints: hints);
  await _backgroundSync();
}

class GeoService {
  static bool _busy = false;

  /// Returns null if everything is fine, or a message explaining the problem.
  static Future<String?> ensurePermissions() async {
    final loc = await Permission.location.request();
    if (!loc.isGranted) return 'اسمح للتطبيق بالوصول إلى الموقع';
    final always = await Permission.locationAlways.request();
    if (!always.isGranted) {
      return 'اختر «السماح طوال الوقت» لإذن الموقع من إعدادات التطبيق';
    }
    try {
      await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
    return null;
  }

  /// Re-checks every place against a fresh location (used while the app is open).
  static Future<void> reconcileNow() async {
    if (_busy) return;
    _busy = true;
    try {
      final fix = await _currentFix();
      await _reconcile(fix: fix);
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
