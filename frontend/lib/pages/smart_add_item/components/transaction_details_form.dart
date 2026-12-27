import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:datetime_picker_formfield/datetime_picker_formfield.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/AccountDialog.dart';
import 'package:tracko/component/CategoryDialog.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/component/app_dropdown.dart';
import 'package:tracko/models/category.dart';

class TransactionDetailsForm extends StatelessWidget {
  final int transactionType;
  final DateTime date;
  final Function(DateTime) onDateChanged;
  final int categoryId;
  final List<Category> filteredCategories;
  final Function(int) onCategoryChanged;

  /// Called once a category is added. Without it, none can be added.
  final Function? onAddCategory;
  final int accountId;
  final int transferFromAccountId;
  final int transferToAccountId;
  final List<Account> accounts;
  final Function(int) onAccountChanged;
  final Function(int) onTransferFromAccountChanged;
  final Function(int) onTransferToAccountChanged;

  /// Called once an account is added. Without it, none can be added.
  final Function? onAddAccount;
  final TextEditingController nameController;
  final String dateLabel;
  final VoidCallback? onSwapTransferAccounts;

  const TransactionDetailsForm({
    Key? key,
    required this.transactionType,
    required this.date,
    required this.onDateChanged,
    required this.categoryId,
    required this.filteredCategories,
    required this.onCategoryChanged,
    required this.onAddCategory,
    required this.accountId,
    required this.transferFromAccountId,
    required this.transferToAccountId,
    required this.accounts,
    required this.onAccountChanged,
    required this.onTransferFromAccountChanged,
    required this.onTransferToAccountChanged,
    required this.onAddAccount,
    required this.nameController,
    this.dateLabel = 'Date',
    this.onSwapTransferAccounts,
  }) : super(key: key);

  InputDecoration _fieldDecoration(BuildContext context,
      {required String label, required IconData icon}) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 20),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide:
            BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Theme.of(context).primaryColor, width: 2),
      ),
      filled: true,
      fillColor: Theme.of(context).cardColor,
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTransfer = transactionType == TransactionType.TRANSFER;
    return Column(
      children: [
        _date(context),
        const SizedBox(height: 10),
        if (isTransfer)
          ..._transferAccounts()
        else ...[
          _category(context),
          const SizedBox(height: 10),
          _account(context),
        ],
        const SizedBox(height: 10),
        TextField(
          key: const Key('add_description_field'),
          controller: nameController,
          decoration: _fieldDecoration(context,
              label: 'Description', icon: Icons.description_outlined),
        ),
      ],
    );
  }

  Widget _date(BuildContext context) {
    return DateTimeField(
      initialValue: date,
      format: DateFormat('dd-MMM-yyyy'),
      readOnly: true,
      resetIcon: null,
      decoration: _fieldDecoration(context,
          label: dateLabel, icon: Icons.calendar_today_outlined),
      onShowPicker: (context, currentValue) => showDatePicker(
          context: context,
          firstDate: DateTime(1900),
          initialDate: currentValue ?? DateTime.now(),
          lastDate: DateTime(2100)),
      onChanged: (date) => onDateChanged(date ?? DateTime.now()),
    );
  }

  Widget _category(BuildContext context) {
    final onAdded = onAddCategory;
    return Row(
      children: [
        Expanded(
          child: AppBottomSheetPicker<Category>(
            key: const Key('add_category_picker'),
            value: _findCategory(categoryId),
            items: filteredCategories,
            title: 'Select Category',
            labelBuilder: (c) => c.name,
            iconBuilder: (c) => Icons.category_outlined,
            onSelected: (c) => onCategoryChanged(c?.id ?? 0),
            allItemsLabel: 'Category',
            isExpanded: true,
          ),
        ),
        const SizedBox(width: 10),
        _RoundButton(
          icon: Icons.add,
          onTap: onAdded == null
              ? null
              : () => showDialog(
                    context: context,
                    builder: (_) => CategoryDialog(
                      callback: onAdded,
                      categoryType: transactionType == TransactionType.CREDIT
                          ? 'INCOME'
                          : 'EXPENSE',
                    ),
                  ),
        ),
      ],
    );
  }

  Widget _account(BuildContext context) {
    final onAdded = onAddAccount;
    return Row(
      children: [
        Expanded(
          child: _accountPicker('Account', accountId, onAccountChanged,
              key: const Key('add_account_picker')),
        ),
        const SizedBox(width: 10),
        _RoundButton(
          icon: Icons.add,
          onTap: onAdded == null
              ? null
              : () => showDialog(
                    context: context,
                    builder: (_) => AccountDialog(callback: onAdded),
                  ),
        ),
      ],
    );
  }

  List<Widget> _transferAccounts() => [
        Row(
          children: [
            Expanded(
              child: _accountPicker('From Account', transferFromAccountId,
                  onTransferFromAccountChanged),
            ),
            if (onSwapTransferAccounts != null) ...[
              const SizedBox(width: 12),
              _RoundButton(
                  icon: Icons.swap_vert_rounded, onTap: onSwapTransferAccounts),
            ],
          ],
        ),
        const SizedBox(height: 10),
        _accountPicker(
            'To Account', transferToAccountId, onTransferToAccountChanged),
      ];

  Widget _accountPicker(String label, int id, Function(int) onChanged,
      {Key? key}) {
    return AppBottomSheetPicker<Account>(
      key: key,
      value: _findAccount(id),
      items: accounts,
      title: 'Select $label',
      labelBuilder: (a) => a.name,
      iconBuilder: (a) => Icons.account_balance_wallet_outlined,
      onSelected: (a) => onChanged(a?.id ?? 0),
      allItemsLabel: label,
      isExpanded: true,
    );
  }

  Account? _findAccount(int? id) {
    if (id == null || id == 0) return null;
    try {
      return accounts.firstWhere((a) => a.id == id);
    } catch (_) {
      return null;
    }
  }

  Category? _findCategory(int? id) {
    if (id == null || id == 0) return null;
    try {
      return filteredCategories.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }
}

/// A button next to a field. Greyed out without [onTap].
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _RoundButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Ink(
      decoration: BoxDecoration(
        color: theme.cardColor,
        shape: BoxShape.circle,
        border: Border.all(color: theme.dividerColor.withOpacity(0.1)),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          width: 48,
          child: Icon(icon,
              size: 20,
              color: onTap == null
                  ? theme.disabledColor
                  : theme.colorScheme.onSurface),
        ),
      ),
    );
  }
}
