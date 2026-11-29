import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';
import 'local_db.dart';
import 'repo.dart';

/// Immediate upload of unsynced events, even when the app is closed (if there is internet).
Future<void> _backgroundSync() async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey)
          .timeout(const Duration(seconds: 15));
    } catch (_) {}
    final owner = await LocalDb.owner();
    if (owner == null) return;
    if (sb.auth.currentUser?.id != owner) return;
    final pending = await LocalDb.unsynced(owner);
    if (pending.isEmpty) return;
    final done = await Repo.syncEvents(pending);
    await LocalDb.markSynced(done);
  } catch (_) {
    // Offline: the event stays stored and is uploaded later
  }
}

/// Checks the system's report against a fresh location reading, to drop false enter/exit reports
/// caused by GPS drift (for example indoors or when two places are close to each other).
Future<bool> _plausible(String type, Map<String, Object?> info, Location? eventLocation) async {
  final lat = (info['lat'] as num?)?.toDouble();
  final lng = (info['lng'] as num?)?.toDouble();
  final radius = (info['radius'] as num?)?.toDouble();
  if (lat == null || lng == null || radius == null) return true;

  double? curLat;
  double? curLng;
  try {
    final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)));
    if (pos.accuracy <= 120) {
      curLat = pos.latitude;
      curLng = pos.longitude;
    }
  } catch (_) {}
  if (curLat == null && eventLocation != null) {
    curLat = eventLocation.latitude;
    curLng = eventLocation.longitude;
  }
  if (curLat == null || curLng == null) return true;

  final d = Geolocator.distanceBetween(lat, lng, curLat, curLng);
  if (type == 'EXIT') return d >= radius * 0.85;
  return d <= radius * 1.3;
}

/// Called by the system when the child enters or leaves a place (even when the app is closed).
@pragma('vm:entry-point')
Future<void> geofenceTriggered(GeofenceCallbackParams params) async {
  DartPluginRegistrant.ensureInitialized();
  final type = params.event == GeofenceEvent.enter
      ? 'ENTER'
      : params.event == GeofenceEvent.exit
          ? 'EXIT'
          : null;
  if (type == null) return;
  for (final g in params.geofences) {
    final info = await LocalDb.placeInfo(g.id);
    final name = (info?['name'] as String?) ?? 'مكان';
    if (info != null && !await _plausible(type, info, params.location)) continue;
    await LocalDb.addEvent(g.id, name, type, params.location?.latitude, params.location?.longitude);
  }
  await _backgroundSync();
}

class GeoService {
  /// Returns null if everything is fine, or a message explaining the problem.
  static Future<String?> ensurePermissions() async {
    final loc = await Permission.location.request();
    if (!loc.isGranted) return 'اسمح للتطبيق بالوصول إلى الموقع';
    final always = await Permission.locationAlways.request();
    if (!always.isGranted) {
      return 'اختر «السماح طوال الوقت» لإذن الموقع من إعدادات التطبيق';
    }
    return null;
  }

  /// Starts tracking for the child account [ownerUid] on [places].
  static Future<String?> start(List<Map<String, dynamic>> places, String ownerUid) async {
    final err = await ensurePermissions();
    if (err != null) return err;
    try {
      await NativeGeofenceManager.instance.initialize();
      await NativeGeofenceManager.instance.removeAllGeofences();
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
              notificationResponsiveness: const Duration(seconds: 30),
            ),
          ),
          geofenceTriggered,
        );
      }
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
    } catch (_) {}
  }
}
