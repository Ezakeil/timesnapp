import 'package:flutter/material.dart';
import 'styles.dart';

class BottomHub extends StatelessWidget {
  final VoidCallback onGallery;
  final VoidCallback onShutter;
  final VoidCallback onSettings;
  final VoidCallback? onShutterLongPress;
  final VoidCallback? onShutterLongPressUp;

  const BottomHub({super.key, required this.onGallery, required this.onShutter, required this.onSettings, this.onShutterLongPress, this.onShutterLongPressUp});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Zoom pills placeholder handled elsewhere
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // Gallery thumbnail
              GestureDetector(onTap: onGallery, child: GlassStyles.glassContainer(child: const Icon(Icons.photo_library, color: Colors.white), padding: const EdgeInsets.all(10))),
              // Shutter
              GestureDetector(
                onTap: onShutter,
                onLongPress: onShutterLongPress,
                onLongPressUp: onShutterLongPressUp,
                child: Container(
                  width: 86,
                  height: 86,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), shape: BoxShape.circle, border: Border.all(color: Colors.white54, width: 1.5)),
                  child: Center(child: Container(width: 66, height: 66, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle))),
                ),
              ),
              GestureDetector(onTap: onSettings, child: GlassStyles.glassContainer(child: const Icon(Icons.settings, color: Colors.white), padding: const EdgeInsets.all(10))),
            ],
          ),
          const SizedBox(height: 8),
          // Ad placeholder
          Container(height: 48, margin: const EdgeInsets.symmetric(horizontal: 24), decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.02), borderRadius: BorderRadius.circular(10)), child: const Center(child: Text('Ad Banner Placeholder', style: TextStyle(color: Colors.white54)))),
        ],
      ),
    );
  }
}
