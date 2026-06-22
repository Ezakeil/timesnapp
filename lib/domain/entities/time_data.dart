/// Represents verified network time from NTP.
class TimeData {
  /// UTC time fetched from NTP server.
  final DateTime utcDateTime;

  /// Time zone offset from UTC (e.g., Duration(hours: 1) for UTC+1).
  final Duration? timezoneOffset;

  /// IANA timezone identifier (e.g., "Europe/London").
  final String? timezoneIdentifier;

  /// Whether this time was verified via network (true) or fallback local (false).
  final bool isVerified;

  /// Name of the NTP server that was used (if verified).
  final String? ntpServerUsed;

  /// Round-trip time to NTP server in milliseconds.
  final Duration? roundTripTime;

  TimeData({
    required this.utcDateTime,
    this.timezoneOffset,
    this.timezoneIdentifier,
    required this.isVerified,
    this.ntpServerUsed,
    this.roundTripTime,
  });

  /// Get the local time (UTC + offset).
  DateTime get localDateTime {
    if (timezoneOffset == null) return utcDateTime;
    return utcDateTime.add(timezoneOffset!);
  }

  /// Create a copy with optional field overrides.
  TimeData copyWith({
    DateTime? utcDateTime,
    Duration? timezoneOffset,
    String? timezoneIdentifier,
    bool? isVerified,
    String? ntpServerUsed,
    Duration? roundTripTime,
  }) {
    return TimeData(
      utcDateTime: utcDateTime ?? this.utcDateTime,
      timezoneOffset: timezoneOffset ?? this.timezoneOffset,
      timezoneIdentifier: timezoneIdentifier ?? this.timezoneIdentifier,
      isVerified: isVerified ?? this.isVerified,
      ntpServerUsed: ntpServerUsed ?? this.ntpServerUsed,
      roundTripTime: roundTripTime ?? this.roundTripTime,
    );
  }

  @override
  String toString() =>
      'TimeData(verified: $isVerified, utc: $utcDateTime, tz: $timezoneIdentifier)';
}
