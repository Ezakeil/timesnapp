import 'dart:ui';
import 'package:flutter/material.dart';
import 'styles.dart';

class TopBar extends StatelessWidget {
  final VoidCallback onFlashToggle;
  final VoidCallback onFlip;
  final VoidCallback onMenu;

  const TopBar({super.key, required this.onFlashToggle, required this.onFlip, required this.onMenu});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            GlassStyles.glassContainer(
              child: Row(children: [
                IconButton(onPressed: onFlashToggle, icon: Icon(Icons.flash_auto, color: Colors.white)),
                SizedBox(width: 8),
                IconButton(onPressed: onFlip, icon: Icon(Icons.cameraswitch, color: Colors.white)),
              ],),
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            ),

            GestureDetector(onTap: onMenu, child: GlassStyles.glassContainer(child: Icon(Icons.expand_more, color: Colors.white), padding: EdgeInsets.all(8))),
          ],
        ),
      ),
    );
  }
}
