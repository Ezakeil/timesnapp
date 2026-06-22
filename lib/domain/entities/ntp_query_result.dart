/// Result from a single NTP query to a server.
class NtpQueryResult {
  /// UTC time received from the NTP server.
  final DateTime receivedUtc;

  /// Round-trip time (network latency) in milliseconds.
  final int roundTripMs;

  /// Name of the NTP server that was queried.
  final String serverName;

  /// Whether the query was successful.
  final bool isSuccessful;

  /// Error message if the query failed.
  final String? errorMessage;

  NtpQueryResult({
    required this.receivedUtc,
    required this.roundTripMs,
    required this.serverName,
    required this.isSuccessful,
    this.errorMessage,
  });

  /// Create a failed result.
  factory NtpQueryResult.failed({
    required String serverName,
    required String errorMessage,
  }) {
    return NtpQueryResult(
      receivedUtc: DateTime.now().toUtc(),
      roundTripMs: 0,
      serverName: serverName,
      isSuccessful: false,
      errorMessage: errorMessage,
    );
  }

  @override
  String toString() =>
      'NtpQueryResult(server: $serverName, success: $isSuccessful, rtt: ${roundTripMs}ms)';
}
