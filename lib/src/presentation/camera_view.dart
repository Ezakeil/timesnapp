import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;

import 'package:timesnap/src/core/app_state.dart';
import 'package:timesnap/src/core/settings_service.dart';
import 'package:timesnap/src/core/native_image_channel.dart';
import 'package:timesnap/src/presentation/settings_panel.dart';
import 'package:timesnap/src/presentation/overlay_painter.dart';
import 'package:timesnap/src/utils/gallery_browser.dart';
import 'package:timesnap/src/utils/gallery_saver.dart';
import 'package:timesnap/src/presentation/gallery_page.dart';

// ─────────────────────────────────────────────────────────────────────────────
// JPEG encode helper — runs in background isolate via compute().
// Only does the lightweight final encode; all heavy work (decode, rotate,
// composite) is handled by dart:ui on the main thread using native codecs
// and GPU-accelerated canvas operations.
// ─────────────────────────────────────────────────────────────────────────────

class _JpegEncodeParams {
  final Uint8List rgbaPixels;
  final int       width;
  final int       height;
  const _JpegEncodeParams({required this.rgbaPixels, required this.width, required this.height});
}

Uint8List? _encodeRgbaToJpeg(_JpegEncodeParams p) {
  try {
    final image = img.Image.fromBytes(
      width: p.width,
      height: p.height,
      bytes: p.rgbaPixels.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    return Uint8List.fromList(img.encodeJpg(image, quality: 92));
  } catch (e) {
    return null;
  }
}


// ─────────────────────────────────────────────────────────────────────────────
// CameraView
// ─────────────────────────────────────────────────────────────────────────────
class CameraView extends StatefulWidget {
  const CameraView({super.key});

  @override
  State<CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<CameraView>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {

  late AppState _appState;
  final SettingsService _svc = SettingsService();

  // overlay settings
  bool   _use24Hour    = true;
  bool   _useDdMm      = true;
  Color  _fontColor    = Colors.white;
  double _stampScale   = 1.0;

  // camera state
  FlashMode _flashMode   = FlashMode.auto;
  double    _currentZoom = 1.0;
  double    _maxZoom     = 8.0;
  double    _baseZoom    = 1.0;
  String    _selZoom     = '1.0x';

  // capture
  bool     _isCapturing = false;
  bool     _isRecording = false;
  Duration _recDur      = Duration.zero;
  Timer?   _recTimer;

  // Rolling YUV buffer — pre-allocated, overwritten every other frame.
  Uint8List? _yBuf, _uBuf, _vBuf;
  int  _fW = 0, _fH = 0, _yStr = 0, _uvStr = 0, _uvPx = 0;
  bool _hasFrame = false;
  bool _streamOn = false;
  int  _frameTick = 0;

  // Shutter flash
  bool _showFlash = false;

  // Device physical rotation (0, 90, 180, 270) — detected from accelerometer
  int _deviceRotation = 0;

  // gallery
  String? _thumb;

  // clock
  late Timer _clockTimer;
  DateTime   _now = DateTime.now();

  // focus
  Offset? _focusPt;
  bool    _showFocus = false;

  // shutter animation
  late AnimationController _shutterAnim;

  // viewport aspect cached for crop pipeline
  double _viewportAspect = 9.0 / 16.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _shutterAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      lowerBound: 0.88, upperBound: 1.0, value: 1.0,
    );

    _appState = context.read<AppState>();

    Future.microtask(() async {
      await _appState.initialize();
      await _appState.startCamera(CameraLensDirection.back);
      _maxZoom = _appState.cameraService.maxZoom;
      await _loadSettings();
      await _refreshThumb();
      _startStream();
      if (mounted) setState(() {});
    });

    _clockTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      final newNow = _appState.nowUtc.toLocal();
      final ctrl = _appState.cameraService.controller;
      final newRot = _deviceOrientationToDegrees(
          ctrl?.value.deviceOrientation ?? DeviceOrientation.portraitUp);
      if (newNow.second != _now.second || newRot != _deviceRotation) {
        setState(() { _now = newNow; _deviceRotation = newRot; });
      }
    });
  }

  @override
  void dispose() {
    _stopStream();
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer.cancel();
    _recTimer?.cancel();
    _shutterAnim.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` fires for transient system overlays too (permission alerts,
    // ad consent dialogs, Control Center, incoming calls) — tearing the
    // camera down on every one of those races against any startCamera() call
    // still in flight, throwing "CameraController used after being disposed".
    // Only release hardware on a real backgrounding (`paused`).
    if (state == AppLifecycleState.paused) {
      _stopStream();
      // Rebuild once the controller is actually torn down so the widget
      // tree drops its reference instead of trying to render a CameraPreview
      // against an already-disposed controller on the next frame.
      _appState.cameraService.dispose().then((_) {
        if (mounted) setState(() {});
      });
    } else if (state == AppLifecycleState.resumed) {
      _appState.startCamera(_appState.cameraService.currentLens).then((_) {
        _maxZoom = _appState.cameraService.maxZoom;
        _startStream();
        if (mounted) setState(() {});
      });
    }
  }

  // ── YUV STREAM — rolling buffer fills silently, capture grabs from RAM ────

  void _startStream() {
    if (_streamOn) return;
    final ctrl = _appState.cameraService.controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (ctrl.value.isStreamingImages) return;
    try {
      ctrl.startImageStream(_onFrame);
      _streamOn = true;
    } catch (e) {
      debugPrint('Stream start failed: $e');
    }
  }

  void _stopStream() {
    if (!_streamOn) return;
    _streamOn = false;
    _hasFrame = false;
    try { _appState.cameraService.controller?.stopImageStream(); } catch (_) {}
  }

  void _onFrame(CameraImage img) {
    if (img.format.group != ImageFormatGroup.yuv420 || img.planes.length < 3) return;
    _frameTick++;
    if (_frameTick % 2 != 0) return;

    final y = img.planes[0];
    final u = img.planes[1];
    final v = img.planes[2];

    if (_yBuf == null || _yBuf!.length != y.bytes.length) {
      _yBuf = Uint8List(y.bytes.length);
      _uBuf = Uint8List(u.bytes.length);
      _vBuf = Uint8List(v.bytes.length);
    }
    _yBuf!.setAll(0, y.bytes);
    _uBuf!.setAll(0, u.bytes);
    _vBuf!.setAll(0, v.bytes);
    _fW = img.width; _fH = img.height;
    _yStr = y.bytesPerRow; _uvStr = u.bytesPerRow;
    _uvPx = u.bytesPerPixel ?? 1;
    _hasFrame = true;
  }

  // settings
  Future<void> _loadSettings() async {
    final h24   = await _svc.get24Hour();
    final ddmm  = await _svc.getDdMm();
    final fc    = await _svc.getFontColor();
    final scale = await _svc.getStampScale();
    if (!mounted) return;
    setState(() {
      _use24Hour  = h24;
      _useDdMm    = ddmm;
      _fontColor  = Color(fc);
      _stampScale = scale;
    });
  }

  Future<void> _refreshThumb() async {
    final p = await getLatestGalleryMediaPath();
    if (mounted) setState(() => _thumb = p);
  }

  // flash — must pause image stream on Android; camera rejects flash changes while streaming
  Future<void> _cycleFlash() async {
    final ctrl = _appState.cameraService.controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    FlashMode next;
    if      (_flashMode == FlashMode.auto)   next = FlashMode.always;
    else if (_flashMode == FlashMode.always) next = FlashMode.off;
    else if (_flashMode == FlashMode.off)    next = FlashMode.torch;
    else                                     next = FlashMode.auto;
    try {
      _stopStream();
      await ctrl.setFlashMode(next);
      _flashMode = next;
      _startStream();
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Flash error: $e');
      _startStream();
    }
  }

  IconData get _flashIcon {
    if (_flashMode == FlashMode.always) return Icons.flash_on_rounded;
    if (_flashMode == FlashMode.off)    return Icons.flash_off_rounded;
    if (_flashMode == FlashMode.torch)  return Icons.flashlight_on_rounded;
    return Icons.flash_auto_rounded;
  }

  // zoom / lens switching
  int _activeCamIdx = 0; // index into backCameras

  Future<void> _applyZoom(double z) async {
    final c = z.clamp(1.0, _maxZoom);
    await _appState.cameraService.setZoomLevel(c);
    if (mounted) setState(() => _currentZoom = c);
  }

  Future<void> _setZoomLabel(String lbl) async {
    final raw = double.tryParse(lbl.replaceAll('x', '')) ?? 1.0;
    final backs = _appState.cameraService.backCameras;

    if (lbl == '0.5x' && backs.length >= 2) {
      // Wide-angle is the second back camera (index 1)
      if (_activeCamIdx != 1) {
        _stopStream();
        await _appState.cameraService.startSpecificCamera(backs[1]);
        _activeCamIdx = 1;
        _maxZoom = _appState.cameraService.maxZoom;
        _hasFrame = false;
        _startStream();
      }
      if (mounted) setState(() { _selZoom = lbl; _currentZoom = 1.0; });
    } else {
      if (_activeCamIdx != 0 && backs.isNotEmpty) {
        _stopStream();
        await _appState.cameraService.startSpecificCamera(backs[0]);
        _activeCamIdx = 0;
        _maxZoom = _appState.cameraService.maxZoom;
        _hasFrame = false;
        _startStream();
      }
      await _applyZoom(raw);
      if (mounted) setState(() => _selZoom = lbl);
    }
  }

  void _onScaleStart(ScaleStartDetails _) => _baseZoom = _currentZoom;
  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount < 2) return;
    _applyZoom(_baseZoom * d.scale);
  }

  // tap to focus
  void _onTapFocus(TapDownDetails d, Size vpSize) {
    final norm = Offset(
      (d.localPosition.dx / vpSize.width).clamp(0.0, 1.0),
      (d.localPosition.dy / vpSize.height).clamp(0.0, 1.0),
    );
    _appState.cameraService.setFocusAndExposurePoint(norm);
    HapticFeedback.selectionClick();
    setState(() { _focusPt = d.localPosition; _showFocus = true; });
    Future.delayed(const Duration(milliseconds: 1800),
        () { if (mounted) setState(() => _showFocus = false); });
  }

  int _deviceOrientationToDegrees(DeviceOrientation o) {
    switch (o) {
      case DeviceOrientation.portraitUp:    return 0;
      case DeviceOrientation.landscapeLeft: return 270;
      case DeviceOrientation.portraitDown:  return 180;
      case DeviceOrientation.landscapeRight: return 90;
    }
  }

  void _triggerFlash() {
    setState(() => _showFlash = true);
    Future.delayed(const Duration(milliseconds: 80), () {
      if (mounted) setState(() => _showFlash = false);
    });
  }

  // ── PHOTO CAPTURE ────────────────────────────────────────────────────────────
  // Primary: grab YUV frame from rolling RAM buffer (0ms) → native burn in bg.
  // Fallback: takePicture() if stream not active.
  // UI unblocks instantly in both paths.

  Future<void> _capturePhoto() async {
    if (_isCapturing || _isRecording) return;
    HapticFeedback.mediumImpact();
    _shutterAnim.animateTo(0.88).then((_) => _shutterAnim.animateTo(1.0));

    final captureTime = _appState.nowUtc.toLocal();
    final timeStr   = _fmtTime(captureTime);
    final dateStr   = _fmtDate(captureTime);
    final address   = _appState.currentLocation?.address ?? '';
    final isOnline  = _appState.connectivity == ConnectivityStatus.online;
    final fontWhite = _fontColor == Colors.white;
    final rot = _appState.cameraService.controller
        ?.description.sensorOrientation ?? 90;

    // Shutter flash
    _triggerFlash();

    // ── ZSL: frame already in RAM → instant ────────────────────────────────
    if (_hasFrame && _yBuf != null && _uBuf != null && _vBuf != null) {
      final y = Uint8List.fromList(_yBuf!);
      final u = Uint8List.fromList(_uBuf!);
      final v = Uint8List.fromList(_vBuf!);
      final w = _fW, h = _fH;
      final ys = _yStr, us = _uvStr, up = _uvPx;

      _burnYuvInBackground(y, u, v, w, h, ys, us, up, rot,
          captureTime, timeStr, dateStr, address, isOnline, fontWhite);
      return;
    }

    // ── Fallback: takePicture (only if stream not running) ─────────────────
    setState(() => _isCapturing = true);
    try {
      final xfile = await _appState.cameraService.takePicture();
      if (xfile == null) {
        if (mounted) setState(() => _isCapturing = false);
        return;
      }
      final jpegBytes = await xfile.readAsBytes();
      if (mounted) setState(() => _isCapturing = false);

      _burnJpegInBackground(jpegBytes, captureTime,
          timeStr, dateStr, address, isOnline, fontWhite);
    } catch (e) {
      debugPrint('Capture error: $e');
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  void _burnYuvInBackground(
    Uint8List y, Uint8List u, Uint8List v,
    int w, int h, int ys, int us, int up, int rot,
    DateTime t, String ts, String ds, String addr,
    bool online, bool fw,
  ) async {
    try {
      final result = await NativeImageChannel.burnFromYuv(
        yBytes: y, uBytes: u, vBytes: v,
        width: w, height: h,
        yRowStride: ys, uvRowStride: us, uvPixelStride: up,
        sensorRotation: rot, viewportAspect: _viewportAspect,
        timeStr: ts, dateStr: ds, address: addr,
        isOnline: online, fontWhite: fw, contrast: 0.8,
      );
      if (result != null) {
        await saveImageToGallery(result,
            name: 'timesnap_${t.millisecondsSinceEpoch}', extension: 'jpg');
        _refreshThumb();
      }
    } catch (e) {
      debugPrint('YUV burn error: $e');
      if (e is GalleryPermissionDeniedException && mounted) {
        _toast('Photo library permission denied — enable it in Settings to save photos');
      }
    }
  }

  void _burnJpegInBackground(Uint8List jpegBytes, DateTime t,
      String ts, String ds, String addr, bool online, bool fw) async {
    try {
      // The native burnOverlay channel doesn't correct for EXIF rotation on
      // the raw camera buffer and draws a different overlay style than the
      // live preview's OverlayPainter — go straight to the Dart renderer,
      // which reuses OverlayPainter directly and is guaranteed WYSIWYG.
      final result = await _dartUiBurn(jpegBytes, t, ts, ds, addr, online);
      if (result != null) {
        await saveImageToGallery(result,
            name: 'timesnap_${t.millisecondsSinceEpoch}', extension: 'jpg');
        _refreshThumb();
      }
    } catch (e) {
      debugPrint('JPEG burn error: $e');
      if (e is GalleryPermissionDeniedException && mounted) {
        _toast('Photo library permission denied — enable it in Settings to save photos');
      }
    }
  }

  Future<Uint8List?> _dartUiBurn(Uint8List jpegBytes, DateTime captureTime,
      String timeStr, String dateStr, String address, bool isOnline) async {
    try {
      final codec = await ui.instantiateImageCodec(jpegBytes);
      final frame = await codec.getNextFrame();
      final src = frame.image;
      final imgW = src.width.toDouble();
      final imgH = src.height.toDouble();
      final needsRotate = imgW > imgH;
      final eW = needsRotate ? imgH : imgW;
      final eH = needsRotate ? imgW : imgH;

      int cW, cH, cX, cY;
      if (eW / eH > _viewportAspect) {
        cH = eH.round(); cW = (eH * _viewportAspect).round().clamp(1, eW.round());
        cX = ((eW - cW) / 2).round(); cY = 0;
      } else {
        cW = eW.round(); cH = (eW / _viewportAspect).round().clamp(1, eH.round());
        cX = 0; cY = ((eH - cH) / 2).round();
      }

      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, Rect.fromLTWH(0, 0, cW.toDouble(), cH.toDouble()));
      if (needsRotate) {
        canvas.save();
        canvas.translate(cW.toDouble(), 0);
        canvas.rotate(3.14159265 / 2);
        canvas.drawImageRect(src,
          Rect.fromLTWH(cY.toDouble(), cX.toDouble(), cH.toDouble(), cW.toDouble()),
          Rect.fromLTWH(0, 0, cH.toDouble(), cW.toDouble()),
          Paint()..filterQuality = FilterQuality.medium);
        canvas.restore();
      } else {
        canvas.drawImageRect(src,
          Rect.fromLTWH(cX.toDouble(), cY.toDouble(), cW.toDouble(), cH.toDouble()),
          Rect.fromLTWH(0, 0, cW.toDouble(), cH.toDouble()),
          Paint()..filterQuality = FilterQuality.medium);
      }
      OverlayPainter(
        nowGetter: () => captureTime, addressGetter: () => address,
        onlineGetter: () => isOnline, fontColor: _fontColor,
        stampScale: _stampScale, use24Hour: _use24Hour,
        useDdMm: _useDdMm, overrideTimeStr: timeStr, overrideDateStr: dateStr,
        deviceRotation: _deviceRotation,
      ).paint(canvas, Size(cW.toDouble(), cH.toDouble()));

      final img = await rec.endRecording().toImage(cW, cH);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) return null;
      return compute(_encodeRgbaToJpeg, _JpegEncodeParams(
        rgbaPixels: bd.buffer.asUint8List(), width: cW, height: cH,
      ));
    } catch (e) {
      debugPrint('dart:ui burn error: $e');
      return null;
    }
  }

  // ── VIDEO ─────────────────────────────────────────────────────────────────
  DateTime? _recStartTime;

  Future<void> _startRecording() async {
    if (_isCapturing || _isRecording) return;
    HapticFeedback.heavyImpact();
    _stopStream();
    final ok = await _appState.cameraService.startVideoRecording();
    if (!ok) { _startStream(); _toast('Could not start recording'); return; }
    _recStartTime = _appState.nowUtc.toLocal();
    _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _recDur += const Duration(seconds: 1));
    });
    if (mounted) setState(() { _isRecording = true; _recDur = Duration.zero; });
  }

  Future<void> _stopRecording() async {
    if (!_isRecording) return;
    HapticFeedback.mediumImpact();
    _recTimer?.cancel();
    if (mounted) setState(() { _isRecording = false; _recDur = Duration.zero; });

    try {
      final xfile = await _appState.cameraService.stopVideoRecording();
      if (xfile == null) { _toast('Recording failed'); _startStream(); return; }

      if (mounted) _toast('Processing video...');

      final startMs = _recStartTime?.millisecondsSinceEpoch ??
          DateTime.now().millisecondsSinceEpoch;
      final address  = _appState.currentLocation?.address ?? '';
      final isOnline = _appState.connectivity == ConnectivityStatus.online;

      // Build output path next to input
      final outPath = '${xfile.path}_stamped.mp4';

      final ok = await NativeImageChannel.processVideo(
        inputPath:   xfile.path,
        outputPath:  outPath,
        startTimeMs: startMs,
        use24h:      _use24Hour,
        ddMm:        _useDdMm,
        address:     address,
        isOnline:    isOnline,
        fontWhite:   _fontColor == Colors.white,
        contrast:    0.8,
      );

      if (ok) {
        final saved = await saveVideoFileToGallery(outPath,
            name: 'timesnap_${startMs}');
        await _refreshThumb();
        if (mounted) _toast(saved != null ? 'Video saved' : 'Could not save video');
      } else {
        // Fallback: save raw video without timestamp
        final saved = await saveVideoFileToGallery(xfile.path,
            name: 'timesnap_${startMs}');
        await _refreshThumb();
        if (mounted) _toast(saved != null ? 'Video saved (no stamp)' : 'Could not save');
      }

      // Clean up temp files
      try { File(xfile.path).deleteSync(); } catch (_) {}
      try { File(outPath).deleteSync(); } catch (_) {}
    } catch (e) {
      debugPrint('Stop recording error: $e');
      if (mounted) {
        _toast(e is GalleryPermissionDeniedException
            ? 'Photo library permission denied — enable it in Settings to save videos'
            : 'Recording error');
      }
    }
    _startStream();
  }

  // navigation
  Future<void> _openGallery() async {
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => const GalleryPage()));
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      useSafeArea: true,
      builder: (_) => SettingsPanel(
        initial24Hour:       _use24Hour,
        initialDdMm:         _useDdMm,
        initialFontColor:    _fontColor,
        initialStampScale:   _stampScale,
        onSyncTime:          () => _appState.syncTime(),
        on24HourChanged:     (v) { setState(() => _use24Hour = v); },
        onDdMmChanged:       (v) { setState(() => _useDdMm = v); },
        onFontColorChanged:  (c) { setState(() => _fontColor = c); },
        onStampScaleChanged: (v) { setState(() => _stampScale = v); },
      ),
    );
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(color: Colors.white, fontSize: 13)),
      backgroundColor: Colors.black87,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.only(bottom: 220, left: 48, right: 48),
    ));
  }

  String _fmtDur(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _fmtTime(DateTime dt) {
    if (_use24Hour) {
      return '${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}:${dt.second.toString().padLeft(2,'0')}';
    }
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final p = dt.hour >= 12 ? 'PM' : 'AM';
    return '${h.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}:${dt.second.toString().padLeft(2,'0')} $p';
  }

  String _fmtDate(DateTime dt) {
    if (_useDdMm) {
      return '${dt.day.toString().padLeft(2,'0')}/${dt.month.toString().padLeft(2,'0')}/${dt.year}';
    }
    return '${dt.month.toString().padLeft(2,'0')}/${dt.day.toString().padLeft(2,'0')}/${dt.year}';
  }

  // ─── BUILD ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // Use MediaQuery padding to account for status bar / notch / home indicator
    final mq       = MediaQuery.of(context);
    final topPad    = mq.padding.top;
    final botPad    = mq.padding.bottom;
    final screenH   = mq.size.height;
    final screenW   = mq.size.width;
    final barH      = screenH * 0.065;
    final topBarH   = topPad + barH;
    // Adaptive bottom bar: scales with screen + accounts for iOS home indicator
    final botBarH   = (screenH * 0.22).clamp(160.0, 240.0) + botPad;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Consumer<AppState>(builder: (ctx, appState, _) {

          if (!appState.isInitialized) {
            return const Center(child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Colors.white, strokeWidth: 1.5),
                SizedBox(height: 16),
                Text('Syncing time & location…',
                    style: TextStyle(color: Colors.white54, fontSize: 13)),
              ],
            ));
          }

          final ctrl = appState.cameraService.controller;
          if (ctrl == null || !ctrl.value.isInitialized) {
            return const Center(child: Text('Camera unavailable',
                style: TextStyle(color: Colors.white54)));
          }

          final vpH     = screenH - topBarH - botBarH;

          if (vpH > 0 && screenW > 0) _viewportAspect = screenW / vpH;

          final latestMax = appState.cameraService.maxZoom;
          if (latestMax != _maxZoom) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && latestMax != _maxZoom) setState(() => _maxZoom = latestMax);
            });
          }

          return Stack(fit: StackFit.expand, children: [

            const ColoredBox(color: Colors.black),

            // ── CAMERA VIEWPORT ─────────────────────────────────────────────
            Positioned(
              top: topBarH, left: 0, right: 0,
              height: vpH.clamp(200.0, screenH),
              child: GestureDetector(
                onScaleStart:  _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                onTapDown: (d) => _onTapFocus(d, Size(screenW, vpH)),
                child: Stack(fit: StackFit.expand, children: [

                  // Preview — cover-fit, no stretch
                  ClipRect(
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width:  ctrl.value.previewSize?.height ?? screenW,
                        height: ctrl.value.previewSize?.width  ?? vpH,
                        child: CameraPreview(ctrl),
                      ),
                    ),
                  ),

                  // Focus ring
                  if (_showFocus && _focusPt != null)
                    Positioned(
                      left: _focusPt!.dx - 30, top: _focusPt!.dy - 30,
                      child: const _FocusRing(),
                    ),

                  // Overlay — SAME OverlayPainter used for burn-in = WYSIWYG
                  Positioned.fill(
                    child: CustomPaint(
                      painter: OverlayPainter(
                        nowGetter:       () => _now,
                        addressGetter:   () => appState.currentLocation?.address ?? '',
                        onlineGetter:    () => appState.connectivity == ConnectivityStatus.online,
                        fontColor:       _fontColor,
                        stampScale:      _stampScale,
                        use24Hour:       _use24Hour,
                        useDdMm:         _useDdMm,
                        deviceRotation:  _deviceRotation,
                      ),
                    ),
                  ),

                  // Recording badge — top-centre
                  if (_isRecording)
                    Positioned(top: 12, left: 0, right: 0,
                      child: Center(child: _RecBadge(label: _fmtDur(_recDur))),
                    ),

                  // Zoom pills — bottom of viewport
                  Positioned(bottom: 14, left: 0, right: 0,
                    child: Center(child: _ZoomPills(
                      options:  const ['0.5x', '1.0x', '2.0x', '4.0x'],
                      selected: _selZoom,
                      onSelect: _setZoomLabel,
                    )),
                  ),

                  // Shutter flash blink
                  if (_showFlash)
                    Positioned.fill(
                      child: ColoredBox(color: Colors.white.withOpacity(0.18)),
                    ),

                ]),
              ),
            ),

            // ── TOP BAR — respects exact status bar height ───────────────────
            Positioned(
              top: 0, left: 0, right: 0, height: topBarH,
              child: _GlassBar(bottomBorder: true,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(screenW * 0.05, topPad, screenW * 0.05, 0),
                  child: SizedBox(height: barH,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _BarBtn(icon: _flashIcon, onTap: _cycleFlash),
                        Text('TimeSnap', style: TextStyle(
                          color: Colors.white,
                          fontSize: (screenW * 0.044).clamp(14.0, 20.0),
                          fontWeight: FontWeight.w600, letterSpacing: 0.6)),
                        _BarBtn(icon: Icons.cameraswitch_rounded,
                          onTap: () async {
                            _stopStream();
                            await appState.flipCamera();
                            _maxZoom = appState.cameraService.maxZoom;
                            _startStream();
                            if (mounted) setState(() {
                              _flashMode = FlashMode.auto;
                              _currentZoom = 1.0;
                              _selZoom = '1.0x';
                              _hasFrame = false;
                            });
                          }),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // ── BOTTOM BAR ───────────────────────────────────────────────────
            Positioned(
              bottom: 0, left: 0, right: 0, height: botBarH,
              child: _GlassBar(topBorder: true,
                child: Padding(
                  padding: EdgeInsets.only(bottom: botPad),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      SizedBox(height: screenH * 0.012),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: screenW * 0.08),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            GestureDetector(onTap: _openGallery,
                                child: _GalleryThumb(path: _thumb)),
                            GestureDetector(
                              onTap:      _isRecording ? _stopRecording : _capturePhoto,
                              onLongPress: _startRecording,
                              child: ScaleTransition(
                                scale: _shutterAnim,
                                child: _ShutterBtn(
                                    isRecording: _isRecording,
                                    isBusy:      _isCapturing),
                              ),
                            ),
                            GestureDetector(onTap: _openSettings,
                                child: const _RoundBtn(icon: Icons.tune_rounded)),
                          ],
                        ),
                      ),
                      SizedBox(height: screenH * 0.005),
                      Text(
                        _isRecording
                            ? '● Tap to stop  ${_fmtDur(_recDur)}'
                            : 'Tap · photo          Hold · video',
                        style: TextStyle(
                          color: _isRecording ? Colors.redAccent : Colors.white30,
                          fontSize: (screenW * 0.028).clamp(9.0, 13.0)),
                      ),
                      SizedBox(height: screenH * 0.006),
                      const Expanded(child: _AdBanner()),
                    ],
                  ),
                ),
              ),
            ),

          ]);
        }),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// AdMob real banner
// ─────────────────────────────────────────────────────────────────────────────
class _AdBanner extends StatefulWidget {
  const _AdBanner();

  @override
  State<_AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<_AdBanner> {
  static const _iosUnitId = 'ca-app-pub-3803067380235372/9019608456';
  static const _androidTestUnitId = 'ca-app-pub-3940256099942544/6300978111'; // TODO: replace with real Android ad unit ID before Play Store release
  static String get _unitId => Platform.isIOS ? _iosUnitId : _androidTestUnitId;
  BannerAd? _ad;
  bool      _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadAd();
  }

  void _loadAd() {
    final ad = BannerAd(
      adUnitId: _unitId,
      size:     AdSize.banner,
      request:  const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) { if (mounted) setState(() => _loaded = true); },
        onAdFailedToLoad: (ad, err) {
          debugPrint('Ad failed: ${err.message}');
          ad.dispose();
        },
      ),
    )..load();
    _ad = ad;
  }

  @override
  void dispose() { _ad?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (_loaded && _ad != null) {
      return SizedBox(
        height: _ad!.size.height.toDouble(),
        width:  _ad!.size.width.toDouble(),
        child: AdWidget(ad: _ad!),
      );
    }
    return Container(
      height: 50,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF111111),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white10, width: 0.5),
      ),
      child: const Center(
        child: Text('Ad loading…',
            style: TextStyle(color: Colors.white24, fontSize: 10)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

class _GlassBar extends StatelessWidget {
  final Widget child;
  final bool topBorder;
  final bool bottomBorder;
  const _GlassBar({required this.child,
      this.topBorder = false, this.bottomBorder = false});

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.60),
            border: Border(
              top:    topBorder    ? const BorderSide(color: Colors.white12, width: 0.5) : BorderSide.none,
              bottom: bottomBorder ? const BorderSide(color: Colors.white12, width: 0.5) : BorderSide.none,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _BarBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _BarBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final sh = MediaQuery.of(context).size.height;
    final btnSize = (sh * 0.048).clamp(32.0, 44.0);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: btnSize, height: btnSize,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.09),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white24, width: 0.5),
        ),
        child: Icon(icon, color: Colors.white, size: btnSize * 0.45),
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  const _RoundBtn({required this.icon});
  @override
  Widget build(BuildContext context) => Container(
    width: 56, height: 56,
    decoration: BoxDecoration(
      color: Colors.white.withOpacity(0.09),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white24, width: 0.5),
    ),
    child: Icon(icon, color: Colors.white, size: 24),
  );
}

class _ShutterBtn extends StatelessWidget {
  final bool isRecording, isBusy;
  const _ShutterBtn({required this.isRecording, required this.isBusy});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 76, height: 76,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
            color: isRecording ? Colors.redAccent : Colors.white, width: 2.5),
      ),
      child: Center(
        child: isBusy
            ? const SizedBox(width: 28, height: 28,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
            : AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOut,
                width:  isRecording ? 28 : 60,
                height: isRecording ? 28 : 60,
                decoration: BoxDecoration(
                  color: isRecording ? Colors.red : Colors.white,
                  borderRadius: BorderRadius.circular(isRecording ? 7 : 30),
                ),
              ),
      ),
    );
  }
}

class _GalleryThumb extends StatelessWidget {
  final String? path;
  const _GalleryThumb({this.path});
  @override
  Widget build(BuildContext context) {
    final isVideo = path != null && isVideoFile(path!);
    return Container(
      width: 56, height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white38, width: 1.5),
        color: Colors.white.withOpacity(0.06),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8.5),
        child: path != null
            ? Stack(fit: StackFit.expand, children: [
                if (!isVideo)
                  Image.file(File(path!), fit: BoxFit.cover)
                else
                  const ColoredBox(color: Color(0xFF1A1A1A)),
                if (isVideo)
                  const Center(child: Icon(Icons.play_circle_outline_rounded,
                      color: Colors.white70, size: 28)),
              ])
            : const Icon(Icons.photo_library_outlined, color: Colors.white38, size: 24),
      ),
    );
  }
}

class _ZoomPills extends StatelessWidget {
  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelect;
  const _ZoomPills({required this.options, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.40),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white12, width: 0.5),
          ),
          child: Row(mainAxisSize: MainAxisSize.min,
            children: options.map((o) {
              final sel = o == selected;
              return GestureDetector(
                onTap: () => onSelect(o),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: sel ? Colors.white.withOpacity(0.22) : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(o, style: TextStyle(
                    color:      sel ? Colors.white : Colors.white54,
                    fontSize:   12,
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                  )),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _RecBadge extends StatelessWidget {
  final String label;
  const _RecBadge({required this.label});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.red.withOpacity(0.88),
      borderRadius: BorderRadius.circular(14),
      boxShadow: [BoxShadow(color: Colors.red.withOpacity(0.35), blurRadius: 8)],
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.fiber_manual_record, color: Colors.white, size: 9),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(
          color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
    ]),
  );
}

class _FocusRing extends StatefulWidget {
  const _FocusRing();
  @override
  State<_FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<_FocusRing> with SingleTickerProviderStateMixin {
  late AnimationController _c;
  late Animation<double> _scale, _opacity;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
    _scale   = Tween<double>(begin: 1.6, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));
    _opacity = Tween<double>(begin: 0.2, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeIn));
    _c.forward();
  }
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _opacity,
    child: ScaleTransition(
      scale: _scale,
      child: Container(width: 60, height: 60,
        decoration: BoxDecoration(shape: BoxShape.circle,
            border: Border.all(color: Colors.yellowAccent, width: 1.5))),
    ),
  );
}