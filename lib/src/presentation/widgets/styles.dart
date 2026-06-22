import 'dart:ui';
import 'package:flutter/material.dart';

class GlassStyles {
  static Widget glassContainer({required Widget child, double blur = 12, EdgeInsets padding = const EdgeInsets.all(12)}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10), width: 1),
            gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0.02), Colors.white.withValues(alpha: 0.04)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: child,
        ),
      ),
    );
  }
}
