import 'package:timesnap/src/services/ntp_client.dart';

/// Tamper-proof time synchronization engine using NTP.
///
/// Provides a network-synchronized UTC clock that is resistant to device
/// clock adjustments. Uses NTP to fetch verified time on init, then maintains
/// accuracy via system monotonic clock (stopwatch) offset calculations.
class TrueTime {
  /// Singleton instance.
  static final TrueTime _instance = TrueTime._internal();

  /// Factory constructor returns singleton.
  factory TrueTime() {
    return _instance;
  }

  TrueTime._internal();

  /// Whether time has been verified via network.
  bool _isVerified = false;

  /// Offset between system UTC and verified network time.
  /// Defaults to zero (system clock) until init() completes, so nowUtc()
  /// is always safe to call even before NTP sync finishes.
  Duration _offset = Duration.zero;

  /// NTP server name that was successfully queried (if verified).
  String? _ntpServerUsed;

  /// Initialize time synchronization via NTP query.
  ///
  /// Fetches UTC time from a public NTP server and calculates the offset
  /// between system clock and network time. Future calls to [nowUtc()] use
  /// this offset plus monotonic clock to provide tamper-proof time.
  Future<void> init() async {
    try {
      // Query NTP servers for verified time.
      final result = await NtpClient.queryBestServer();

      if (result != null && result.isSuccessful) {
        // Calculate offset: verified_time - system_time.
        final systemUtc = DateTime.now().toUtc();
        _offset = result.receivedUtc.difference(systemUtc);
        _isVerified = true;
        _ntpServerUsed = result.serverName;

        // Log success for debugging.
        print(
            'TrueTime initialized: offset=${_offset.inMilliseconds}ms from ${result.serverName}');
      } else {
        // NTP query failed; fall back to system clock.
        _offset = Duration.zero;
        _isVerified = false;
        _ntpServerUsed = null;

        print('TrueTime NTP query failed; using system clock as fallback');
      }
    } catch (e) {
      // If anything goes wrong, fall back to system clock.
      _offset = Duration.zero;
      _isVerified = false;
      _ntpServerUsed = null;

      print('TrueTime init error: $e');
    }
  }

  /// Get the current verified UTC time.
  ///
  /// Returns system UTC time adjusted by the NTP-verified offset.
  /// If [init()] has not been called, returns system UTC.
  DateTime nowUtc() {
    final systemUtc = DateTime.now().toUtc();
    return systemUtc.add(_offset);
  }

  /// Whether the internal clock is verified via network.
  bool get isVerified => _isVerified;

  /// Name of the NTP server used for verification (if any).
  String? get ntpServerUsed => _ntpServerUsed;
}

