import 'package:flutter/material.dart';
import 'package:tracko/Utils/CommonUtil.dart';

/// A circle with the initials of [name], or a question mark if it is empty.
class InitialsAvatar extends StatelessWidget {
  final String name;
  final double size;
  final double fontSize;
  final bool hasShadow;

  /// Whether to show only the first letter.
  final bool isShort;

  /// Whether to use the calmer colours of the lists of contacts and categories.
  /// Those have only one size of letters, so [fontSize] and [hasShadow] do not
  /// count then.
  final bool isMuted;

  const InitialsAvatar(
    this.name, {
    super.key,
    this.size = 32,
    this.fontSize = 13,
    this.hasShadow = false,
    this.isShort = false,
    this.isMuted = false,
  });

  String get _initials {
    if (name.trim().isEmpty) return '?';
    return isShort
        ? name.substring(0, 1).toUpperCase()
        : CommonUtil.getInitials(name.trimLeft());
  }

  @override
  Widget build(BuildContext context) {
    if (isMuted) {
      return CircleAvatar(
        radius: size / 2,
        child: Text(_initials, style: const TextStyle(color: Colors.white)),
      );
    }
    final theme = Theme.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: theme.primaryColor,
        shape: BoxShape.circle,
        boxShadow: hasShadow
            ? [
                BoxShadow(
                  color: theme.primaryColor.withOpacity(0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Center(
        child: Text(
          _initials,
          style: TextStyle(
            color: theme.colorScheme.onPrimary,
            fontWeight: FontWeight.bold,
            fontSize: fontSize,
          ),
        ),
      ),
    );
  }
}
