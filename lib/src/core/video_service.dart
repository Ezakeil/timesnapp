import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import '../core/time_service.dart';
import '../core/location_service.dart';
import '../presentation/overlay_painter.dart';
import 'native_video_bridge.dart';

class _RgbaFrame {
  final Uint8List bytes;
  final int width;
  final int height;
  _RgbaFrame(this.bytes, this.width, this.height);
}

class VideoService {
  CameraController? _controller;
  DateTime? _recordingStartUtc;
  final TimeService timeService;
  final LocationService locationService;

  VideoService(this.timeService, this.locationService);

  Future<void> initialize(CameraController controller) async {
    _controller = controller;
  }

  Future<void> startRecording() async {
    if (_controller == null) throw Exception('CameraController not initialized');
    if (!_controller!.value.isInitialized) throw Exception('Controller not initialized');
    if (_controller!.value.isRecordingVideo) return;
    _recordingStartUtc = timeService.now().toUtc();
    // Try to use native bridge for frame-based recording if available
    try {
      final size = _controller!.value.previewSize;
      final width = size?.width.toInt() ?? 1280;
      final height = size?.height.toInt() ?? 720;
      const fps = 30;
      final tmp = Directory.systemTemp.createTempSync('native_video');
      final out = '${tmp.path}/record.mp4';
      final started = await NativeVideoBridge.startRecording({
        'outputPath': out,
        'width': width,
        'height': height,
        'fps': fps,
        'recordingStartUtcMs': _recordingStartUtc?.millisecondsSinceEpoch
      });
      if (started) {
        // Start camera image stream to push frames to native encoder
        _controller!.stopImageStream();
        _startNativeFrameStream();
        // Also start camera recording as a fallback/source file
        await _controller!.startVideoRecording();
      } else {
        // fallback: start standard camera recording
        await _controller!.startVideoRecording();
      }
    } catch (e) {
      await _controller!.startVideoRecording();
    }
  }

  /// Push a pre-rendered RGBA frame to native encoder. Returns true if accepted.
  Future<bool> pushNativeFrame(Uint8List rgbaBytes) async {
    try {
      return await NativeVideoBridge.pushCameraFrame(rgbaBytes);
    } catch (e) {
      return false;
    }
  }

  // --- Native frame stream handling -------------------------------------------------
  bool _streamingNativeFrames = false;

  void _startNativeFrameStream() {
    if (_controller == null) return;
    if (_streamingNativeFrames) return;
    _streamingNativeFrames = true;
    _controller!.startImageStream((cameraImage) async {
      if (!_streamingNativeFrames) return;
      try {
        final rgba = _convertCameraImageToRgba(cameraImage);
        if (rgba == null) return;

        // Render overlay matching frame size and send both camera and overlay to native compositor
        final overlayBytes = await _renderOverlayToRgba(rgba.width, rgba.height);
        if (overlayBytes != null) {
          await NativeVideoBridge.pushOverlayFrame(overlayBytes);
        }
        // Push raw camera RGBA to native
        await NativeVideoBridge.pushCameraFrame(rgba.bytes);
      } catch (e) {
        // ignore per-frame errors
      }
    });
  }

  void _stopNativeFrameStream() {
    if (!_streamingNativeFrames) return;
    _streamingNativeFrames = false;
    try {
      _controller?.stopImageStream();
    } catch (_) {}
  }

  _RgbaFrame? _convertCameraImageToRgba(CameraImage image) {
    // Supports YUV420 (most Android cameras) and BGRA8888 (iOS) formats
    try {
      if (image.format.group == ImageFormatGroup.yuv420) {
        final width = image.width;
        final height = image.height;
        final yPlane = image.planes[0];
        final uPlane = image.planes[1];
        final vPlane = image.planes[2];

        final yBuffer = yPlane.bytes;
        final uBuffer = uPlane.bytes;
        final vBuffer = vPlane.bytes;

        final uvRowStride = uPlane.bytesPerRow;
        final uvPixelStride = uPlane.bytesPerPixel ?? 1;

        final out = Uint8List(width * height * 4);
        int yp = 0;
        for (int j = 0; j < height; j++) {
          final uvj = (j / 2).floor();
          for (int i = 0; i < width; i++) {
            final uvIndex = uvj * uvRowStride + (i / 2).floor() * uvPixelStride;
            final y = yBuffer[yp] & 0xff;
            final u = uBuffer[uvIndex] & 0xff;
            final v = vBuffer[uvIndex] & 0xff;

            // YUV to RGB (BT.601)
            int r = (y + (1.370705 * (v - 128))).round();
            int g = (y - (0.337633 * (u - 128)) - (0.698001 * (v - 128))).round();
            int b = (y + (1.732446 * (u - 128))).round();

            r = r.clamp(0, 255);
            g = g.clamp(0, 255);
            b = b.clamp(0, 255);

            final outIndex = (j * width + i) * 4;
            out[outIndex] = r;
            out[outIndex + 1] = g;
            out[outIndex + 2] = b;
            out[outIndex + 3] = 255;
            yp++;
          }
        }
        return _RgbaFrame(out, width, height);
      } else if (image.format.group == ImageFormatGroup.bgra8888) {
        final width = image.width;
        final height = image.height;
        final bytes = image.planes[0].bytes;
        // BGRA -> RGBA reorder
        final out = Uint8List(width * height * 4);
        for (int i = 0; i < width * height; i++) {
          final bi = i * 4;
          final b = bytes[bi];
          final g = bytes[bi + 1];
          final r = bytes[bi + 2];
          final a = bytes[bi + 3];
          final oi = i * 4;
          out[oi] = r;
          out[oi + 1] = g;
          out[oi + 2] = b;
          out[oi + 3] = a;
        }
        return _RgbaFrame(out, width, height);
      }
    } catch (e) {
      return null;
    }
    return null;
  }

  Future<Uint8List?> _renderOverlayToRgba(int width, int height) async {
    try {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));

      // Draw transparent background
      final paint = ui.Paint()..color = const ui.Color(0x00000000);
      canvas.drawRect(ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), paint);

      // Use existing OverlayPainter to render the exact app overlay
      final painter = OverlayPainter(
        nowGetter: () => timeService.now(),
        addressGetter: () => locationService.formattedAddress(),
        onlineGetter: () => timeService.online,
      );
      painter.paint(canvas, ui.Size(width.toDouble(), height.toDouble()));

      final picture = recorder.endRecording();
      final img = await picture.toImage(width, height);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) return null;
      return bd.buffer.asUint8List();
    } catch (e) {
      return null;
    }
  }

  /// Stops recording and returns the raw file path.
  Future<String?> stopRecording() async {
    if (_controller == null) return null;
    if (!_controller!.value.isRecordingVideo) return null;
    _stopNativeFrameStream();
    final raw = await _controller!.stopVideoRecording();
    return raw.path;
  }

  DateTime? get recordingStartUtc => _recordingStartUtc;
}

