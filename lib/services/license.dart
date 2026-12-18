import 'dart:convert';
import 'package:android_id/android_id.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'repo.dart';

class LicenseState {
  final bool allowed;
  final String text;
  const LicenseState(this.allowed, this.text);
}

/// The subscription lives on the server; the last answer is kept for offline use.
class License {
  static Future<String> deviceCode() async =>
      (await const AndroidId().getId() ?? '').toUpperCase();

  static Future<LicenseState> state() async {
    final p = await SharedPreferences.getInstance();
    final key = 'license_${Repo.uid}';
    Map<String, dynamic>? m;
    try {
      final r = await sb.rpc('license_status', params: {'p_device': await deviceCode()});
      m = Map<String, dynamic>.from(r as Map);
      await p.setString(key, jsonEncode(m));
    } catch (_) {
      final saved = p.getString(key);
      if (saved != null) m = jsonDecode(saved) as Map<String, dynamic>;
    }
    // Never lock a safety app only because the server could not be reached.
    if (m == null) return const LicenseState(true, 'تعذر التحقق من الاشتراك، تأكد من الإنترنت');
    final until = DateTime.tryParse('${m['until'] ?? ''}');
    final date = until == null ? '' : '${until.day}/${until.month}/${until.year}';
    final over = until != null &&
        !DateTime.now().isBefore(DateTime(until.year, until.month, until.day + 1));
    final why = m['reason'] == 'ok' && over ? 'expired' : m['reason'];
    return switch (why) {
      'ok' => LicenseState(true,
          '${until == null ? 'تفعيل دائم' : 'الاشتراك سارٍ حتى $date'}\nعدد الأبناء المسموح: ${m['max_children']}'),
      'expired' => LicenseState(false, 'انتهى الاشتراك يوم $date'),
      'stopped' => const LicenseState(false, 'الاشتراك موقوف'),
      'device' => const LicenseState(false, 'الاشتراك مسجل على جهاز آخر'),
      _ => const LicenseState(false, 'لا يوجد اشتراك لهذا الحساب'),
    };
  }
}
