import 'package:flutter/material.dart';

/// How much an [AppCard] stands out from the page.
enum AppCardStyle {
  /// Only a border.
  flat,

  /// A border and a faint shadow.
  raised,

  /// For the rows of a list: a clear shadow and nearly no border.
  row,
}

/// A rounded box in the card colour of the theme.
///
/// A tap on something inside shows its ripple, which a coloured box would hide.
class AppCard extends StatelessWidget {
  final Widget child;
  final AppCardStyle style;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;

  const AppCard({
    super.key,
    required this.child,
    this.style = AppCardStyle.flat,
    this.margin,
    this.padding,
  });

  List<BoxShadow>? get _shadow => switch (style) {
        AppCardStyle.flat => null,
        AppCardStyle.raised => [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        AppCardStyle.row => [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: _shadow,
        border: Border.all(
          color: theme.dividerColor
              .withOpacity(style == AppCardStyle.row ? 0.05 : 0.1),
        ),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
