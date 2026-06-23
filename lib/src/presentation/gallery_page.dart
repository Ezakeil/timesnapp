import 'dart:io';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../utils/gallery_saver.dart';
import 'editor.dart';

/// Grid gallery grouped by capture sessions.
/// Photos taken within 5 minutes of each other = same session.
class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key});
  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  List<_Session> _sessions = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await listAppSavedMedia();
    final images = files.where((f) {
      final ext = f.path.toLowerCase();
      return ext.endsWith('.jpg') || ext.endsWith('.jpeg') || ext.endsWith('.png');
    }).toList();

    // Group by session: gap > 5 min = new session
    final sessions = <_Session>[];
    _Session? current;
    for (final file in images) {
      final mod = file.statSync().modified;
      if (current == null || current.start.difference(mod).abs() > const Duration(minutes: 5)) {
        current = _Session(start: mod, files: []);
        sessions.add(current);
      }
      current.files.add(file);
    }

    if (mounted) setState(() { _sessions = sessions; _loading = false; });
  }

  void _openViewer(List<File> files, int index) {
    final paths = files.map((f) => f.path).toList();
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => EditorPage(imagePaths: paths, initialIndex: index)));
  }

  Future<void> _shareSession(_Session session) async {
    final xFiles = session.files.map((f) => XFile(f.path)).toList();
    await Share.shareXFiles(xFiles, text: 'TimeSnap — ${_fmtSessionTime(session.start)}');
  }

  String _fmtSessionTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    final time = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    if (diff.inDays == 0) return 'Today  $time';
    if (diff.inDays == 1) return 'Yesterday  $time';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}  $time';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black, foregroundColor: Colors.white, elevation: 0,
        title: const Text('Gallery', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 1.5))
          : _sessions.isEmpty
              ? const Center(child: Text('No photos yet', style: TextStyle(color: Colors.white38, fontSize: 14)))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 32),
                  itemCount: _sessions.length,
                  itemBuilder: (_, i) => _buildSession(_sessions[i]),
                ),
    );
  }

  Widget _buildSession(_Session session) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Session header
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_fmtSessionTime(session.start),
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('${session.files.length} photo${session.files.length == 1 ? '' : 's'}',
                style: const TextStyle(color: Colors.white38, fontSize: 11)),
          ])),
          GestureDetector(
            onTap: () => _shareSession(session),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1C),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white12, width: 0.5)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.share_rounded, color: Colors.white, size: 15),
                SizedBox(width: 6),
                Text('Share All', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ]),
      ),
      // Grid
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3, mainAxisSpacing: 3, crossAxisSpacing: 3),
          itemCount: session.files.length,
          itemBuilder: (_, j) {
            return GestureDetector(
              onTap: () => _openViewer(session.files, j),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.file(session.files[j], fit: BoxFit.cover,
                    cacheWidth: 300),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

class _Session {
  final DateTime start;
  final List<File> files;
  _Session({required this.start, required this.files});
}
