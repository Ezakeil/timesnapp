// NTP stub — real implementation should use an NTP client and multiple
// servers with retries, timeouts, and certificate checks when applicable.

import 'dart:async';

class NtpResult {
  final DateTime fetchedUtc;
  final Duration roundTrip;
  NtpResult(this.fetchedUtc, this.roundTrip);
}

Future<NtpResult> queryNtpServer(String host, {Duration timeout = const Duration(seconds: 5)}) async {
  // This is a stubbed implementation returning system time. Replace with
  // a proper NTP client in Step 2.
  final start = DateTime.now().toUtc();
  await Future<void>.delayed(Duration(milliseconds: 20));
  final end = DateTime.now().toUtc();
  return NtpResult(start.add(end.difference(start) ~/ 2), end.difference(start));
}
