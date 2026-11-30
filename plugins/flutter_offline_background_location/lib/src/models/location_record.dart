/// A single location record stored by the plugin.
class LocationRecord {
  const LocationRecord({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.timestamp,
    this.accuracy,
    this.altitude,
    this.speed,
    this.bearing,
    this.provider,
    this.sessionId,
  });

  /// Unique row id in the database.
  final int id;
  /// Latitude in degrees.
  final double latitude;
  /// Longitude in degrees.
  final double longitude;
  /// Time when the location was recorded (milliseconds since epoch).
  final int timestamp;
  /// Accuracy radius in meters, if available.
  final double? accuracy;
  /// Altitude in meters, if available.
  final double? altitude;
  /// Speed in m/s, if available.
  final double? speed;
  /// Bearing in degrees (0–360), if available.
  final double? bearing;
  /// Provider name (e.g. gps, network, fused), if available.
  final String? provider;
  /// Session id for this tracking session, if available.
  final String? sessionId;

  /// [timestamp] as a [DateTime].
  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(timestamp);

  factory LocationRecord.fromMap(Map<String, dynamic> map) {
    return LocationRecord(
      id: map['id'] as int,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      timestamp: map['timestamp'] as int,
      accuracy: map['accuracy'] != null ? (map['accuracy'] as num).toDouble() : null,
      altitude: map['altitude'] != null ? (map['altitude'] as num).toDouble() : null,
      speed: map['speed'] != null ? (map['speed'] as num).toDouble() : null,
      bearing: map['bearing'] != null ? (map['bearing'] as num).toDouble() : null,
      provider: map['provider'] as String?,
      sessionId: map['sessionId'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'latitude': latitude,
      'longitude': longitude,
      'timestamp': timestamp,
      'accuracy': accuracy,
      'altitude': altitude,
      'speed': speed,
      'bearing': bearing,
      'provider': provider,
      'sessionId': sessionId,
    };
  }
}
