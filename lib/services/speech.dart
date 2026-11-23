import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// النطق العربي لتنبيهات ولي الأمر.
class Speech {
  static final FlutterTts _tts = FlutterTts();
  static bool _ready = false;
  static bool enabled = true;

  static Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    enabled = p.getBool('speech_enabled') ?? true;
  }

  static Future<void> setEnabled(bool v) async {
    enabled = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('speech_enabled', v);
  }

  /// يرجع null لو جاهز، أو رسالة توضح المشكلة (مثل غياب صوت عربي)
  static Future<String?> _prepare() async {
    if (_ready) return null;
    try {
      final ok = await _tts.isLanguageAvailable('ar');
      if (ok != true) {
        return 'الصوت العربي غير مثبّت على الجهاز. ثبّته من إعدادات الجهاز: النظام ← اللغة ← تحويل النص إلى كلام.';
      }
      await _tts.setLanguage('ar');
      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
      _ready = true;
      return null;
    } catch (e) {
      return 'تعذر تشغيل النطق: $e';
    }
  }

  /// ينطق النص. ‏force لتجربة الصوت حتى لو النطق موقوف.
  static Future<String?> speak(String text, {bool force = false}) async {
    if (!enabled && !force) return null;
    final err = await _prepare();
    if (err != null) return err;
    try {
      await _tts.speak(text);
      return null;
    } catch (e) {
      return 'تعذر النطق: $e';
    }
  }
}
