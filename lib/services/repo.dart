import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';

final sb = Supabase.instance.client;

/// كل التعامل مع Supabase في مكان واحد.
class Repo {
  static String get uid => sb.auth.currentUser!.id;

  static Future<void> login(String email, String pass) =>
      sb.auth.signInWithPassword(email: email.trim(), password: pass);

  static Future<void> logout() => sb.auth.signOut();

  /// role: 'parent' أو 'child'. الملف الشخصي (والعائلة لولي الأمر) يُنشآن بـ Trigger في القاعدة.
  static Future<void> register(String name, String email, String pass, String role) async {
    final r = await sb.auth.signUp(
        email: email.trim(), password: pass, data: {'name': name.trim(), 'role': role});
    if (r.session == null) {
      throw 'تم إرسال رسالة تأكيد على بريدك، أكّده ثم سجّل الدخول';
    }
  }

  static Stream<Map<String, dynamic>?> profile(String id) => sb
      .from('profiles')
      .stream(primaryKey: ['id'])
      .eq('id', id)
      .map((l) => l.isEmpty ? null : l.first);

  static Stream<List<Map<String, dynamic>>> children(String fid) => sb
      .from('children')
      .stream(primaryKey: ['family_id', 'child_id'])
      .eq('family_id', fid);

  static Future<String> createPairingCode() async =>
      (await sb.rpc('create_pairing_code')) as String;

  static Future<void> joinFamily(String code) async {
    final r = await sb.rpc('join_family', params: {'p_code': code});
    switch (r) {
      case 'ok':
        return;
      case 'locked':
        throw 'محاولات كثيرة خاطئة، انتظر 10 دقائق';
      case 'not_child':
        throw 'هذا الحساب ليس حساب ابن';
      default:
        throw 'الكود غير صحيح أو منتهي';
    }
  }

  static Future<void> unlinkChild(String childId) =>
      sb.rpc('unlink_child', params: {'p_child': childId});

  static String error(Object e) {
    if (e is String) return e;
    if (e is SocketException) return 'لا يوجد اتصال بالإنترنت';
    if (e is AuthException) {
      final m = e.message.toLowerCase();
      if (m.contains('invalid login')) return 'البريد أو كلمة المرور غير صحيحة';
      if (m.contains('already registered')) return 'هذا البريد مسجّل من قبل';
      if (m.contains('password should')) return 'كلمة المرور ضعيفة (6 أحرف على الأقل)';
      if (m.contains('valid email') || m.contains('invalid email')) {
        return 'البريد الإلكتروني غير صالح';
      }
      if (m.contains('rate limit')) return 'محاولات كثيرة، حاول لاحقاً';
    }
    return 'حدث خطأ، حاول مرة أخرى';
  }
}
