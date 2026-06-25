import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Offset;
import 'package:path_provider/path_provider.dart';

/// Service for managing all camera operations:
/// - Photo capture with overlay burn-in
/// - Video recording (start / stop)
/// - Flash mode cycling (auto → on → off → torch)
/// - Zoom level control
/// - Front / rear camera switching
/// - Image-stream access for live overlay compositing
class CameraService {
  // ---------------------------------------------------------------------------
  // Singleton
  // ---------------------------------------------------------------------------

  static final CameraService _instance = CameraService._internal();

  factory CameraService() => _instance;

  CameraService._internal();

  // ---------------------------------------------------------------------------
  // Private state
  // ---------------------------------------------------------------------------

  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  CameraLensDirection _currentLens = CameraLensDirection.back;
  FlashMode _flashMode = FlashMode.auto;

  /// Minimum zoom supported by the current camera.
  double _minZoom = 1.0;

  /// Maximum zoom supported by the current camera.
  double _maxZoom = 1.0;

  /// Current zoom level.
  double _currentZoom = 1.0;

  /// True once [dispose] has run and no controller method may be called
  /// until a new [startCamera]/[startSpecificCamera] call completes.
  bool _disposed = false;

  /// Serializes startCamera/startSpecificCamera/dispose so they can never
  /// interleave — e.g. a lifecycle-triggered dispose() racing a startCamera()
  /// still awaiting controller.initialize(), which throws "CameraController
  /// used after being disposed" because the disposed instance is still
  /// in-flight inside the earlier call.
  Future<void> _opChain = Future<void>.value();

  Future<T> _runExclusive<T>(Future<T> Function() operation) {
    final result = _opChain.then((_) => operation());
    _opChain = result.then((_) {}, onError: (_) {});
    return result;
  }

  // ---------------------------------------------------------------------------
  // Initialisation
  // ---------------------------------------------------------------------------

