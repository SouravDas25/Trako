import 'package:flutter/material.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/component/initials_avatar.dart';
import 'package:tracko/models/account.dart';

/// An account in a compact list, which only opens it.
class AccountOverviewRow extends StatelessWidget {
  final Account account;

  /// Null when it is not known.
  final double? balance;
  final VoidCallback onTap;

  const AccountOverviewRow({
    super.key,
    required this.account,
    required this.balance,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.dividerColor.withOpacity(0.08),
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            children: [
              InitialsAvatar(account.name),
              const SizedBox(width: 10),
              Expanded(child: _name(theme)),
              AmountText(amount: balance, currencyCode: account.currency),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 20, color: theme.hintColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _name(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          account.name,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          account.currency,
          style: TextStyle(fontSize: 12, color: theme.hintColor),
        ),
      ],
    );
  }
}
