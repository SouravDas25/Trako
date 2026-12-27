import 'package:flutter/material.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/models/transaction_period_summary.dart';

/// Above the rows of [PeriodSummaryRow]. [period] says what a row stands for.
class PeriodSummaryHeader extends StatelessWidget {
  final String period;

  const PeriodSummaryHeader({super.key, required this.period});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: theme.hintColor,
    );
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: theme.cardColor,
          child: Row(
            children: [
              Expanded(child: Text(period, style: style)),
              for (final title in const ["Income", "Expense", "Net"])
                Expanded(
                  child:
                      Text(title, style: style, textAlign: TextAlign.right),
                ),
            ],
          ),
        ),
        Divider(
          height: 0.5,
          thickness: 0.5,
          color: theme.dividerColor.withOpacity(0.2),
        ),
      ],
    );
  }
}

/// The income, the expenses and the difference of one month or year.
class PeriodSummaryRow extends StatelessWidget {
  final String title;
  final TransactionPeriodSummary summary;

  /// Every other row is tinted.
  final int index;
  final VoidCallback onTap;

  const PeriodSummaryRow({
    super.key,
    required this.title,
    required this.summary,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color:
          index.isEven ? Colors.transparent : theme.cardColor.withOpacity(0.4),
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.dividerColor.withOpacity(0.06),
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(child: _period(theme)),
              _amount(summary.income, Colors.green),
              _amount(summary.expense, Colors.red),
              _amount(summary.netTotal,
                  summary.netTotal >= 0 ? Colors.green : Colors.red),
            ],
          ),
        ),
      ),
    );
  }

  Widget _period(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 1),
        Text("${summary.count} txns",
            style: TextStyle(fontSize: 12, color: theme.hintColor)),
      ],
    );
  }

  Widget _amount(double amount, Color color) {
    return Expanded(
      child: AmountText(
        amount: amount,
        color: color,
        fontSize: 13,
        textAlign: TextAlign.right,
      ),
    );
  }
}