  /// Fetch available cameras from the platform. Call once on app start.
  /// Returns true when at least one camera is found.
  Future<bool> initialize() async {
    try {
      _cameras = await availableCameras();
      return _cameras.isNotEmpty;
    } catch (e) {
      debugPrint('CameraService.initialize error: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Camera lifecycle
  // ---------------------------------------------------------------------------

  /// Start (or restart) the camera for [lens].
  /// Disposes the previous controller automatically.
  /// Returns true on success.
  Future<bool> startCamera(CameraLensDirection lens) =>
      _runExclusive(() => _startCamera(lens));

  Future<bool> _startCamera(CameraLensDirection lens) async {
    try {
      final camera = _cameras.firstWhere(
        (c) => c.lensDirection == lens,
        orElse: () => _cameras.first,
      );

      // Safely dispose the old controller.
      await _safeDisposeController();

      _disposed = false;
      final newController = CameraController(
        camera,
        ResolutionPreset.veryHigh,
        enableAudio: true,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.yuv420
            : ImageFormatGroup.bgra8888,
      );
      _controller = newController;

      await newController.initialize();
      if (_disposed || _controller != newController) return false;
      _currentLens = lens;

      // Cache zoom bounds for this camera.
      _minZoom = await newController.getMinZoomLevel();
      _maxZoom = await newController.getMaxZoomLevel();
      if (_disposed || _controller != newController) return false;
      _currentZoom = _minZoom.clamp(1.0, _maxZoom);

      // Apply the persisted flash mode (ignore errors on front camera).
      try {
        await newController.setFlashMode(_flashMode);
      } catch (_) {
        // Front cameras typically have no flash; swallow silently.
      }

      return true;
    } catch (e) {
      debugPrint('CameraService.startCamera error: $e');
      return false;
    }
  }

  /// Toggle between front and rear camera.
  Future<bool> flipCamera() async {
    final next = _currentLens == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    return startCamera(next);
  }

  /// All back-facing cameras (normal, wide, telephoto).
  List<CameraDescription> get backCameras =>
      _cameras.where((c) => c.lensDirection == CameraLensDirection.back).toList();

  /// Start a specific camera by description (for wide-angle switching).
  Future<bool> startSpecificCamera(CameraDescription camera) =>
      _runExclusive(() => _startSpecificCamera(camera));

  Future<bool> _startSpecificCamera(CameraDescription camera) async {
    try {
      await _safeDisposeController();
      _disposed = false;
      final newController = CameraController(
        camera,
        ResolutionPreset.veryHigh,
        enableAudio: true,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.yuv420
            : ImageFormatGroup.bgra8888,
      );
      _controller = newController;
      await newController.initialize();
      if (_disposed || _controller != newController) return false;
      _currentLens = camera.lensDirection;
      _minZoom = await newController.getMinZoomLevel();
      _maxZoom = await newController.getMaxZoomLevel();
      if (_disposed || _controller != newController) return false;
      _currentZoom = _minZoom.clamp(1.0, _maxZoom);
      try { await newController.setFlashMode(_flashMode); } catch (_) {}
      return true;
    } catch (e) {
      debugPrint('CameraService.startSpecificCamera error: $e');
      return false;
    }
  }

  Future<void> _safeDisposeController() async {
    try {
      final old = _controller;
      _controller = null;
      await old?.dispose();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------

  /// The active [CameraController], or null if not yet initialised.
  CameraController? get controller => _controller;

  /// All cameras found on this device.
  List<CameraDescription> get cameras => _cameras;

  /// Which lens is currently active.
  CameraLensDirection get currentLens => _currentLens;

  /// Whether the camera controller is ready (and not mid/post-disposal).
  bool get isInitialized =>
      !_disposed && (_controller?.value.isInitialized ?? false);

  /// Whether the camera is actively recording video.
  bool get isRecording =>
      !_disposed && (_controller?.value.isRecordingVideo ?? false);

  /// Current flash mode.
  FlashMode get currentFlashMode => _flashMode;

  /// Flash is hardware-supported on rear cameras; front cameras typically lack one.
  bool get supportsFlash =>
      _controller != null && _currentLens == CameraLensDirection.back;

  /// Autofocus is assumed available on all modern Android / iOS cameras.
  bool get supportsAutoFocus => _controller != null;

  /// Current zoom level (1.0 = no zoom).
  double get currentZoom => _currentZoom;

  /// Minimum zoom available on the current camera.
  double get minZoom => _minZoom;

  /// Maximum zoom available on the current camera.
  double get maxZoom => _maxZoom;

  // ---------------------------------------------------------------------------
  // Flash
  // ---------------------------------------------------------------------------

  /// Apply a specific flash mode. Silently swallowed on front cameras.
  Future<void> setFlashMode(FlashMode mode) async {
    try {
      if (!isInitialized) return;
      await _controller!.setFlashMode(mode);
      _flashMode = mode;
    } catch (e) {
      debugPrint('CameraService.setFlashMode error: $e');
    }
  }

  /// Cycle: auto → always on → off → torch → auto.
  /// Returns the new [FlashMode].
  Future<FlashMode> cycleFlashMode() async {
    FlashMode next;
    if (_flashMode == FlashMode.auto) {
      next = FlashMode.always;
    } else if (_flashMode == FlashMode.always) {
      next = FlashMode.off;
    } else if (_flashMode == FlashMode.off) {
      next = FlashMode.torch;
    } else {
      next = FlashMode.auto;
    }
    await setFlashMode(next);
    return next;
  }

  /// Short text label for the current flash mode (for the top bar icon).
  String get flashModeLabel {
    if (_flashMode == FlashMode.auto) return 'AUTO';
    if (_flashMode == FlashMode.always) return 'ON';
    if (_flashMode == FlashMode.off) return 'OFF';
    if (_flashMode == FlashMode.torch) return 'TORCH';
    return 'AUTO';
  }

  // ---------------------------------------------------------------------------
  // Zoom
  // ---------------------------------------------------------------------------

  /// Set zoom to [level], clamped between [minZoom] and [maxZoom].
  Future<void> setZoomLevel(double level) async {
    try {
      if (!isInitialized) return;
      final clamped = level.clamp(_minZoom, _maxZoom);
      await _controller!.setZoomLevel(clamped);
      _currentZoom = clamped;
    } catch (e) {
      debugPrint('CameraService.setZoomLevel error: $e');
    }
  }

  /// Zoom to a named multiplier string such as "0.5x" or "2x".
  Future<void> setZoomByLabel(String label) async {
    final raw = double.tryParse(label.replaceAll('x', '')) ?? 1.0;
    await setZoomLevel(raw);
  }

  // ---------------------------------------------------------------------------
  // Photo capture
  // ---------------------------------------------------------------------------

  /// Capture a still photo and return the [XFile] (camera-native JPEG).
  /// Returns null on failure or if capture is already in progress.
  Future<XFile?> takePicture() async {
    try {
      if (_controller == null || !isInitialized) return null;
      if (_controller!.value.isTakingPicture) return null;
      return await _controller!.takePicture();
    } catch (e) {
      debugPrint('CameraService.takePicture error: $e');
      return null;
    }
  }

  /// Capture a photo and burn the overlay on top of it at full sensor resolution.
  ///
  /// [overlayPainterCallback] receives a [ui.Canvas] and [ui.Size] matching
  /// the full sensor resolution — pixel-perfect WYSIWYG overlay rendering.
  ///
  /// Returns the path of the final composited PNG, or null on failure.
  Future<String?> takePictureWithOverlay({
    required void Function(ui.Canvas canvas, ui.Size size) overlayPainterCallback,
    String filenamePrefix = 'timesnap',
  }) async {
    try {
      final xfile = await takePicture();
      if (xfile == null) return null;

      final imageBytes = await xfile.readAsBytes();

      // Decode camera JPEG to a ui.Image.
      final codec = await ui.instantiateImageCodec(imageBytes);
      final frame = await codec.getNextFrame();
      final srcImage = frame.image;

      final w = srcImage.width.toDouble();
      final h = srcImage.height.toDouble();

      // Composite camera image + overlay onto a single canvas.
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, w, h));

      // Draw original camera image first.
      canvas.drawImage(srcImage, ui.Offset.zero, ui.Paint());

      // Draw overlay at full sensor resolution on top.
      overlayPainterCallback(canvas, ui.Size(w, h));

      final picture = recorder.endRecording();
      final composited = await picture.toImage(srcImage.width, srcImage.height);
      final byteData =
          await composited.toByteData(format: ui.ImageByteFormat.png);

      if (byteData == null) return null;

      final outBytes = byteData.buffer.asUint8List();
      final dir = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      final outFile = File('${dir.path}/${filenamePrefix}_$timestamp.png');
      await outFile.writeAsBytes(outBytes);

      return outFile.path;
    } catch (e) {
      debugPrint('CameraService.takePictureWithOverlay error: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Video recording
  // ---------------------------------------------------------------------------

  /// Begin video recording. Returns true if recording started successfully.
  Future<bool> startVideoRecording() async {
    try {
      if (_controller == null || !isInitialized) return false;
      if (isRecording) return false;
      await _controller!.startVideoRecording();
      return true;
    } catch (e) {
      debugPrint('CameraService.startVideoRecording error: $e');
      return false;
    }
  }

  /// Stop video recording and return the [XFile] of the recorded clip.
  /// Returns null on failure.
  Future<XFile?> stopVideoRecording() async {
    try {
      if (_controller == null || !isRecording) return null;
      return await _controller!.stopVideoRecording();
    } catch (e) {
      debugPrint('CameraService.stopVideoRecording error: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Image stream (for live overlay compositing / native video bridge)
  // ---------------------------------------------------------------------------

  /// Start receiving raw camera frames via [onFrame].
  /// Used by VideoService to push frames to the native encoder with overlay.
  Future<void> startImageStream(void Function(CameraImage) onFrame) async {
    try {
      if (_controller == null || !isInitialized) return;
      if (_controller!.value.isStreamingImages) return;
      await _controller!.startImageStream(onFrame);
    } catch (e) {
      debugPrint('CameraService.startImageStream error: $e');
    }
  }

  /// Stop the raw camera image stream.
  Future<void> stopImageStream() async {
    try {
      if (_controller?.value.isStreamingImages ?? false) {
        await _controller!.stopImageStream();
      }
    } catch (e) {
      debugPrint('CameraService.stopImageStream error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Focus & exposure
  // ---------------------------------------------------------------------------

  /// Set the focus and exposure point at normalised [point]
  /// (values in 0.0–1.0 relative to the preview widget).
  Future<void> setFocusAndExposurePoint(Offset point) async {
    try {
      if (_controller == null || !isInitialized) return;
      await _controller!.setFocusPoint(point);
      // Re-check: the controller may have been disposed while awaiting above.
      if (_controller == null || !isInitialized) return;
      await _controller!.setExposurePoint(point);
    } catch (e) {
      debugPrint('CameraService.setFocusAndExposurePoint error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Dispose
  // ---------------------------------------------------------------------------

  /// Release all camera resources. Call when the widget tree is torn down.
  Future<void> dispose() {
    // Set immediately (not queued) so any startCamera/startSpecificCamera
    // operation already in flight observes it at its next check and bails
    // out cooperatively instead of touching a controller this call is about
    // to dispose underneath it.
    _disposed = true;
    return _runExclusive(() => _safeDisposeController());
  }
}