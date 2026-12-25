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

/// Local database on the child's device. It works offline.
/// - events: every enter/exit event, owned by a child account (owner)
/// - place_state: whether the child is currently inside each place (the "state machine")
/// - meta: small settings (current owner, last background upload result)
class LocalDb {
  static Database? _db;

  static const _createMeta = 'create table if not exists meta(k text primary key, v text)';
  static const _createPlaces =
      'create table places(id text primary key, name text not null, lat real, lng real, radius real)';
  static const _createState = 'create table if not exists place_state('
      'place_id text primary key, inside integer, dist real, acc real, at text)';
  static const _createEvents = 'create table events(id text primary key, owner text not null, '
      'place_id text not null, place_name text not null, type text not null, '
      'lat real, lng real, at text not null, synced integer not null default 0)';

  static Future<Database> get db async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'tammeny.db'),
        version: 4,
        onCreate: (d, _) async {
          await d.execute(_createMeta);
          await d.execute(_createPlaces);
          await d.execute(_createState);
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
            await d.execute('drop table if exists places');
            await d.execute(_createPlaces);
          }
          await d.execute(_createState);
        },
      );

  // ---------- meta ----------
  static Future<String?> getMeta(String k) async {
    final r = await (await db).query('meta', where: 'k = ?', whereArgs: [k]);
    if (r.isEmpty) return null;
    return r.first['v'] as String?;
  }

  static Future<void> setMeta(String k, String? v) async {
    await (await db).insert('meta', {'k': k, 'v': v ?? ''},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Current device owner (the signed-in child) or null if tracking is not active
  static Future<String?> owner() async {
    final v = await getMeta('owner');
    return (v == null || v.isEmpty) ? null : v;
  }

  static Future<void> setOwner(String? uid) async {
    await setMeta('owner', uid);
  }

  // ---------- places ----------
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
    final ids = [for (final x in list) x['id'] as String];
    if (ids.isEmpty) {
      b.delete('place_state');
    } else {
      b.delete('place_state',
          where: 'place_id not in (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);
    }
    await b.commit(noResult: true);
  }

  static Future<List<Map<String, Object?>>> allPlaces() async => (await db).query('places');

  static Future<Map<String, Object?>?> placeInfo(String id) async {
    final r = await (await db).query('places', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  // ---------- inside / outside state ----------
  static Future<bool?> insideState(String placeId) async {
    final r = await (await db).query('place_state', where: 'place_id = ?', whereArgs: [placeId]);
    if (r.isEmpty) return null;
    final v = r.first['inside'];
    if (v == null) return null;
    return (v as int) == 1;
  }

  static Future<void> setInside(String placeId, bool? inside, double? dist, double? acc) async {
    await (await db).insert(
        'place_state',
        {
          'place_id': placeId,
          'inside': inside == null ? null : (inside ? 1 : 0),
          'dist': dist,
          'acc': acc,
          'at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<void> clearStates() async {
    await (await db).delete('place_state');
  }

  static Future<List<Map<String, Object?>>> placeStates() async => (await db).rawQuery(
      'select p.id as id, p.name as name, p.radius as radius, s.inside as inside, '
      's.dist as dist, s.acc as acc, s.at as at '
      'from places p left join place_state s on s.place_id = p.id order by p.name');

  // ---------- events ----------
  /// Records an enter/exit event for the current child (ignores a repeat of the same type).
  static Future<bool> addEvent(
      String placeId, String placeName, String type, double? lat, double? lng) async {
    final o = await owner();
    if (o == null) return false;
    final d = await db;
    // Check and insert in ONE transaction: two callers (app timer + background geofence)
    // reaching this at the same moment can no longer both record the same arrival/departure.
    return d.transaction<bool>((txn) async {
      final last = await txn.query('events',
          where: 'owner = ? and place_id = ?',
          whereArgs: [o, placeId],
          orderBy: 'at desc',
          limit: 1);
      if (last.isNotEmpty && last.first['type'] == type) return false;
      await txn.insert('events', {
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
    });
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
