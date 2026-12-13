import 'dart:ui';
import 'package:workmanager/workmanager.dart';
import 'geo_service.dart';

const _uniqueName = 'tammeny-periodic-sync';

/// Entry point of the periodic background job (runs even when the app is closed).
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      await GeoService.periodicJob();
    } catch (_) {}
    return true;
  });
}

/// Schedules a job about every 15 minutes while internet is available:
/// it refreshes the child's position, repairs missed events and uploads anything pending.
class BgSync {
  static Future<void> start() async {
    try {
      await Workmanager().initialize(backgroundDispatcher);
      await Workmanager().registerPeriodicTask(
        _uniqueName,
        'tammeny.sync',
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await Workmanager().cancelByUniqueName(_uniqueName);
    } catch (_) {}
  }
}
