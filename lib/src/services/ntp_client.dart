import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:anti_fraud_timestamp_camera/domain/entities/ntp_query_result.dart';

/// NTP client for fetching verified network time.
class NtpClient {
  static const List<String> _ntpServerPool = [
    'pool.ntp.org',
    'time.nist.gov',
    'time.google.com',
    'time.cloudflare.com',
  ];

  static const int _ntpPort = 123;
  static const Duration _defaultTimeout = Duration(seconds: 5);

  /// Query a single NTP server and return the result.
  static Future<NtpQueryResult> querySingleServer(
    String serverName, {
    Duration timeout = _defaultTimeout,
  }) async {
    final stopwatch = Stopwatch()..start();

    try {
      // Resolve hostname first so failures are caught cleanly.
      final addresses = await InternetAddress.lookup(serverName);
      if (addresses.isEmpty) {
        return NtpQueryResult.failed(
          serverName: serverName,
          errorMessage: 'DNS lookup returned no addresses',
        );
      }

      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);

      try {
        // Build the 48-byte NTP request packet.
        final request = Uint8List(48);
        request[0] = 0x1B; // LI=0, VN=3, Mode=3 (client)

        socket.send(request, addresses.first, _ntpPort);

        // Use a Completer + timeout instead of RawSocketOption which is
        // not available on all Dart/platform versions.
        final completer = Completer<DateTime?>();

        // Listen for incoming datagrams.
        final sub = socket.listen((event) {
          if (event == RawSocketEvent.read) {
            final datagram = socket.receive();
            if (datagram != null && datagram.data.length >= 44) {
              final transmitBytes = datagram.data.sublist(40, 44);
              final ntpSeconds = _bytesToUint32(transmitBytes);
              const int ntpUnixDelta = 2208988800;
              final unixSeconds = ntpSeconds - ntpUnixDelta;
              final time = DateTime.fromMillisecondsSinceEpoch(
                unixSeconds * 1000,
                isUtc: true,
              );
              if (!completer.isCompleted) completer.complete(time);
            }
          }
        });

        // Race between datagram arrival and timeout.
        DateTime? ntpTime;
        try {
          ntpTime = await completer.future.timeout(timeout, onTimeout: () => null);
        } catch (_) {
          ntpTime = null;
        } finally {
          await sub.cancel();
        }

        stopwatch.stop();

        if (ntpTime == null) {
          return NtpQueryResult.failed(
            serverName: serverName,
            errorMessage: 'No response received within timeout',
          );
        }

        return NtpQueryResult(
          receivedUtc: ntpTime,
          roundTripMs: stopwatch.elapsedMilliseconds,
          serverName: serverName,
          isSuccessful: true,
        );
      } finally {
        socket.close();
      }
    } catch (e) {
      stopwatch.stop();
      return NtpQueryResult.failed(
        serverName: serverName,
        errorMessage: e.toString(),
      );
    }
  }

  /// Try each server in order, return the first successful result.
  static Future<NtpQueryResult?> queryBestServer({
    Duration timeout = _defaultTimeout,
  }) async {
    for (final server in _ntpServerPool) {
      final result = await querySingleServer(server, timeout: timeout);
      if (result.isSuccessful) return result;
    }
    return null;
  }

  /// Convert 4 big-endian bytes to a 32-bit unsigned integer.
  static int _bytesToUint32(Uint8List bytes) {
    return (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
  }
}