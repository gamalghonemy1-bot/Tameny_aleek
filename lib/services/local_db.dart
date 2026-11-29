import 'dart:math';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Unique UUID per event (prevents duplicates when syncing)
String newUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-${h(8)}${h(9)}-'
      '${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
}

/// Local database on the child's device: works offline. Every event belongs to a child account (owner).
class LocalDb {
  static Database? _db;

  static const _createMeta = 'create table meta(k text primary key, v text)';
  static const _createPlaces = 'create table places(id text primary key, name text not null, '
      'lat real, lng real, radius real)';
  static const _createEvents = 'create table events(id text primary key, owner text not null, '
      'place_id text not null, place_name text not null, type text not null, '
      'lat real, lng real, at text not null, synced integer not null default 0)';

  static Future<Database> get db async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'tammeny.db'),
        version: 3,
        onCreate: (d, _) async {
          await d.execute(_createMeta);
          await d.execute(_createPlaces);
          await d.execute(_createEvents);
        },
        onUpgrade: (d, oldVersion, _) async {
          if (oldVersion < 2) {
            await d.execute('drop table if exists meta');
            await d.execute('drop table if exists places');
            await d.execute('drop table if exists events');
            await d.execute(_createMeta);
            await d.execute(_createPlaces);
            await d.execute(_createEvents);
          } else if (oldVersion < 3) {
            // keep the events (they may not be synced yet); only the places table changes
            await d.execute('drop table if exists places');
            await d.execute(_createPlaces);
          }
        },
      );

  /// Current device owner (the signed-in child) or null if tracking is not active
  static Future<String?> owner() async {
    final r = await (await db).query('meta', where: 'k = ?', whereArgs: ['owner']);
    if (r.isEmpty) return null;
    final v = r.first['v'] as String?;
    return (v == null || v.isEmpty) ? null : v;
  }

  static Future<void> setOwner(String? uid) async {
    await (await db).insert('meta', {'k': 'owner', 'v': uid ?? ''},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<void> savePlaces(List<Map<String, dynamic>> list) async {
    final d = await db;
    final b = d.batch();
    b.delete('places');
    for (final x in list) {
      b.insert('places', {
        'id': x['id'],
        'name': x['name'],
        'lat': (x['lat'] as num?)?.toDouble(),
        'lng': (x['lng'] as num?)?.toDouble(),
        'radius': (x['radius_m'] as num?)?.toDouble(),
      });
    }
    await b.commit(noResult: true);
  }

  static Future<Map<String, Object?>?> placeInfo(String id) async {
    final r = await (await db).query('places', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  static Future<String?> placeName(String id) async {
    final r = await placeInfo(id);
    return r == null ? null : r['name'] as String?;
  }

  /// Records the event for the current child.
  /// Rules that remove false alerts:
  ///  - ENTER twice in a row for a place is ignored.
  ///  - EXIT is ignored unless the child was recorded as inside that place.
  static Future<bool> addEvent(String placeId, String placeName, String type,
      double? lat, double? lng) async {
    final o = await owner();
    if (o == null) return false;
    final d = await db;
    final last = await d.query('events',
        where: 'owner = ? and place_id = ?',
        whereArgs: [o, placeId],
        orderBy: 'at desc',
        limit: 1);
    final lastType = last.isEmpty ? null : last.first['type'] as String?;
    if (type == 'ENTER' && lastType == 'ENTER') return false;
    if (type == 'EXIT' && lastType != 'ENTER') return false;
    await d.insert('events', {
      'id': newUuid(),
      'owner': o,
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

  static Future<List<Map<String, Object?>>> events(String owner, {int limit = 30}) async =>
      (await db).query('events',
          where: 'owner = ?', whereArgs: [owner], orderBy: 'at desc', limit: limit);

  static Future<List<Map<String, Object?>>> unsynced(String owner, {int limit = 50}) async =>
      (await db).query('events',
          where: 'owner = ? and synced = 0',
          whereArgs: [owner],
          orderBy: 'at asc',
          limit: limit);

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
