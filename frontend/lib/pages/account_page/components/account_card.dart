import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/component/app_card.dart';
import 'package:tracko/component/initials_avatar.dart';
import 'package:tracko/models/account.dart';

/// An account that can be opened and edited, and deleted with a swipe.
class AccountCard extends StatelessWidget {
  final Account account;

  /// Null when it is not known.
  final double? balance;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const AccountCard({
    super.key,
    required this.account,
    required this.balance,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Slidable(
      endActionPane: ActionPane(
        motion: const ScrollMotion(),
        children: [
          SlidableAction(
            onPressed: (_) => onDelete(),
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
            icon: Icons.delete,
            label: 'Delete',
          ),
        ],
      ),
      child: AppCard(
        style: AppCardStyle.row,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          onTap: onTap,
          leading: InitialsAvatar(account.name,
              size: 48, fontSize: 18, hasShadow: true),
          title: Text(
            account.name,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: theme.textTheme.bodyLarge?.color,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4.0),
            child: Text(
              account.currency,
              style: TextStyle(
                fontSize: 13,
                color: theme.hintColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AmountText(amount: balance, currencyCode: account.currency),
              const SizedBox(width: 8),
              IconButton(
                icon: Icon(Icons.edit_outlined,
                    size: 24, color: theme.primaryColor),
                onPressed: onEdit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
