import 'package:flutter/material.dart';
import 'package:tracko/component/app_dropdown.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

class StatsFilterSection extends StatelessWidget {
  final StatsRange range;
  final StatsKind kind;
  final Account? selectedAccount;
  final List<Account> accounts;
  final Function(StatsRange) onRangeChanged;
  final Function(StatsKind) onKindChanged;
  final Function(Account?) onAccountChanged;

  const StatsFilterSection({
    Key? key,
    required this.range,
    required this.kind,
    required this.selectedAccount,
    required this.accounts,
    required this.onRangeChanged,
    required this.onKindChanged,
    required this.onAccountChanged,
  }) : super(key: key);

  String _rangeLabel(StatsRange r) {
    switch (r) {
      case StatsRange.weekly:
        return 'W';
      case StatsRange.monthly:
        return 'M';
      case StatsRange.yearly:
        return 'Y';
      case StatsRange.fiveYearly:
        return '5Y';
      case StatsRange.tenYearly:
        return '10Y';
      case StatsRange.custom:
        return 'Custom';
    }
  }

  IconData _rangeIcon(StatsRange r) {
    switch (r) {
      case StatsRange.weekly:
        return Icons.view_week_outlined;
      case StatsRange.monthly:
        return Icons.calendar_month_outlined;
      case StatsRange.yearly:
        return Icons.date_range_outlined;
      case StatsRange.fiveYearly:
        return Icons.date_range_outlined;
      case StatsRange.tenYearly:
        return Icons.date_range_outlined;
      case StatsRange.custom:
        return Icons.tune_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Column(
        children: [
          // Range chips + Kind toggle: side by side, or below each other on a
          // phone, where they do not fit in one line.
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 600;
              // On a phone the chips share the full width.
              Widget share(Widget chip, {int flex = 1}) =>
                  narrow ? Expanded(flex: flex, child: chip) : chip;
              final ranges = _buildChipGroup(context, [
                for (final r in StatsRange.values)
                  share(_buildRangeChip(context, r, padding: narrow ? 2 : 10),
                      flex: r == StatsRange.custom ? 2 : 1),
              ]);
              final kinds = _buildChipGroup(context, [
                share(_buildKindChip(
                    context, StatsKind.expense, "Expense", Colors.redAccent)),
                share(_buildKindChip(
                    context, StatsKind.income, "Income", Colors.teal)),
              ]);
              if (narrow) {
                return Column(
                  children: [ranges, const SizedBox(height: 8), kinds],
                );
              }
              return Row(children: [ranges, const Spacer(), kinds]);
            },
          ),
          const SizedBox(height: 8),
          // Account selector
          AppBottomSheetPicker<Account>(
            value: selectedAccount,
            items: accounts,
            title: 'Select Account',
            labelBuilder: (a) => a.name,
            iconBuilder: (a) => Icons.account_balance_wallet_outlined,
            onSelected: onAccountChanged,
            allItemsLabel: 'All Accounts',
          ),
        ],
      ),
    );
  }

  /// Chips in a rounded box.
  Widget _buildChipGroup(BuildContext context, List<Widget> chips) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(18),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(mainAxisSize: MainAxisSize.min, children: chips),
    );
  }

  Widget _buildRangeChip(BuildContext context, StatsRange r,
      {required double padding}) {
    final isSelected = range == r;
    return GestureDetector(
      onTap: () => onRangeChanged(r),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.symmetric(horizontal: padding),
        height: 30,
        decoration: BoxDecoration(
          color:
              isSelected ? Theme.of(context).primaryColor : Colors.transparent,
          borderRadius: BorderRadius.circular(15),
        ),
        alignment: Alignment.center,
        child: Text(
          _rangeLabel(r),
          style: TextStyle(
            color: isSelected
                ? Theme.of(context).colorScheme.onPrimary
                : Theme.of(context).hintColor,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  Widget _buildKindChip(
      BuildContext context, StatsKind value, String label, Color color) {
    final isSelected = kind == value;
    return GestureDetector(
      onTap: () => onKindChanged(value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        height: 30,
        decoration: BoxDecoration(
          color: isSelected ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(15),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Theme.of(context).hintColor,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
