import 'package:flutter/material.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

/// Stays at the top of the page: the period with arrows to go to another one,
/// and the total of it.
class StatsPeriodHeader extends SliverPersistentHeaderDelegate {
  final String dateText;
  final bool canNavigate;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final bool hasNavigation;
  final String kindLabel;
  final double total;
  final Color kindColor;

  StatsPeriodHeader(StatsController controller)
      : dateText = controller.formattedDateRange,
        hasNavigation = controller.range != StatsRange.custom,
        canNavigate =
            controller.range != StatsRange.custom && !controller.loading,
        onPrevious = (() => controller.shiftAnchor(-1)),
        onNext = (() => controller.shiftAnchor(1)),
        kindLabel = controller.kindLabel,
        total = controller.total,
        kindColor = controller.kindColor;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(color: theme.dividerColor.withOpacity(0.1)),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(height: 36, child: _period(theme)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _total(theme),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _period(ThemeData theme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _arrow(theme, Icons.chevron_left_rounded, onPrevious),
        Text(
          dateText,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: theme.textTheme.bodyLarge?.color,
          ),
        ),
        _arrow(theme, Icons.chevron_right_rounded, onNext),
      ],
    );
  }

  Widget _arrow(ThemeData theme, IconData icon, VoidCallback onPressed) {
    return IconButton(
      icon: Icon(
        icon,
        size: 22,
        color: hasNavigation
            ? theme.textTheme.bodyLarge?.color
            : theme.hintColor.withOpacity(0.2),
      ),
      padding: EdgeInsets.zero,
      onPressed: canNavigate ? onPressed : null,
    );
  }

  Widget _total(ThemeData theme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          kindLabel,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: theme.hintColor,
          ),
        ),
        AmountText(amount: total, color: kindColor, fontSize: 15),
      ],
    );
  }

  @override
  double get maxExtent => 68.0;

  @override
  double get minExtent => 68.0;

  @override
  bool shouldRebuild(StatsPeriodHeader oldDelegate) => true;
}
