import 'package:flutter/material.dart';

/// Shown in place of a list that has nothing in it.
class EmptyView extends StatelessWidget {
  final IconData icon;
  final String title;

  /// Below the title, for example a hint or a button.
  final List<Widget> children;

  const EmptyView({
    super.key,
    required this.icon,
    required this.title,
    this.children = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: theme.disabledColor.withOpacity(0.05),
            shape: BoxShape.circle,
          ),
          child: Icon(icon,
              size: 48, color: theme.disabledColor.withOpacity(0.5)),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: theme.hintColor,
          ),
        ),
        ...children,
      ],
    );
  }
}
