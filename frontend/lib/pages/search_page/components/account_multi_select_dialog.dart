import 'package:flutter/material.dart';
import 'package:tracko/models/account.dart';

/// Lets several accounts be ticked. Calls [onSelectionChanged] once that is
/// confirmed.
class AccountMultiSelectDialog extends StatefulWidget {
  final List<Account> accounts;
  final List<int> selectedIds;
  final ValueChanged<List<int>> onSelectionChanged;

  const AccountMultiSelectDialog({
    super.key,
    required this.accounts,
    required this.selectedIds,
    required this.onSelectionChanged,
  });

  @override
  State<AccountMultiSelectDialog> createState() =>
      _AccountMultiSelectDialogState();
}

class _AccountMultiSelectDialogState extends State<AccountMultiSelectDialog> {
  late final List<int> _selectedIds = List.of(widget.selectedIds);

  void _setSelected(int id, bool isSelected) => setState(
      () => isSelected ? _selectedIds.add(id) : _selectedIds.remove(id));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Select Accounts'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: widget.accounts.length,
          itemBuilder: (context, index) {
            final account = widget.accounts[index];
            return CheckboxListTile(
              title: Text(account.name),
              subtitle: Text(account.currency),
              value: _selectedIds.contains(account.id),
              onChanged: (isTicked) =>
                  _setSelected(account.id!, isTicked == true),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            widget.onSelectionChanged(_selectedIds);
            Navigator.of(context).pop();
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
