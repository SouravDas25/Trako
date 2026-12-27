import 'package:flutter/material.dart' hide Split;
import 'package:tracko/Utils/WidgetUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/app_card.dart';
import 'package:tracko/component/initials_avatar.dart';
import 'package:tracko/models/split.dart';

/// The share of a contact in one expense, and whether they have paid it back.
class ContactSplitCard extends StatelessWidget {
  final Split split;
  final VoidCallback onTap;

  const ContactSplitCard({super.key, required this.split, required this.onTap});

  @override
  Widget build(BuildContext context) {
    // Null if the expense could not be loaded.
    final name = split.transaction?.name ?? '';
    final isSettled = split.isSettled == 1;
    return AppCard(
      style: AppCardStyle.row,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        dense: true,
        visualDensity: VisualDensity.compact,
        onTap: onTap,
        leading:
            InitialsAvatar(name, size: 40, fontSize: 14, hasShadow: true),
        title: Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16.0,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).textTheme.bodyLarge?.color,
          ),
        ),
        subtitle: _status(isSettled),
        trailing: WidgetUtil.transformAmount2TextWidget(
            isSettled ? TransactionType.CREDIT : TransactionType.DEBIT,
            split.amount,
            addSign: false),
      ),
    );
  }

  Widget _status(bool isSettled) {
    final color = isSettled ? Colors.green : Colors.red;
    return Row(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.0),
          child: Icon(isSettled ? Icons.check_circle : Icons.schedule,
              size: 14.0, color: color),
        ),
        const SizedBox(width: 4),
        Text(
          isSettled ? "Settled" : "Pending",
          style: TextStyle(
              fontSize: 13, color: color, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
