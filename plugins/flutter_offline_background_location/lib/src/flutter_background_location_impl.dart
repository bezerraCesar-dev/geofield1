import 'flutter_background_location_plugin.dart';
import 'models/background_location_config.dart';
import 'models/location_record.dart';

/// Public API for background location tracking.
/// Use [configure], then [initialize], then [startTracking] / [stopTracking].
class FlutterBackgroundLocation {
  FlutterBackgroundLocation._();
  static final FlutterBackgroundLocation _instance = FlutterBackgroundLocation._();

  /// Singleton instance for the plugin API.
  static FlutterBackgroundLocation get instance => _instance;

  static FlutterBackgroundLocationPlugin get _p => FlutterBackgroundLocationPlugin.instance;

  /// Set configuration. Call before [initialize] or [startTracking].
  Future<void> configure(BackgroundLocationConfig config) => _p.configure(config);

  /// Create database and run retention/cleanup. Call before first [startTracking].
  Future<void> initialize() => _p.initialize();

  /// Start foreground location tracking. Generates a new session id.
  Future<void> startTracking() => _p.startTracking();

  /// Stop foreground location tracking.
  Future<void> stopTracking() => _p.stopTracking();

  /// Get stored locations with optional filters.
  Future<List<LocationRecord>> getLocations({
    int? limit,
    int? sinceTimestamp,
    String? sessionId,
  }) =>
      _p.getLocations(limit: limit, sinceTimestamp: sinceTimestamp, sessionId: sessionId);

  /// Get the most recent location record, if any.
  Future<LocationRecord?> getLastLocation() => _p.getLastLocation();

  /// Run retention/maxRecords cleanup manually.
  Future<void> runCleanup() => _p.runCleanup();

  /// Delete all stored location records.
  Future<void> clearAllLocations() => _p.clearAllLocations();
}
