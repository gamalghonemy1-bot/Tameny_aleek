import 'package:supabase_flutter/supabase_flutter.dart';

final sb = Supabase.instance.client;

/// Everything that talks to Supabase lives here.
class Repo {
  static String get uid => sb.auth.currentUser!.id;

  static Future<void> login(String email, String pass) =>
      sb.auth.signInWithPassword(email: email.trim(), password: pass);

  static Future<void> logout() => sb.auth.signOut();

  static Future<void> register(String name, String email, String pass, String role,
      {String invite = ''}) async {
    final r = await sb.auth.signUp(email: email.trim(), password: pass, data: {
      'name': name.trim(),
      'role': role,
      if (role == 'parent') 'invite_code': invite.trim(),
    });
    if (r.session == null) {
      throw 'تم إرسال رسالة تأكيد على بريدك، أكّده ثم سجّل الدخول';
    }
  }

  static Stream<Map<String, dynamic>?> profile(String id) async* {
    while (true) {
      try {
        final r = await sb.rpc('my_profile');
        final m = Map<String, dynamic>.from(r as Map);
        if (m['profile'] != null) {
          yield Map<String, dynamic>.from(m['profile'] as Map);
        } else {
          yield {'_error': 'v4 | uid=${m['uid']} | role=${m['jwt_role']} | لا يوجد ملف شخصي'};
        }
      } catch (e) {
        yield {'_error': 'v4 | $e'};
      }
      await Future.delayed(const Duration(seconds: 3));
    }
  }

  static Stream<List<Map<String, dynamic>>> children(String fid) async* {
    while (true) {
      try {
        yield List<Map<String, dynamic>>.from(
            await sb.from('children').select().eq('family_id', fid));
      } catch (_) {
        yield [];
      }
      await Future.delayed(const Duration(seconds: 3));
    }
  }

  // ---------- Safe locations ----------
  static Future<List<Map<String, dynamic>>> fetchLocations(String fid) async =>
      List<Map<String, dynamic>>.from(
          await sb.from('safe_locations').select().eq('family_id', fid).order('created_at'));

  static Stream<List<Map<String, dynamic>>> locations(String fid) async* {
    while (true) {
      try {
        yield await fetchLocations(fid);
      } catch (_) {
        yield [];
      }
      await Future.delayed(const Duration(seconds: 3));
    }
  }

  static Future<void> addLocation(String fid, String name, String type, double lat,
          double lng, int radius) =>
      sb.from('safe_locations').insert({
        'family_id': fid,
        'name': name,
        'type': type,
        'lat': lat,
        'lng': lng,
        'radius_m': radius,
      });

  static Future<void> deleteLocation(String id) =>
      sb.from('safe_locations').delete().eq('id', id);

  // ---------- Events and sync ----------
  static Future<List<String>> syncEvents(List<Map<String, Object?>> evs) async {
    final payload = [
      for (final e in evs)
        {
          'id': e['id'],
          'place_id': e['place_id'],
          'place_name': e['place_name'],
          'type': e['type'],
          'lat': e['lat'],
          'lng': e['lng'],
          'at': DateTime.parse(e['at'] as String).toUtc().toIso8601String(),
        }
    ];
    final r = await sb.rpc('sync_events', params: {'p_events': payload});
    return List<String>.from(r as List);
  }

  static Future<List<Map<String, dynamic>>> fetchEvents(String fid, {int limit = 100}) async =>
      List<Map<String, dynamic>>.from(await sb
          .from('geofence_events')
          .select()
          .eq('family_id', fid)
          .order('occurred_at', ascending: false)
          .limit(limit));

  static Stream<List<Map<String, dynamic>>> events(String fid) async* {
    while (true) {
      try {
        yield await fetchEvents(fid);
      } catch (_) {
        yield [];
      }
      await Future.delayed(const Duration(seconds: 5));
    }
  }

  // ---------- SOS ----------
  static Future<List<Map<String, dynamic>>> fetchSos(String fid, {int limit = 30}) async =>
      List<Map<String, dynamic>>.from(await sb
          .from('sos_alerts')
          .select()
          .eq('family_id', fid)
          .order('created_at', ascending: false)
          .limit(limit));

  static Future<void> _removePhotos(List<String> paths) async {
    for (var i = 0; i < paths.length; i += 20) {
      try {
        await sb.storage
            .from('sos-photos')
            .remove(paths.sublist(i, i + 20 > paths.length ? paths.length : i + 20));
      } catch (_) {}
    }
  }

  /// Deletes one alert and its photos.
  static Future<void> deleteSos(Map<String, dynamic> a) async {
    await _removePhotos(List<String>.from(a['photos'] ?? []));
    final d = await sb.from('sos_alerts').delete().eq('id', a['id'] as String).select('id');
    if (d.isEmpty) throw 'تعذر الحذف. تأكد من تشغيل ملف تحديث قاعدة البيانات';
  }

  /// Deletes every alert of the family and their photos.
  static Future<void> deleteAllSos(String fid) async {
    final rows = await sb.from('sos_alerts').select('id, photos').eq('family_id', fid);
    final photos = <String>[
      for (final r in rows) ...List<String>.from(r['photos'] ?? []),
    ];
    await _removePhotos(photos);
    await sb.from('sos_alerts').delete().eq('family_id', fid);
  }

  /// Latest known position of each child of the family, keyed by child id.
  static Future<Map<String, Map<String, dynamic>>> fetchChildLocations(String fid) async {
    final r = await sb.from('child_locations').select().eq('family_id', fid);
    return {for (final x in r) x['child_id'] as String: Map<String, dynamic>.from(x)};
  }

  static Future<String?> sosPhotoUrl(String path) async {
    try {
      return await sb.storage.from('sos-photos').createSignedUrl(path, 3600);
    } catch (_) {
      return null;
    }
  }

  // ---------- Pairing ----------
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
    if (e is AuthException) {
      final m = e.message.toLowerCase();
      if (m.contains('database error saving new user')) {
        return 'تعذّر إنشاء الحساب. تأكد من كود الدعوة (قد يكون غير صحيح أو مستخدم أو منتهي)';
      }
      if (m.contains('invalid login')) return 'البريد أو كلمة المرور غير صحيحة';
      if (m.contains('already registered')) return 'هذا البريد مسجّل من قبل';
      if (m.contains('password should')) return 'كلمة المرور ضعيفة (6 أحرف على الأقل)';
      if (m.contains('not confirmed')) return 'البريد غير مؤكَّد';
      return 'خطأ دخول: ${e.message}';
    }
    final t = e.toString();
    return 'خطأ: ${t.length > 220 ? t.substring(0, 220) : t}';
  }
}
