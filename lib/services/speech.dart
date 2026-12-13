import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Arabic speech for parent alerts (does not wait for speech to finish, so it never blocks the app).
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

  static Future<List<String>> _languages() async {
    final r = await _tts.getLanguages;
    return [for (final e in (r as List? ?? [])) e.toString()];
  }

  /// Returns null if ready, or a message explaining the problem
  static Future<String?> _prepare() async {
    if (_ready) return null;
    try {
      try {
        final engines = await _tts.getEngines;
        final names = [for (final e in (engines as List? ?? [])) e.toString()];
        if (names.contains('com.google.android.tts')) {
          await _tts.setEngine('com.google.android.tts');
        }
      } catch (_) {}

      var langs = await _languages();
      var ar = langs.where((l) => l.toLowerCase().startsWith('ar')).toList();
      if (ar.isEmpty) {
        await Future.delayed(const Duration(milliseconds: 800));
        langs = await _languages();
        ar = langs.where((l) => l.toLowerCase().startsWith('ar')).toList();
      }
      if (ar.isEmpty) {
        final shown = langs.take(6).join(', ');
        return 'الصوت العربي غير مثبّت على الجهاز.\n'
            'ثبّته من: إعدادات الجهاز ← الإدارة العامة ← اللغة ← تحويل النص إلى كلام ← '
            'اختر محرك Google ← تثبيت بيانات الصوت (العربية).\n'
            'اللغات المتاحة الآن: ${shown.isEmpty ? 'لا شيء' : shown}';
      }
      await _tts.setLanguage(ar.first);
      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(false);
      try {
        await _tts.setQueueMode(1);
      } catch (_) {}
      _ready = true;
      return null;
    } catch (e) {
      return 'تعذر تجهيز النطق: $e';
    }
  }

  /// Reports which engines and Arabic voices the device has (for troubleshooting)
  static Future<String> diagnose() async {
    try {
      final engines = [for (final e in ((await _tts.getEngines) as List? ?? [])) e.toString()];
      final langs = await _languages();
      final ar = langs.where((l) => l.toLowerCase().startsWith('ar')).toList();
      return 'المحركات: ${engines.isEmpty ? 'غير معروف' : engines.join(', ')}\n'
          'اللغات العربية: ${ar.isEmpty ? 'لا توجد' : ar.join(', ')}\n'
          'إجمالي اللغات المتاحة: ${langs.length}';
    } catch (e) {
      return 'تعذر الفحص: $e';
    }
  }

  /// Speaks the text. force = test the voice even if speech is turned off.
  static Future<String?> speak(String text, {bool force = false, bool wait = false}) async {
    if (!enabled && !force) return null;
    final err = await _prepare();
    if (err != null) return err;
    try {
      await _tts.awaitSpeakCompletion(wait);
      final r = await _tts.speak(text).timeout(Duration(seconds: wait ? 25 : 8));
      if (r == 0) return 'تعذر تشغيل الصوت. ارفع صوت الوسائط وتأكد أن الجهاز ليس على الصامت.';
      return null;
    } catch (e) {
      return 'تعذر النطق: $e';
    }
  }
}
