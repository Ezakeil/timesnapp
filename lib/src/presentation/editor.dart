import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_cropper/image_cropper.dart';
import '../utils/gallery_saver.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Gallery viewer — swipeable full-screen images with Edit button
// ─────────────────────────────────────────────────────────────────────────────

class EditorPage extends StatefulWidget {
  final List<String> imagePaths;
  final int initialIndex;
  const EditorPage({super.key, required this.imagePaths, this.initialIndex = 0});
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  late PageController _pageCtrl;
  late List<String> _paths;
  late int _current;

  @override
  void initState() {
    super.initState();
    _paths = List.from(widget.imagePaths);
    _current = widget.initialIndex.clamp(0, _paths.length - 1);
    _pageCtrl = PageController(initialPage: _current);
  }

  @override
  void dispose() { _pageCtrl.dispose(); super.dispose(); }

  void _openEditor() async {
    final result = await Navigator.push<String>(context,
        MaterialPageRoute(builder: (_) => _ImageEditor(imagePath: _paths[_current])));
    if (result != null && mounted) setState(() => _paths[_current] = result);
  }

  @override
  Widget build(BuildContext context) {
    final botPad = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black, foregroundColor: Colors.white, elevation: 0,
        title: Text('${_current + 1} / ${_paths.length}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Colors.white54)),
        centerTitle: true,
      ),
      body: Stack(children: [
        PageView.builder(
          controller: _pageCtrl,
          itemCount: _paths.length,
          onPageChanged: (i) => setState(() => _current = i),
          itemBuilder: (_, i) => InteractiveViewer(
            minScale: 0.5, maxScale: 5.0,
            child: Center(child: Image.file(File(_paths[i]), fit: BoxFit.contain)),
          ),
        ),
        Positioned(
          left: 0, right: 0, bottom: botPad + 28,
          child: Center(
            child: GestureDetector(
              onTap: _openEditor,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 13),
                decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(30),
                  boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 12, offset: const Offset(0, 4))]),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.edit_rounded, color: Colors.black, size: 20),
                  SizedBox(width: 8),
                  Text('Edit', style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Image editor — crop, draw, stickers (with zoom + rotate)
// ─────────────────────────────────────────────────────────────────────────────

enum _EditorMode { none, draw, sticker }

class _ImageEditor extends StatefulWidget {
  final String imagePath;
  const _ImageEditor({required this.imagePath});
  @override
  State<_ImageEditor> createState() => _ImageEditorState();
}

class _ImageEditorState extends State<_ImageEditor> {
  late String _path;
  _EditorMode _mode = _EditorMode.none;

  final List<_DrawStroke> _strokes = [];
  _DrawStroke? _currentStroke;
  Color _brushColor = Colors.red;
  double _brushWidth = 4.0;

  final List<_PlacedSticker> _stickers = [];
  final GlobalKey _captureKey = GlobalKey();

  static const _brushColors = [
    Colors.red, Colors.white, Colors.yellow, Colors.green,
    Colors.blue, Colors.purple, Colors.orange, Colors.black,
  ];
  static const _stickerEmojis = [
    '📍', '✅', '❌', '⚠️', '🔥', '⭐', '❤️', '👍',
    '📸', '🕐', '📅', '🏠', '🚗', '✈️', '🌍', '💯',
  ];

  @override
  void initState() { super.initState(); _path = widget.imagePath; }

  Future<void> _crop() async {
    final cropped = await ImageCropper().cropImage(
      sourcePath: _path,
      uiSettings: [
        AndroidUiSettings(toolbarTitle: 'Crop', toolbarColor: Colors.black,
            toolbarWidgetColor: Colors.white, lockAspectRatio: false),
        IOSUiSettings(title: 'Crop'),
      ],
    );
    if (cropped != null) setState(() { _path = cropped.path; _strokes.clear(); _stickers.clear(); });
  }

  Future<void> _save() async {
    try {
      final boundary = _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final saved = await saveImageToGallery(byteData.buffer.asUint8List(),
          name: 'edited_${DateTime.now().millisecondsSinceEpoch}');
      if (saved != null && mounted) Navigator.pop(context, saved);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Save failed')));
    }
  }

  void _onDrawStart(DragStartDetails d) {
    if (_mode != _EditorMode.draw) return;
    _currentStroke = _DrawStroke(color: _brushColor, width: _brushWidth, points: [d.localPosition]);
    _strokes.add(_currentStroke!);
    setState(() {});
  }
  void _onDrawUpdate(DragUpdateDetails d) {
    if (_mode != _EditorMode.draw || _currentStroke == null) return;
    _currentStroke!.points.add(d.localPosition);
    setState(() {});
  }
  void _onDrawEnd(DragEndDetails _) => _currentStroke = null;

  void _addSticker(String emoji) {
    _stickers.add(_PlacedSticker(emoji: emoji, offset: const Offset(120, 250)));
    setState(() => _mode = _EditorMode.none);
  }

  @override
  Widget build(BuildContext context) {
    final botPad = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black, foregroundColor: Colors.white,
        title: const Text('Edit', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: [
          if (_strokes.isNotEmpty || _stickers.isNotEmpty)
            TextButton(onPressed: () => setState(() { _strokes.clear(); _stickers.clear(); }),
                child: const Text('Undo All', style: TextStyle(color: Colors.redAccent, fontSize: 13))),
          TextButton(onPressed: _save,
              child: const Text('Save', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700))),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: RepaintBoundary(
            key: _captureKey,
            child: GestureDetector(
              onPanStart: _onDrawStart, onPanUpdate: _onDrawUpdate, onPanEnd: _onDrawEnd,
              child: Stack(fit: StackFit.expand, children: [
                Image.file(File(_path), fit: BoxFit.contain),
                CustomPaint(painter: _StrokePainter(strokes: _strokes), size: Size.infinite),
                ..._stickers.asMap().entries.map((e) => _StickerWidget(
                  sticker: e.value,
                  onUpdate: () => setState(() {}),
                  onDelete: () => setState(() => _stickers.removeAt(e.key)),
                )),
              ]),
            ),
          ),
        ),
        Container(
          color: const Color(0xFF111111),
          padding: EdgeInsets.only(bottom: botPad + 8, top: 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _toolBtn(Icons.crop_rounded, 'Crop', false, _crop),
              _toolBtn(Icons.brush_rounded, 'Draw', _mode == _EditorMode.draw,
                  () => setState(() => _mode = _mode == _EditorMode.draw ? _EditorMode.none : _EditorMode.draw)),
              _toolBtn(Icons.emoji_emotions_rounded, 'Sticker', _mode == _EditorMode.sticker,
                  () => setState(() => _mode = _mode == _EditorMode.sticker ? _EditorMode.none : _EditorMode.sticker)),
            ]),
            if (_mode == _EditorMode.draw) ...[
              const SizedBox(height: 10),
              SizedBox(height: 36, child: ListView(
                scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
                children: _brushColors.map((c) {
                  final sel = _brushColor == c;
                  return GestureDetector(
                    onTap: () => setState(() => _brushColor = c),
                    child: Container(width: 32, height: 32, margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: c,
                        border: Border.all(color: sel ? Colors.blueAccent : Colors.white24, width: sel ? 2.5 : 1))),
                  );
                }).toList(),
              )),
              const SizedBox(height: 6),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(children: [
                  const Text('Size', style: TextStyle(color: Colors.white54, fontSize: 11)),
                  Expanded(child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: Colors.white, inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white, trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
                    child: Slider(value: _brushWidth, min: 1, max: 20,
                        onChanged: (v) => setState(() => _brushWidth = v)),
                  )),
                ]),
              ),
            ],
            if (_mode == _EditorMode.sticker)
              Padding(padding: const EdgeInsets.only(top: 10),
                child: SizedBox(height: 48, child: ListView(
                  scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: _stickerEmojis.map((e) => GestureDetector(
                    onTap: () => _addSticker(e),
                    child: Container(width: 44, height: 44, margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(10)),
                      child: Center(child: Text(e, style: const TextStyle(fontSize: 24)))),
                  )).toList(),
                )),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _toolBtn(IconData icon, String label, bool active, VoidCallback onTap) {
    return GestureDetector(onTap: onTap, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 48, height: 48,
        decoration: BoxDecoration(color: active ? Colors.white : Colors.white10, borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, color: active ? Colors.black : Colors.white, size: 22)),
      const SizedBox(height: 4),
      Text(label, style: TextStyle(color: active ? Colors.white : Colors.white54, fontSize: 10, fontWeight: FontWeight.w600)),
    ]));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Sticker widget — drag to move, pinch to scale, two-finger rotate
