import 'package:flutter/material.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/component/app_card.dart';
import 'package:tracko/component/initials_avatar.dart';
import 'package:tracko/models/contact.dart';

/// A contact and what they still owe.
class ContactDueCard extends StatelessWidget {
  final Contact contact;
  final double dueAmount;
  final VoidCallback onTap;

  const ContactDueCard({
    super.key,
    required this.contact,
    required this.dueAmount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      style: AppCardStyle.row,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        onTap: onTap,
        leading: InitialsAvatar(contact.name,
            size: 48, fontSize: 18, hasShadow: true, isShort: true),
        title: Text(
          contact.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: theme.textTheme.bodyLarge?.color,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4.0),
          child: Text(
            contact.phoneNo.isNotEmpty ? contact.phoneNo : contact.email,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: theme.hintColor,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        trailing: AmountText(
          amount: dueAmount,
          color: dueAmount > 0 ? Colors.red.shade400 : Colors.green.shade600,
        ),
      ),
    );
  }
}
