import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:anti_fraud_timestamp_camera/src/core/app_state.dart';
import 'package:anti_fraud_timestamp_camera/src/core/settings_service.dart';
import 'package:anti_fraud_timestamp_camera/src/presentation/overlay_painter.dart';
import 'package:anti_fraud_timestamp_camera/src/presentation/settings_panel.dart';
import 'package:anti_fraud_timestamp_camera/src/utils/gallery_browser.dart';
import 'package:anti_fraud_timestamp_camera/src/utils/gallery_saver.dart';
import 'package:anti_fraud_timestamp_camera/src/presentation/editor.dart';

// ─────────────────────────────────────────────────────────────────────────────
// CameraView — main screen
// ─────────────────────────────────────────────────────────────────────────────

class CameraView extends StatefulWidget {
  const CameraView({super.key});

  @override
  State<CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<CameraView>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {

  // ── services ───────────────────────────────────────────────────────────────
  late AppState _appState;
  final SettingsService _settingsService = SettingsService();

  // ── overlay / display settings ─────────────────────────────────────────────
  bool _use24Hour       = true;
  bool _useDdMm         = true;
  Color _fontColor      = Colors.white;
  double _overlayContrast = 0.45;

  // ── camera UI state ────────────────────────────────────────────────────────
  FlashMode _flashMode    = FlashMode.auto;
  double _currentZoom     = 1.0;
  double _maxZoom         = 8.0;
  double _baseZoom        = 1.0;           // zoom at start of pinch gesture
  String _selectedZoom    = '1.0x';

  // ── capture state ──────────────────────────────────────────────────────────
  bool _isCapturing  = false;
  bool _isRecording  = false;
  Duration _recDur   = Duration.zero;
  Timer? _recTimer;

  // ── gallery thumbnail ──────────────────────────────────────────────────────
  String? _latestThumb;

  // ── live clock ─────────────────────────────────────────────────────────────
  late Timer _clockTimer;
  DateTime _now = DateTime.now();

  // ── tap-to-focus ───────────────────────────────────────────────────────────
  Offset? _focusPoint;
  bool _showFocus = false;

  // ── shutter press animation ────────────────────────────────────────────────
  late AnimationController _shutterAnim;

  // ─── lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _shutterAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
      lowerBound: 0.88,
      upperBound: 1.0,
      value: 1.0,
    );

    _appState = context.read<AppState>();

