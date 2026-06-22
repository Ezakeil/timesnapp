import 'package:flutter/material.dart';
import 'styles.dart';

class ZoomPills extends StatelessWidget {
  final List<String> options;
  final ValueChanged<String> onSelect;

  const ZoomPills({super.key, required this.options, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: options.map((o) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6.0),
        child: GestureDetector(
          onTap: () => onSelect(o),
          child: GlassStyles.glassContainer(
            child: Padding(padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6), child: Text(o, style: TextStyle(color: Colors.white))),
            padding: EdgeInsets.zero,
          ),
        ),
      )).toList(),
    );
  }
}
