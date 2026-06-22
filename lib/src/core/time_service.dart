import 'dart:async';

import 'package:ntp/ntp.dart';

/// True Time (NTP) syncing engine.
class TimeService {
  Duration _offset = Duration.zero;
  bool online = false;
  final Stopwatch _stopwatch = Stopwatch();
  Timer? _ticker;

  TimeService();

  /// Initialize NTP sync and start monotonic ticker.
  Future<void> initialize({Duration retryInterval = const Duration(seconds: 30)}) async {
    _stopwatch.start();
    await _syncOnce();
    // Start periodic sync in background.
    _ticker = Timer.periodic(retryInterval, (_) async => await _syncOnce());
  }

  Future<void> _syncOnce() async {
    try {
      final DateTime ntpTime = await NTP.now();
      final DateTime systemUtc = DateTime.now().toUtc();
      _offset = ntpTime.toUtc().difference(systemUtc);
      online = true;
    } catch (e) {
      // Keep previous offset if offline; mark offline state.
      online = false;
    }
  }

  /// Returns the current "True Time" as a DateTime adjusted by NTP offset.
  DateTime now() {
    final DateTime systemNow = DateTime.now().toUtc();
    final elapsed = _stopwatch.elapsed;
    // Use systemNow (which already includes uptime) plus offset.
    return systemNow.add(_offset).toLocal();
  }

  /// Stream of ticks every second aligned to wall clock seconds.
  Stream<DateTime> tickStream() async* {
    while (true) {
      yield now();
      await Future.delayed(Duration(seconds: 1) - Duration(milliseconds: now().millisecond));
    }
  }

  void dispose() {
    _ticker?.cancel();
    _stopwatch.stop();
  }
}
