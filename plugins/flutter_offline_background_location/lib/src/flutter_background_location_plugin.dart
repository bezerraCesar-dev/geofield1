import 'dart:math';

import 'package:flutter/services.dart';

import 'database/plugin_db_helper.dart';
import 'models/background_location_config.dart';
import 'models/location_record.dart';

const String _channelName = 'com.example.flutter_background_location/service';

/// Implementation of the plugin. Not exported; use [FlutterBackgroundLocation] from main lib.
class FlutterBackgroundLocationPlugin {
  FlutterBackgroundLocationPlugin._();
  static final FlutterBackgroundLocationPlugin _instance = FlutterBackgroundLocationPlugin._();
  static FlutterBackgroundLocationPlugin get instance => _instance;

  static const MethodChannel _channel = MethodChannel(_channelName);

  BackgroundLocationConfig? _config;
  final PluginDbHelper _db = PluginDbHelper.instance;

  BackgroundLocationConfig? get config => _config;

  Future<void> configure(BackgroundLocationConfig config) async {
    _config = config;
    if (config.databasePath != null) {
      _db.setPathOverride(config.databasePath);
    }
    await _channel.invokeMethod('configure', config.toMap());
  }

  Future<void> initialize() async {
    final c = _config;
    if (c != null && c.databasePath != null) {
      _db.setPathOverride(c.databasePath);
    }
    await _db.ensureDatabase();
    if (c != null) {
      await _db.runCleanup(retentionDays: c.retentionDays, maxRecords: c.maxRecords);
    }
    await _channel.invokeMethod('initialize', null);
  }

  Future<void> startTracking() async {
    final c = _config;
    if (c == null) {
      throw StateError('Call configure() before startTracking()');
    }
    await _db.ensureDatabase();
    await _db.runCleanup(retentionDays: c.retentionDays, maxRecords: c.maxRecords);
    final dbPath = await _dbPath();
    final sessionId = _generateSessionId();
    await _channel.invokeMethod('startLocationService', {
      'dbPath': dbPath,
      'sessionId': sessionId,
      'intervalMinutes': c.intervalMinutes,
      'accuracy': c.accuracy.name,
      'notificationChannelId': c.notificationChannelId,
      'notificationTitle': c.notificationTitle,
      'notificationBody': c.notificationBody,
    });
  }

  Future<void> stopTracking() async {
    await _channel.invokeMethod('stopLocationService', null);
  }

  Future<List<LocationRecord>> getLocations({
    int? limit,
    int? sinceTimestamp,
    String? sessionId,
  }) async {
    await _db.ensureDatabase();
    return _db.getLocations(
      limit: limit,
      sinceTimestamp: sinceTimestamp,
      sessionId: sessionId,
    );
  }

  Future<LocationRecord?> getLastLocation() async {
    await _db.ensureDatabase();
    return _db.getLastLocation();
  }

  Future<void> runCleanup() async {
    final c = _config;
    if (c == null) return;
    await _db.ensureDatabase();
    await _db.runCleanup(retentionDays: c.retentionDays, maxRecords: c.maxRecords);
  }

  /// Deletes all stored location records.
  Future<void> clearAllLocations() async {
    await _db.ensureDatabase();
    await _db.clearAllLocations();
  }

  Future<String> _dbPath() async {
    return await _db.databasePath;
  }

  static String _generateSessionId() {
    final r = Random();
    return '${DateTime.now().millisecondsSinceEpoch}_${r.nextInt(0x7FFFFFFF)}';
  }
}
