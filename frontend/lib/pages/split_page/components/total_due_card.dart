import 'package:flutter/material.dart';
import 'package:tracko/Utils/WidgetUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/app_card.dart';

/// What a contact owes in all, or a check mark if it is nothing.
class TotalDueCard extends StatelessWidget {
  final double dueAmount;

  const TotalDueCard({super.key, required this.dueAmount});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      style: AppCardStyle.row,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        // Gets smaller if a high amount leaves too little room.
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            "Total Amount Due",
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 18.0,
              color: Theme.of(context).textTheme.bodyLarge?.color,
            ),
          ),
        ),
        trailing: dueAmount <= 0.0
            ? Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, size: 24.0, color: Colors.green),
              )
            : WidgetUtil.transformAmount2TextWidget(
                TransactionType.DEBIT, dueAmount,
                addSign: false),
      ),
    );
  }
}