    Future.microtask(() async {
      await _appState.initialize();
      await _appState.startCamera(CameraLensDirection.back);
      // Read max zoom from camera after it initialises
      _maxZoom = _appState.cameraService.maxZoom;
      await _loadSettings();
      await _refreshThumb();
      if (mounted) setState(() {});
    });

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = _appState.nowUtc.toLocal());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _clockTimer.cancel();
    _recTimer?.cancel();
    _shutterAnim.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      _appState.cameraService.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _appState.startCamera(_appState.cameraService.currentLens).then((_) {
        _maxZoom = _appState.cameraService.maxZoom;
        if (mounted) setState(() {});
      });
    }
  }

  // ─── settings ───────────────────────────────────────────────────────────────

  Future<void> _loadSettings() async {
    final h24  = await _settingsService.get24Hour();
    final ddmm = await _settingsService.getDdMm();
    final fw   = await _settingsService.getFontWhite();
    final c    = await _settingsService.getContrast();
    if (!mounted) return;
    setState(() {
      _use24Hour       = h24;
      _useDdMm         = ddmm;
      _fontColor       = fw ? Colors.white : Colors.black;
      _overlayContrast = c;
    });
  }

  // ─── gallery thumbnail ───────────────────────────────────────────────────────

  Future<void> _refreshThumb() async {
    final path = await getLatestGalleryImagePath();
    if (mounted) setState(() => _latestThumb = path);
  }

  // ─── flash ───────────────────────────────────────────────────────────────────

  Future<void> _cycleFlash() async {
    FlashMode next;
    if (_flashMode == FlashMode.auto)        next = FlashMode.always;
    else if (_flashMode == FlashMode.always) next = FlashMode.off;
    else if (_flashMode == FlashMode.off)    next = FlashMode.torch;
    else                                     next = FlashMode.auto;
    await _appState.cameraService.setFlashMode(next);
    if (mounted) setState(() => _flashMode = next);
  }

  IconData get _flashIcon {
    if (_flashMode == FlashMode.always) return Icons.flash_on_rounded;
    if (_flashMode == FlashMode.off)    return Icons.flash_off_rounded;
    if (_flashMode == FlashMode.torch)  return Icons.flashlight_on_rounded;
    return Icons.flash_auto_rounded;
  }

  // ─── zoom ────────────────────────────────────────────────────────────────────

  Future<void> _applyZoom(double level) async {
    final clamped = level.clamp(1.0, _maxZoom);
    await _appState.cameraService.setZoomLevel(clamped);
    if (mounted) setState(() => _currentZoom = clamped);
  }

  Future<void> _setZoomByLabel(String label) async {
    final raw = double.tryParse(label.replaceAll('x', '')) ?? 1.0;
    await _applyZoom(raw);
    if (mounted) setState(() => _selectedZoom = label);
  }

  void _onScaleStart(ScaleStartDetails _) {
    _baseZoom = _currentZoom;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount < 2) return;   // pinch only
    _applyZoom(_baseZoom * d.scale);
  }

  // ─── tap-to-focus ────────────────────────────────────────────────────────────

  void _onTapFocus(TapDownDetails details, Size previewSize) {
    final pos  = details.localPosition;
    final norm = Offset(
      (pos.dx / previewSize.width).clamp(0.0, 1.0),
      (pos.dy / previewSize.height).clamp(0.0, 1.0),
    );
    _appState.cameraService.setFocusAndExposurePoint(norm);
    HapticFeedback.selectionClick();
    setState(() { _focusPoint = pos; _showFocus = true; });
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _showFocus = false);
    });
  }

  // ─── photo capture ────────────────────────────────────────────────────────────

  Future<void> _capturePhoto() async {
    if (_isCapturing || _isRecording) return;
    setState(() => _isCapturing = true);
    HapticFeedback.mediumImpact();

    await _shutterAnim.animateTo(0.88);
    await _shutterAnim.animateTo(1.0);

    try {
      final now     = _appState.nowUtc.toLocal();
      // FIX: use appState.currentLocation?.address instead of locationService.formattedAddress()
      final address = _appState.currentLocation?.address ?? '';
      final online  = _appState.connectivity == ConnectivityStatus.online;

      final path = await _appState.cameraService.takePictureWithOverlay(
        overlayPainterCallback: (canvas, size) {
          OverlayPainter(
            nowGetter:     () => now,
            addressGetter: () => address,
            onlineGetter:  () => online,
            fontColor:        _fontColor,
            contrastOpacity:  _overlayContrast,
            use24Hour:        _use24Hour,
            useDdMm:          _useDdMm,
          ).paint(canvas, size);
        },
        filenamePrefix: 'timesnap',
      );

      if (path != null) {
        final bytes = await File(path).readAsBytes();
        await saveImageToGallery(bytes, name: 'timesnap_photo', extension: 'png');
        await _refreshThumb();
        if (mounted) _toast('📸 Photo saved');
      }
    } catch (e) {
      debugPrint('Capture error: $e');
      if (mounted) _toast('Capture failed');
    }

    if (mounted) setState(() => _isCapturing = false);
  }

  // ─── video recording ──────────────────────────────────────────────────────────

  Future<void> _startRecording() async {
    if (_isCapturing || _isRecording) return;
    HapticFeedback.heavyImpact();
    final ok = await _appState.cameraService.startVideoRecording();
    if (!ok) { _toast('Could not start recording'); return; }
    _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _recDur += const Duration(seconds: 1));
    });
    if (mounted) setState(() { _isRecording = true; _recDur = Duration.zero; });
  }

  Future<void> _stopRecording() async {
    if (!_isRecording) return;
    HapticFeedback.mediumImpact();
    _recTimer?.cancel();
    final xfile = await _appState.cameraService.stopVideoRecording();
    if (mounted) setState(() { _isRecording = false; _recDur = Duration.zero; });
    if (xfile != null) {
      await saveVideoFileToGallery(xfile.path, name: 'timesnap_video');
      await _refreshThumb();
      if (mounted) _toast('🎬 Video saved');
    }
  }

  // ─── navigation ───────────────────────────────────────────────────────────────

  Future<void> _openGallery() async {
    final path = await getLatestGalleryImagePath();
    if (!mounted) return;
    if (path != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => EditorPage(imagePath: path)));
    } else {
      _toast('No photos yet');
    }
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SettingsPanel(
        initial24Hour:      _use24Hour,
        initialDdMm:        _useDdMm,
        initialFontWhite:   _fontColor == Colors.white,
        initialContrast:    _overlayContrast,
        on24HourChanged:    (v) => setState(() => _use24Hour = v),
        onDdMmChanged:      (v) => setState(() => _useDdMm = v),
        onFontColorChanged: (c) => setState(() => _fontColor = c),
        onContrastChanged:  (v) => setState(() => _overlayContrast = v),
      ),
    );
  }

  // ─── helpers ──────────────────────────────────────────────────────────────────

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(color: Colors.white, fontSize: 13)),
      backgroundColor: Colors.black87,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.only(bottom: 200, left: 48, right: 48),
    ));
  }

  String _fmtDuration(Duration d) {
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

  // ─── BUILD ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Consumer<AppState>(
          builder: (context, appState, _) {

            // ── loading splash ───────────────────────────────────────────────
            if (!appState.isInitialized) {
              return const Center(child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Colors.white, strokeWidth: 1.5),
                  SizedBox(height: 16),
                  Text('Starting camera…',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                ],
              ));
            }

            final ctrl = appState.cameraService.controller;
            if (ctrl == null || !ctrl.value.isInitialized) {
              return const Center(
                child: Text('Camera unavailable',
                    style: TextStyle(color: Colors.white54)),
              );
            }

            // Keep max zoom in sync without calling async from build
            final latestMax = appState.cameraService.maxZoom;
            if (latestMax != _maxZoom) {
              // schedule after frame so we don't setState during build
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && latestMax != _maxZoom) {
                  setState(() => _maxZoom = latestMax);
                }
              });
            }

            final screenH = MediaQuery.of(context).size.height;
            final screenW = MediaQuery.of(context).size.width;

            // Camera viewport sits between the two glass bars
            const topBarH    = 106.0;
            const bottomBarH = 210.0;
            final viewportH  = screenH - topBarH - bottomBarH;

            return Stack(
              fit: StackFit.expand,
              children: [

                // ── 1. SOLID BLACK BACKGROUND ──────────────────────────────
                const ColoredBox(color: Colors.black),

                // ── 2. CAMERA VIEWPORT ─────────────────────────────────────
                Positioned(
                  top: topBarH,
                  left: 0,
                  right: 0,
                  height: viewportH,
                  child: GestureDetector(
                    onScaleStart:  _onScaleStart,
                    onScaleUpdate: _onScaleUpdate,
                    onTapDown: (d) => _onTapFocus(d, Size(screenW, viewportH)),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [

                        // Camera preview — cover-fit, no stretching
                        ClipRect(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width:  ctrl.value.previewSize?.height ?? screenW,
                              height: ctrl.value.previewSize?.width  ?? viewportH,
                              child: CameraPreview(ctrl),
                            ),
                          ),
                        ),

                        // Tap-to-focus ring
                        if (_showFocus && _focusPoint != null)
                          Positioned(
                            left: _focusPoint!.dx - 30,
                            top:  _focusPoint!.dy - 30,
                            child: const _FocusRing(),
                          ),

                        // ── Overlay badges ───────────────────────────────────

                        // Top-left: live / offline status
                        Positioned(
                          top: 12,
                          left: 12,
                          child: _StatusBadge(
                            isOnline:        appState.connectivity == ConnectivityStatus.online,
                            fontColor:       _fontColor,
                            contrastOpacity: _overlayContrast,
                          ),
                        ),

                        // Top-right: compact time / date / address block
                        Positioned(
                          top: 12,
                          right: 12,
                          child: _TimestampBadge(
                            timeString:      _fmtTime(_now),
                            dateString:      _fmtDate(_now),
                            // FIX: read address from appState.currentLocation?.address
                            address:         appState.currentLocation?.address ?? '',
                            fontColor:       _fontColor,
                            contrastOpacity: _overlayContrast,
                          ),
                        ),

                        // Top-centre: recording timer
                        if (_isRecording)
                          Positioned(
                            top: 12,
                            left: 0, right: 0,
                            child: Center(
                              child: _RecBadge(label: _fmtDuration(_recDur)),
                            ),
                          ),

                        // Bottom-centre: zoom pills
                        Positioned(
                          bottom: 14,
                          left: 0, right: 0,
                          child: Center(
                            child: _ZoomPills(
                              options:  const ['0.5x', '1.0x', '2.0x', '4.0x'],
                              selected: _selectedZoom,
                              onSelect: _setZoomByLabel,
                            ),
                          ),
                        ),

                      ],
                    ),
                  ),
                ),

                // ── 3. TOP GLASS BAR ───────────────────────────────────────
                Positioned(
                  top: 0, left: 0, right: 0,
                  height: topBarH,
                  child: _GlassBar(
                    borderSide: BorderSide.none,
                    bottomBorder: true,
                    child: SafeArea(
                      bottom: false,
                      child: SizedBox(
                        height: topBarH,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Flash
                              _BarIconBtn(
                                icon:  _flashIcon,
                                onTap: _cycleFlash,
                                label: appState.cameraService.flashModeLabel,
                              ),
                              // Title
                              const Text('TimeSnap',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              // Flip camera
                              _BarIconBtn(
                                icon:  Icons.cameraswitch_rounded,
                                onTap: () async {
                                  await appState.flipCamera();
                                  setState(() => _flashMode = FlashMode.auto);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── 4. BOTTOM GLASS BAR ────────────────────────────────────
                Positioned(
                  bottom: 0, left: 0, right: 0,
                  height: bottomBarH,
                  child: _GlassBar(
                    topBorder: true,
                    child: SafeArea(
                      top: false,
                      child: SizedBox(
                        height: bottomBarH,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [

                            // Main controls row
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 32),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [

                                  // Gallery thumbnail
                                  GestureDetector(
                                    onTap: _openGallery,
                                    child: _GalleryThumb(path: _latestThumb),
                                  ),

                                  // Shutter
                                  GestureDetector(
                                    onTap: _isRecording
                                        ? _stopRecording
                                        : _capturePhoto,
                                    onLongPress: _startRecording,
                                    child: ScaleTransition(
                                      scale: _shutterAnim,
                                      child: _ShutterBtn(isRecording: _isRecording),
                                    ),
                                  ),

                                  // Settings
                                  GestureDetector(
                                    onTap: _openSettings,
                                    child: _RoundIconBtn(icon: Icons.tune_rounded),
                                  ),

                                ],
                              ),
                            ),

                            const SizedBox(height: 6),

                            // Hint text
                            Text(
                              _isRecording
                                  ? '● Tap shutter to stop  ${_fmtDuration(_recDur)}'
                                  : 'Tap  ·  photo       Hold  ·  video',
                              style: TextStyle(
                                color: _isRecording ? Colors.redAccent : Colors.white30,
                                fontSize: 11,
                                letterSpacing: 0.3,
                              ),
                            ),

                            const SizedBox(height: 10),

                            // Ad banner placeholder
                            Container(
                              height: 44,
                              margin: const EdgeInsets.symmetric(horizontal: 20),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.03),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.white10, width: 0.5),
                              ),
                              child: const Center(
                                child: Text('AdMob Banner',
                                  style: TextStyle(color: Colors.white12, fontSize: 10)),
                              ),
                            ),

                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              ],
            );
          },
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Private sub-widgets  (all stateless where possible for performance)
// ─────────────────────────────────────────────────────────────────────────────

/// Reusable blurred glass panel for top/bottom bars.
class _GlassBar extends StatelessWidget {
  final Widget child;
  final bool topBorder;
  final bool bottomBorder;
  final BorderSide borderSide;

  const _GlassBar({
    required this.child,
    this.topBorder    = false,
    this.bottomBorder = false,
    this.borderSide   = BorderSide.none,
  });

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

/// Small circular icon button used in the top bar.
class _BarIconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String? label;
  const _BarIconBtn({required this.icon, required this.onTap, this.label});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.09),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24, width: 0.5),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          if (label != null) ...[
            const SizedBox(height: 3),
            Text(label!, style: const TextStyle(color: Colors.white38, fontSize: 9)),
          ],
        ],
      ),
    );
  }
}

