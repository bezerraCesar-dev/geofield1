import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/location_record.dart';

const int _dbVersion = 2;
const String _tableLocations = 'locations';

/// Internal DB helper for the plugin. Creates/opens DB and runs cleanup.
class PluginDbHelper {
  PluginDbHelper._();
  static final PluginDbHelper instance = PluginDbHelper._();

  Database? _db;
  String? _dbPathOverride;

  void setPathOverride(String? path) {
    _dbPathOverride = path;
  }

  /// Path to the database file (for passing to native).
  Future<String> get databasePath => _getDatabasePath();

  Future<String> _getDatabasePath() async {
    if (_dbPathOverride != null && _dbPathOverride!.isNotEmpty) {
      return _dbPathOverride!;
    }
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory('${supportDir.path}/flutter_background_location');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return '${dir.path}/locations.db';
  }

  Future<Database> _openDatabase() async {
    if (_db != null && (_db?.isOpen ?? false)) return _db!;
    final path = await _getDatabasePath();
    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return _db!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $_tableLocations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        timestamp INTEGER NOT NULL,
        accuracy REAL,
        altitude REAL,
        speed REAL,
        bearing REAL,
        provider TEXT,
        session_id TEXT
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE $_tableLocations ADD COLUMN accuracy REAL');
      await db.execute('ALTER TABLE $_tableLocations ADD COLUMN altitude REAL');
      await db.execute('ALTER TABLE $_tableLocations ADD COLUMN speed REAL');
      await db.execute('ALTER TABLE $_tableLocations ADD COLUMN bearing REAL');
      await db.execute('ALTER TABLE $_tableLocations ADD COLUMN provider TEXT');
      await db.execute('ALTER TABLE $_tableLocations ADD COLUMN session_id TEXT');
    }
  }

  Future<void> ensureDatabase() async {
    await _openDatabase();
  }

  Future<List<LocationRecord>> getLocations({
    int? limit,
    int? sinceTimestamp,
    String? sessionId,
  }) async {
    final db = await _openDatabase();
    var where = <String>[];
    var whereArgs = <dynamic>[];
    if (sinceTimestamp != null) {
      where.add('timestamp >= ?');
      whereArgs.add(sinceTimestamp);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      where.add('session_id = ?');
      whereArgs.add(sessionId);
    }
    final rows = await db.query(
      _tableLocations,
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'timestamp DESC',
      limit: limit,
    );
    return rows.map((r) => _rowToRecord(r)).toList();
  }

  Future<LocationRecord?> getLastLocation() async {
    final list = await getLocations(limit: 1);
    return list.isEmpty ? null : list.first;
  }

  /// Deletes all location records from the database.
  Future<void> clearAllLocations() async {
    final db = await _openDatabase();
    await db.delete(_tableLocations);
  }

  Future<void> runCleanup({
    required int retentionDays,
    required int maxRecords,
  }) async {
    if (retentionDays <= 0 && maxRecords <= 0) return;
    final db = await _openDatabase();

    if (retentionDays > 0) {
      final cutoff = DateTime.now()
          .subtract(Duration(days: retentionDays))
          .millisecondsSinceEpoch;
      await db.delete(_tableLocations, where: 'timestamp < ?', whereArgs: [cutoff]);
    }

    if (maxRecords > 0) {
      final r = await db.rawQuery('SELECT COUNT(*) as c FROM $_tableLocations');
      final count = (r.first['c'] as num?)?.toInt() ?? 0;
      if (count > maxRecords) {
        final toDelete = count - maxRecords;
        final ids = await db.rawQuery(
          'SELECT id FROM $_tableLocations ORDER BY timestamp ASC LIMIT ?',
          [toDelete],
        );
        if (ids.isNotEmpty) {
          final placeholders = List.filled(ids.length, '?').join(',');
          await db.rawDelete(
            'DELETE FROM $_tableLocations WHERE id IN ($placeholders)',
            ids.map((e) => e['id']).toList(),
          );
        }
      }
    }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  static LocationRecord _rowToRecord(Map<String, dynamic> row) {
    return LocationRecord(
      id: row['id'] as int,
      latitude: (row['latitude'] as num).toDouble(),
      longitude: (row['longitude'] as num).toDouble(),
      timestamp: row['timestamp'] as int,
      accuracy: row['accuracy'] != null ? (row['accuracy'] as num).toDouble() : null,
      altitude: row['altitude'] != null ? (row['altitude'] as num).toDouble() : null,
      speed: row['speed'] != null ? (row['speed'] as num).toDouble() : null,
      bearing: row['bearing'] != null ? (row['bearing'] as num).toDouble() : null,
      provider: row['provider'] as String?,
      sessionId: row['session_id'] as String?,
    );
  }
}
