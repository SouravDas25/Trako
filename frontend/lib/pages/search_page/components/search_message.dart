import 'package:flutter/material.dart';

/// Shown in place of the results: what to do, that there are none, or an error.
class SearchMessage extends StatelessWidget {
  final IconData icon;
  final String? title;

  /// Below the title, each a little smaller than the one before.
  final List<String> details;

  const SearchMessage({
    super.key,
    required this.icon,
    this.title,
    this.details = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 64, color: theme.hintColor),
        const SizedBox(height: 16),
        if (title != null)
          Text(
            title!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: theme.textTheme.bodyLarge?.color,
            ),
          ),
        for (final (i, detail) in details.indexed) ...[
          const SizedBox(height: 8),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.0 - i, color: theme.hintColor),
          ),
        ],
      ],
    );
  }
}