/// Round icon button for the bottom bar.
class _RoundIconBtn extends StatelessWidget {
  final IconData icon;
  const _RoundIconBtn({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56, height: 56,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.09),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white24, width: 0.5),
      ),
      child: Icon(icon, color: Colors.white, size: 24),
    );
  }
}

/// Shutter button — white ring → red square when recording.
class _ShutterBtn extends StatelessWidget {
  final bool isRecording;
  const _ShutterBtn({required this.isRecording});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 76, height: 76,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isRecording ? Colors.redAccent : Colors.white,
          width: 2.5,
        ),
      ),
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          width:  isRecording ? 30 : 60,
          height: isRecording ? 30 : 60,
          decoration: BoxDecoration(
            color: isRecording ? Colors.red : Colors.white,
            borderRadius: BorderRadius.circular(isRecording ? 8 : 30),
          ),
        ),
      ),
    );
  }
}

/// Gallery thumbnail — shows latest saved photo or a placeholder icon.
class _GalleryThumb extends StatelessWidget {
  final String? path;
  const _GalleryThumb({this.path});

  @override
  Widget build(BuildContext context) {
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
            ? Image.file(File(path!), fit: BoxFit.cover)
            : const Icon(Icons.photo_library_outlined,
                color: Colors.white38, size: 24),
      ),
    );
  }
}

