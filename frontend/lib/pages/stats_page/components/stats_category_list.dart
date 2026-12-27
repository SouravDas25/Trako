import 'package:flutter/material.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';
import 'package:tracko/Utils/ChartUtil.dart';

class StatsCategoryList extends StatelessWidget {
  final bool loading;
  final String? error;
  final List<CategoryStat> stats;
  final double total;
  final Color kindColor;
  final Function(CategoryStat) onCategoryTap;

  const StatsCategoryList({
    Key? key,
    required this.loading,
    required this.error,
    required this.stats,
    required this.total,
    required this.kindColor,
    required this.onCategoryTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.only(top: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (error != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Center(
          child: Text(error!, style: const TextStyle(color: Colors.red)),
        ),
      );
    }

    if (stats.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 40),
        child: Center(child: Text('No data')),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Categories',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).hintColor,
                letterSpacing: 0.5,
              ),
            ),
          ),
          for (final (i, stat) in stats.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CategoryRow(
                stat: stat,
                share: total > 0 ? stat.amount / total : 0.0,
                color: ChartUtil.getColor(i),
                amountColor: kindColor,
                onTap: () => onCategoryTap(stat),
              ),
            ),
        ],
      ),
    );
  }
}

/// A category, its amount, and a bar for its share of the total.
class _CategoryRow extends StatelessWidget {
  final CategoryStat stat;

  /// From 0 to 1.
  final double share;
  final Color color;
  final Color amountColor;
  final VoidCallback onTap;

  const _CategoryRow({
    required this.stat,
    required this.share,
    required this.color,
    required this.amountColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 36,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _nameAndAmount(),
                    const SizedBox(height: 6),
                    _bar(theme),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right,
                  size: 18, color: theme.hintColor.withOpacity(0.4)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nameAndAmount() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            stat.categoryName,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        AmountText(amount: stat.amount, color: amountColor, fontSize: 12),
      ],
    );
  }

  Widget _bar(ThemeData theme) {
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: share,
              backgroundColor: color.withOpacity(0.12),
              valueColor: AlwaysStoppedAnimation<Color>(color),
              minHeight: 5,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 48,
          child: Text(
            '${(share * 100).toStringAsFixed(1)}%',
            style: TextStyle(
              fontSize: 12,
              color: theme.hintColor,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }
}
