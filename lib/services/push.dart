import 'dart:ui';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../firebase_config.dart';
import 'repo.dart';
import 'speech.dart';

/// Runs when a silent "speak" message arrives while the app is in the background or closed.
@pragma('vm:entry-point')
Future<void> pushBackgroundHandler(RemoteMessage message) async {
  DartPluginRegistrant.ensureInitialized();
  final text = message.data['speak'];
  if (text == null || text.isEmpty) return;
  // Leave a trace the parent can read in "sound settings": did the message arrive, and did it speak?
  Future<void> note(String s) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('bg_speak_log', '${DateTime.now().toIso8601String()}\n$s');
    } catch (_) {}
  }

  await note('وصلت رسالة صوتية: $text');
  try {
    await Speech.init();
    final err = await Speech.speak(text, wait: true);
    await note(err == null ? 'تم النطق: $text' : 'فشل النطق: $err');
  } catch (e) {
    await note('خطأ أثناء النطق: $e');
  }
}

/// Parent notifications: asks for permission and registers this device's token in Supabase.
class Push {
  static bool _ready = false;
  static bool _listening = false;

  static Future<void> _init() async {
    if (_ready) return;
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: firebaseApiKey,
          appId: firebaseAppId,
          messagingSenderId: firebaseSenderId,
          projectId: firebaseProjectId,
        ),
      );
    } catch (_) {
      // the default app may already be initialized natively; that is fine
    }
    FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
    _ready = true;
  }

  /// Parent signs out: forget this device's token so alerts do not keep arriving here.
  static Future<void> unregister() async {
    if (!_ready) return;
    try {
      final t = await FirebaseMessaging.instance.getToken();
      if (t != null) await sb.rpc('delete_device_token', params: {'p_token': t});
    } catch (_) {}
  }

  /// Returns null if fine, or a message explaining the problem.
  static Future<String?> register() async {
    try {
      await _init();
      final m = FirebaseMessaging.instance;
      final s = await m.requestPermission();
      if (s.authorizationStatus == AuthorizationStatus.denied) {
        return 'الإشعارات غير مسموحة. فعّلها من إعدادات الجهاز ثم أعد فتح التطبيق.';
      }
      final token = await m.getToken();
      if (token == null) return 'تعذر الحصول على رمز الإشعارات';
      await sb.rpc('save_device_token', params: {'p_token': token});
      if (!_listening) {
        _listening = true;
        m.onTokenRefresh.listen((t) => sb.rpc('save_device_token', params: {'p_token': t}));
      }
      return null;
    } catch (e) {
      return 'تعذر تفعيل الإشعارات: $e';
    }
  }
}