/// Horizontal zoom pill row.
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
            color: Colors.black.withOpacity(0.38),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white12, width: 0.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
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
                  child: Text(o,
                    style: TextStyle(
                      color:      sel ? Colors.white : Colors.white54,
                      fontSize:   12,
                      fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

/// Compact glassy time / date / address badge (top-right).
class _TimestampBadge extends StatelessWidget {
  final String timeString;
  final String dateString;
  final String address;
  final Color fontColor;
  final double contrastOpacity;

  const _TimestampBadge({
    required this.timeString,
    required this.dateString,
    required this.address,
    required this.fontColor,
    required this.contrastOpacity,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          constraints: const BoxConstraints(maxWidth: 170),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(contrastOpacity),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withOpacity(0.13), width: 0.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(timeString,
                style: TextStyle(
                  color: fontColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 1),
              Text(dateString,
                style: TextStyle(
                  color: fontColor.withOpacity(0.70),
                  fontSize: 10,
                  fontFamily: 'monospace',
                ),
              ),
              if (address.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(address,
                  style: TextStyle(
                    color: fontColor.withOpacity(0.60),
                    fontSize: 9,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Pulsing live/offline status badge (top-left).
class _StatusBadge extends StatefulWidget {
  final bool isOnline;
  final Color fontColor;
  final double contrastOpacity;
  const _StatusBadge({
    required this.isOnline,
    required this.fontColor,
    required this.contrastOpacity,
  });

  @override
  State<_StatusBadge> createState() => _StatusBadgeState();
}

class _StatusBadgeState extends State<_StatusBadge>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1100))
      ..repeat(reverse: true);
  }

  @override
  void dispose() { _pulse.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(widget.contrastOpacity),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withOpacity(0.13), width: 0.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FadeTransition(
                opacity: widget.isOnline
                    ? _pulse
                    : const AlwaysStoppedAnimation(1.0),
                child: Container(
                  width: 6, height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.isOnline ? Colors.greenAccent : Colors.amber,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                widget.isOnline ? 'Live generated' : 'Offline taken',
                style: TextStyle(
                  color: widget.fontColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Red recording timer badge (top-centre).
class _RecBadge extends StatelessWidget {
  final String label;
  const _RecBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.red.withOpacity(0.88),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: Colors.red.withOpacity(0.4), blurRadius: 8)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.fiber_manual_record, color: Colors.white, size: 9),
          const SizedBox(width: 6),
          Text(label,
            style: const TextStyle(
              color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Animated yellow ring shown on tap-to-focus.
class _FocusRing extends StatefulWidget {
  const _FocusRing();

  @override
  State<_FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<_FocusRing>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scale;
  late Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _scale   = Tween<double>(begin: 1.6, end: 1.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
    _opacity = Tween<double>(begin: 0.0, end: 1.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeIn));
    _ctrl.forward();
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          width: 60, height: 60,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.yellowAccent, width: 1.5),
          ),
        ),
      ),
    );
  }
}