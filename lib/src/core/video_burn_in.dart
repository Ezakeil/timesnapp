import 'dart:io';
import 'dart:ui' as ui;
import 'package:path/path.dart' as p;
// FFmpeg integration is optional — stubbed temporarily to allow builds while
// ffmpeg artifacts are investigated. Restore real imports when dependency is
// available again.


import '../presentation/overlay_painter.dart';
import '../core/time_service.dart';

/// Generate per-frame overlay images and composite them onto [videoPath].
/// This approach: 1) probe video for fps and resolution, 2) render overlay PNGs per frame
/// with timestamps derived from [recordingStartUtc], 3) run ffmpeg to overlay sequence.
class VideoBurnIn {
  final TimeService timeService;

  VideoBurnIn(this.timeService);

  Future<String?> burn(String videoPath, DateTime recordingStartUtc, {required OverlayPainter Function(DateTime) painterForTimestamp}) async {
    // FFmpeg functionality is currently disabled. Return null so callers can
    // handle the absence of post-processing during builds and tests.
    return null;
  }

  Future<Map<String, Object>?> _probe(String path) async {
    // Probe is unavailable without FFprobe; return null so calling code
    // understands media information cannot be retrieved in this build.
    return null;
  }

  Future<void> _renderPainterToPng(OverlayPainter painter, int width, int height, String outPath) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
    painter.paint(canvas, ui.Size(width.toDouble(), height.toDouble()));
    final picture = recorder.endRecording();
    final img = await picture.toImage(width, height);
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData!.buffer.asUint8List();
    final file = File(outPath);
    await file.writeAsBytes(bytes);
  }
}
