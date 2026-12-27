import 'package:flutter/material.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/models/contact.dart';

/// Contacts that can be added to a split with one tap.
class FrequentSplitters extends StatelessWidget {
  final List<Contact> contacts;
  final ValueChanged<Contact> onAdd;

  const FrequentSplitters(
      {super.key, required this.contacts, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final contact in contacts)
            Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: _chip(Theme.of(context), contact),
            ),
        ],
      ),
    );
  }

  Widget _chip(ThemeData theme, Contact contact) {
    return ActionChip(
      avatar: CircleAvatar(
        radius: 14,
        backgroundColor: theme.primaryColor,
        child: Text(
          CommonUtil.getInitials(contact.name),
          style: TextStyle(
            color: theme.colorScheme.onPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 10,
          ),
        ),
      ),
      label: Text(contact.name, style: const TextStyle(fontSize: 12)),
      backgroundColor: theme.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.dividerColor.withOpacity(0.1)),
      ),
      onPressed: () => onAdd(contact),
    );
  }
}
