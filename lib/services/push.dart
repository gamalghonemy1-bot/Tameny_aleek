import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../firebase_config.dart';
import 'repo.dart';

/// إشعارات ولي الأمر: يطلب الإذن ويسجّل رمز الجهاز في Supabase.
class Push {
  static bool _ready = false;
  static bool _listening = false;

  static Future<void> _init() async {
    if (_ready) return;
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: firebaseApiKey,
        appId: firebaseAppId,
        messagingSenderId: firebaseSenderId,
        projectId: firebaseProjectId,
      ),
    );
    _ready = true;
  }

  /// يرجع null لو تمام، أو رسالة توضح المشكلة.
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