// ─────────────────────────────────────────────────────────────────────────────

class _StickerWidget extends StatelessWidget {
  final _PlacedSticker sticker;
  final VoidCallback onUpdate;
  final VoidCallback onDelete;
  const _StickerWidget({required this.sticker, required this.onUpdate, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: sticker.offset.dx, top: sticker.offset.dy,
      child: GestureDetector(
        onScaleStart: (_) {},
        onScaleUpdate: (d) {
          sticker.offset += d.focalPointDelta;
          if (d.pointerCount >= 2) {
            sticker.scale = (sticker.scale * d.scale).clamp(0.3, 4.0);
            sticker.rotation += d.rotation;
          }
          onUpdate();
        },
        onDoubleTap: onDelete,
        child: Transform.rotate(
          angle: sticker.rotation,
          child: Text(sticker.emoji, style: TextStyle(fontSize: 42 * sticker.scale)),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Data classes
// ─────────────────────────────────────────────────────────────────────────────

class _DrawStroke {
  final Color color;
  final double width;
  final List<Offset> points;
  _DrawStroke({required this.color, required this.width, required this.points});
}

class _PlacedSticker {
  final String emoji;
  Offset offset;
  double scale;
  double rotation;
  _PlacedSticker({required this.emoji, required this.offset, this.scale = 1.0, this.rotation = 0.0});
}

class _StrokePainter extends CustomPainter {
  final List<_DrawStroke> strokes;
  _StrokePainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.length < 2) continue;
      final paint = Paint()
        ..color = stroke.color..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (int i = 1; i < stroke.points.length; i++) path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePainter old) => true;
}
