import 'package:datetime_picker_formfield/datetime_picker_formfield.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/app_card.dart';
import 'package:tracko/component/app_dropdown.dart';
import 'package:tracko/models/recurring_transaction.dart';
import 'package:tracko/pages/recurring_transaction_page/controllers/recurring_form_controller.dart';
import 'package:tracko/pages/smart_add_item/components/amount_input_section.dart';
import 'package:tracko/pages/smart_add_item/components/transaction_details_form.dart';
import 'package:tracko/pages/smart_add_item/components/transaction_type_selector.dart';

class RecurringTransactionFormPage extends StatefulWidget {
  final RecurringTransaction? transaction;

  const RecurringTransactionFormPage({Key? key, this.transaction})
      : super(key: key);

  @override
  State<RecurringTransactionFormPage> createState() =>
      _RecurringTransactionFormPageState();
}

class _RecurringTransactionFormPageState
    extends State<RecurringTransactionFormPage> {
  late final _controller = RecurringFormController(widget.transaction);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerUpdate);
    _load();
  }

  void _onControllerUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    _controller.dispose();
    super.dispose();
  }

  void _showMessage(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _load() async {
    try {
      await _controller.load();
    } catch (e) {
      if (mounted) _showMessage('Failed to load data: ${ErrorUtil.message(e)}');
    }
  }

  Future<void> _save() async {
    final problem = _controller.problem;
    if (problem != null) return _showMessage(problem);
    try {
      await _controller.save();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _showMessage('Failed to save: ${ErrorUtil.message(e)}');
    }
  }

  Color get _themeColor => switch (_controller.transactionType) {
        TransactionType.DEBIT => Colors.redAccent,
        TransactionType.TRANSFER => Colors.blueGrey,
        _ => Colors.teal,
      };

  @override
  Widget build(BuildContext context) {
    if (_controller.isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Recurring Transaction')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.transaction == null
            ? 'New Recurring Transaction'
            : 'Edit Recurring Transaction'),
        backgroundColor: _themeColor,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            TransactionTypeSelector(
              transactionType: _controller.transactionType,
              onTypeChanged: _controller.setTransactionType,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _amount(),
                  const SizedBox(height: 16),
                  _frequency(),
                  const SizedBox(height: 16),
                  _details(),
                  const SizedBox(height: 16),
                  _endDate(),
                  const SizedBox(height: 16),
                  _activeSwitch(),
                  const SizedBox(height: 24),
                  _saveButton(),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _amount() {
    return AmountInputSection(
      transactionType: _controller.transactionType,
      baseCurrency: _controller.baseCurrency,
      selectedCurrency: _controller.selectedCurrency,
      availableCurrencies: _controller.availableCurrencies,
      amountController: _controller.amountController,
      exchangeRateController: _controller.exchangeRateController,
      convertedAmount: _controller.convertedAmount,
      currencyRates: _controller.currencyRates,
      onCurrencyChanged: _controller.setCurrency,
    );
  }

  Widget _frequency() {
    return AppBottomSheetPicker<Frequency>(
      value: _controller.frequency,
      items: Frequency.values,
      title: 'Frequency',
      labelBuilder: (f) => f.name[0] + f.name.substring(1).toLowerCase(),
      iconBuilder: (_) => Icons.repeat,
      onSelected: (frequency) => _controller.update(() {
        if (frequency != null) _controller.frequency = frequency;
      }),
      allItemsLabel: 'Select Frequency',
      isExpanded: true,
    );
  }

  Widget _details() {
    void setAccount(int id) =>
        _controller.update(() => _controller.accountId = id);
    return TransactionDetailsForm(
      transactionType: _controller.transactionType,
      date: _controller.startDate,
      onDateChanged: (date) =>
          _controller.update(() => _controller.startDate = date),
      dateLabel: 'Start Date',
      categoryId: _controller.categoryId ?? 0,
      filteredCategories: _controller.filteredCategories,
      onCategoryChanged: (id) =>
          _controller.update(() => _controller.categoryId = id),
      onAddCategory: _load,
      accountId: _controller.accountId ?? 0,
      transferFromAccountId: _controller.accountId ?? 0,
      transferToAccountId: _controller.toAccountId ?? 0,
      accounts: _controller.accounts,
      onAccountChanged: setAccount,
      onTransferFromAccountChanged: setAccount,
      onTransferToAccountChanged: (id) =>
          _controller.update(() => _controller.toAccountId = id),
      onAddAccount: _load,
      nameController: _controller.nameController,
    );
  }

  Widget _endDate() {
    final endDate = _controller.endDate;
    void setEndDate(DateTime? date) =>
        _controller.update(() => _controller.endDate = date);
    OutlineInputBorder border(BorderSide side) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16), borderSide: side);
    return DateTimeField(
      initialValue: endDate,
      format: DateFormat('dd-MMM-yyyy'),
      readOnly: true,
      resetIcon: null,
      decoration: InputDecoration(
        labelText: 'End Date (Optional)',
        prefixIcon: const Icon(Icons.event_busy_outlined),
        suffixIcon: endDate == null
            ? null
            : IconButton(
                icon: const Icon(Icons.clear, size: 20),
                onPressed: () => setEndDate(null),
              ),
        border: border(BorderSide.none),
        enabledBorder: border(BorderSide(
            color: Theme.of(context).dividerColor.withOpacity(0.1))),
        focusedBorder: border(BorderSide(color: _themeColor, width: 2)),
        filled: true,
        fillColor: Theme.of(context).cardColor,
        contentPadding: const EdgeInsets.all(16),
      ),
      onShowPicker: (context, currentValue) => showDatePicker(
        context: context,
        initialDate: currentValue ??
            _controller.startDate.add(const Duration(days: 30)),
        firstDate: _controller.startDate,
        lastDate: DateTime(2100),
      ),
      onChanged: setEndDate,
    );
  }

  Widget _activeSwitch() {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SwitchListTile(
        title:
            const Text('Active', style: TextStyle(fontWeight: FontWeight.w600)),
        secondary: Icon(Icons.power_settings_new,
            color: _controller.isActive ? Colors.green : Colors.grey),
        value: _controller.isActive,
        activeColor: _themeColor,
        onChanged: (isActive) =>
            _controller.update(() => _controller.isActive = isActive),
      ),
    );
  }

  Widget _saveButton() {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: _themeColor,
        padding: const EdgeInsets.symmetric(vertical: 16),
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        elevation: 4,
      ),
      onPressed: _controller.isSaving ? null : _save,
      child: _controller.isSaving
          ? const SizedBox(
              width: 24,
              height: 24,
              child:
                  CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
            )
          : const Text(
              'Save',
              style: TextStyle(fontSize: 18.0, fontWeight: FontWeight.bold),
            ),
    );
  }
}
