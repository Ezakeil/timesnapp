import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import '../utils/gallery_saver.dart';

class EditorPage extends StatefulWidget {
  final String imagePath;
  const EditorPage({super.key, required this.imagePath});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  String? _currentPath;

  @override
  void initState() {
    super.initState();
    _currentPath = widget.imagePath;
  }

  Future<void> _crop() async {
    final cropped = await ImageCropper().cropImage(
      sourcePath: _currentPath!,
      uiSettings: [
        AndroidUiSettings(toolbarTitle: 'Crop', lockAspectRatio: false),
        IOSUiSettings(title: 'Crop')
      ],
    );
    if (cropped != null) setState(() => _currentPath = cropped.path);
  }

  Future<void> _rotate() async {
    // Simple rotate by re-saving rotated image using ImageCropper's aspect preserving crop with a 90-degree rotation is not exposed.
    // As a simple UX, open cropper which allows rotate action.
    await _crop();
  }

  Future<void> _saveToGallery() async {
    final bytes = await File(_currentPath!).readAsBytes();
    final res = await saveImageToGallery(bytes, name: 'edited_${DateTime.now().millisecondsSinceEpoch}');
    if (res != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved to gallery')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Verify Image')),
      body: Column(
        children: [
          if (_currentPath != null) Expanded(child: Image.file(File(_currentPath!), fit: BoxFit.contain)),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                ElevatedButton.icon(onPressed: _crop, icon: Icon(Icons.crop), label: Text('Crop')),
                ElevatedButton.icon(onPressed: _rotate, icon: Icon(Icons.rotate_right), label: Text('Rotate')),
                ElevatedButton.icon(onPressed: _saveToGallery, icon: Icon(Icons.save), label: Text('Save')),
              ],
            ),
          )
        ],
      ),
    );
  }
}
