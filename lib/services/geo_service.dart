import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';
import 'local_db.dart';
import 'repo.dart';

/// رفع فوري للأحداث غير المُزامَنة حتى والتطبيق مغلق (إن توفر إنترنت).
Future<void> _backgroundSync() async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey)
          .timeout(const Duration(seconds: 15));
    } catch (_) {}
    if (sb.auth.currentSession == null) return;
    final pending = await LocalDb.unsynced();
    if (pending.isEmpty) return;
    final done = await Repo.syncEvents(pending);
    await LocalDb.markSynced(done);
  } catch (_) {
    // بدون إنترنت: يبقى الحدث محفوظاً ويُرفع لاحقاً
  }
}

/// يُستدعى من النظام عند دخول/خروج الابن (حتى والتطبيق مغلق).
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
    final name = await LocalDb.placeName(g.id) ?? 'مكان';
    await LocalDb.addEvent(g.id, name, type, params.location?.latitude, params.location?.longitude);
  }
  await _backgroundSync();
}

class GeoService {
  /// يرجع null لو كل شيء تمام، أو رسالة توضح المشكلة.
  static Future<String?> ensurePermissions() async {
    final loc = await Permission.location.request();
    if (!loc.isGranted) return 'اسمح للتطبيق بالوصول إلى الموقع';
    final always = await Permission.locationAlways.request();
    if (!always.isGranted) {
      return 'اختر «السماح طوال الوقت» لإذن الموقع من إعدادات التطبيق';
    }
    return null;
  }

  static Future<String?> start(List<Map<String, dynamic>> places) async {
    final err = await ensurePermissions();
    if (err != null) return err;
    try {
      await NativeGeofenceManager.instance.initialize();
      await NativeGeofenceManager.instance.removeAllGeofences();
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
              notificationResponsiveness: const Duration(seconds: 10),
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
}
