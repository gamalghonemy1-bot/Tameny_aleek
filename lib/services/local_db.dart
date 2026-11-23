import 'dart:math';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// معرّف UUID فريد لكل حدث (يمنع التكرار عند المزامنة)
String newUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-${h(8)}${h(9)}-'
      '${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
}

/// قاعدة محلية على جهاز الابن: تعمل بدون إنترنت.
class LocalDb {
  static Database? _db;

  static Future<Database> get db async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'tammeny.db'),
        version: 1,
        onCreate: (d, _) async {
          await d.execute('create table places(id text primary key, name text not null)');
          await d.execute('create table events(id text primary key, place_id text not null, '
              'place_name text not null, type text not null, lat real, lng real, '
              'at text not null, synced integer not null default 0)');
        },
      );

  static Future<void> savePlaces(List<Map<String, dynamic>> list) async {
    final d = await db;
    final b = d.batch();
    b.delete('places');
    for (final x in list) {
      b.insert('places', {'id': x['id'], 'name': x['name']});
    }
    await b.commit(noResult: true);
  }

  static Future<String?> placeName(String id) async {
    final r = await (await db).query('places', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first['name'] as String;
  }

  /// يسجّل الحدث ويتجاهل التكرار (نفس النوع مرتين متتاليتين لنفس المكان).
  static Future<bool> addEvent(String placeId, String placeName, String type,
      double? lat, double? lng) async {
    final d = await db;
    final last = await d.query('events',
        where: 'place_id = ?', whereArgs: [placeId], orderBy: 'at desc', limit: 1);
    if (last.isNotEmpty && last.first['type'] == type) return false;
    await d.insert('events', {
      'id': newUuid(),
      'place_id': placeId,
      'place_name': placeName,
      'type': type,
      'lat': lat,
      'lng': lng,
      'at': DateTime.now().toIso8601String(),
      'synced': 0,
    });
    return true;
  }

  static Future<List<Map<String, Object?>>> events({int limit = 30}) async =>
      (await db).query('events', orderBy: 'at desc', limit: limit);

  static Future<List<Map<String, Object?>>> unsynced({int limit = 50}) async =>
      (await db).query('events', where: 'synced = 0', orderBy: 'at asc', limit: limit);

  static Future<void> markSynced(List<String> ids) async {
    if (ids.isEmpty) return;
    final d = await db;
    final b = d.batch();
    for (final id in ids) {
      b.update('events', {'synced': 1}, where: 'id = ?', whereArgs: [id]);
    }
    await b.commit(noResult: true);
  }
}
