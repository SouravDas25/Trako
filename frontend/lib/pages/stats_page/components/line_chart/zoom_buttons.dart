import 'package:flutter/material.dart';

/// Buttons to zoom out of a chart and into it.
class ZoomButtons extends StatelessWidget {
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;

  const ZoomButtons(
      {super.key, required this.onZoomOut, required this.onZoomIn});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _button(Icons.remove, onZoomOut),
        const SizedBox(width: 2),
        _button(Icons.add, onZoomIn),
      ],
    );
  }

  Widget _button(IconData icon, VoidCallback onTap) {
    return Material(
      color: Colors.black.withOpacity(0.15),
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 14, color: Colors.white),
        ),
      ),
    );
  }
}
