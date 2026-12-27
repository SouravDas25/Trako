import 'package:flutter/material.dart';

/// Buttons to settle everything, or to take that back.
class SettleButtons extends StatelessWidget {
  final ValueChanged<bool> onSettle;

  const SettleButtons({super.key, required this.onSettle});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: _button('Settle', Colors.green, true)),
        const SizedBox(width: 12),
        Expanded(child: _button('Unsettle', Colors.red, false)),
      ],
    );
  }

  Widget _button(String label, Color color, bool settle) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
      ),
      onPressed: () => onSettle(settle),
      child: Text(label),
    );
  }
}

/// Does what [SettleButtons] do, from the title bar.
class SettleMenu extends StatelessWidget {
  final ValueChanged<bool> onSettle;

  const SettleMenu({super.key, required this.onSettle});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<bool>(
      icon: const Icon(Icons.more_vert),
      onSelected: onSettle,
      itemBuilder: (_) => [
        _item("Settle All", Icons.check_circle, Colors.green, true),
        _item("Unsettle All", Icons.clear, Colors.red, false),
      ],
    );
  }

  PopupMenuItem<bool> _item(
      String label, IconData icon, Color color, bool settle) {
    return PopupMenuItem<bool>(
      value: settle,
      child: AbsorbPointer(
        child: TextButton.icon(
          onPressed: () {},
          icon: Icon(icon, color: color),
          label: Text(label),
        ),
      ),
    );
  }
}
