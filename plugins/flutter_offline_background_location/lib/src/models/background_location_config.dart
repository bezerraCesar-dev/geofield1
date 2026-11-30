/// Configuration for background location tracking.
class BackgroundLocationConfig {
  const BackgroundLocationConfig({
    this.intervalMinutes = 1,
    this.accuracy = LocationAccuracy.high,
    this.notificationChannelId = 'flutter_background_location_channel',
    this.notificationTitle = 'Location tracking',
    this.notificationBody = 'Recording your position.',
    this.retentionDays = 0,
    this.maxRecords = 0,
    this.databasePath,
  });

  /// How often to record location (minutes). Default 1.
  final int intervalMinutes;

  /// Location accuracy. Maps to Android accuracy constants.
  final LocationAccuracy accuracy;

  /// Notification channel id (Android). Must be set before starting.
  final String notificationChannelId;

  /// Notification title shown while tracking.
  final String notificationTitle;

  /// Notification body text.
  final String notificationBody;

  /// Keep only this many days of data. 0 = unlimited.
  final int retentionDays;

  /// Maximum number of records to keep. Oldest deleted first. 0 = unlimited.
  final int maxRecords;

  /// Optional custom database path. If null, plugin uses app support directory.
  final String? databasePath;

  Map<String, dynamic> toMap() {
    return {
      'intervalMinutes': intervalMinutes,
      'accuracy': accuracy.name,
      'notificationChannelId': notificationChannelId,
      'notificationTitle': notificationTitle,
      'notificationBody': notificationBody,
      'retentionDays': retentionDays,
      'maxRecords': maxRecords,
      'databasePath': databasePath,
    };
  }
}

/// Location accuracy level; maps to Android accuracy constants.
enum LocationAccuracy {
  /// Coarse accuracy (e.g. network-based).
  low,
  /// Medium accuracy.
  medium,
  /// Fine accuracy (e.g. GPS).
  high,
}
