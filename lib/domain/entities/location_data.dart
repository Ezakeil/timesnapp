/// Represents a geographic location with coordinates and metadata.
class LocationData {
  /// Latitude in decimal degrees (-90 to 90).
  final double latitude;

  /// Longitude in decimal degrees (-180 to 180).
  final double longitude;

  /// Accuracy radius in meters.
  final double accuracy;

  /// Altitude in meters (optional).
  final double? altitude;

  /// Speed in m/s (optional).
  final double? speed;

  /// Reverse-geocoded address string.
  /// Format: "Street, Town/City, Postcode, Country"
  final String? address;

  /// IANA timezone identifier (e.g., "Europe/London", "America/New_York").
  final String? timezoneIdentifier;

  /// Unix timestamp when this location was obtained.
  final int timestampMs;

  LocationData({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.altitude,
    this.speed,
    this.address,
    this.timezoneIdentifier,
    required this.timestampMs,
  });

  /// Create a copy with optional field overrides.
  LocationData copyWith({
    double? latitude,
    double? longitude,
    double? accuracy,
    double? altitude,
    double? speed,
    String? address,
    String? timezoneIdentifier,
    int? timestampMs,
  }) {
    return LocationData(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      accuracy: accuracy ?? this.accuracy,
      altitude: altitude ?? this.altitude,
      speed: speed ?? this.speed,
      address: address ?? this.address,
      timezoneIdentifier: timezoneIdentifier ?? this.timezoneIdentifier,
      timestampMs: timestampMs ?? this.timestampMs,
    );
  }

  @override
  String toString() =>
      'LocationData(lat: $latitude, lng: $longitude, tz: $timezoneIdentifier, addr: $address)';
}
