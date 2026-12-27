import 'dart:math';

import 'package:flutter/material.dart' hide Split;
import 'package:flutter_masked_text2/flutter_masked_text2.dart';
import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/component/select_backend_contact.dart';
import 'package:tracko/controllers/AccountController.dart';
import 'package:tracko/controllers/CategoryController.dart';
import 'package:tracko/controllers/TransactionController.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/models/category.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/models/split.dart';
import 'package:tracko/models/transaction.dart';
import 'package:tracko/repositories/contact_repository.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/di/di.dart';

class SmartAddItemController extends ChangeNotifier {
  final Transaction transaction;
  final bool isEdit;

  // Controllers
  final TextEditingController commentsController = TextEditingController();
  final MoneyMaskedTextController amountController = MoneyMaskedTextController(
      decimalSeparator: '.', thousandSeparator: ',', initialValue: 0.00);
  final TextEditingController exchangeRateController =
      TextEditingController(text: '1.0');
  final TextEditingController nameController = TextEditingController();

  /// The weight or the amount of each person, depending on [splitMode]. You come
  /// first, then [splitList] in order.
  List<TextEditingController> splitValueControllers = [];

  // State
  DateTime date = DateTime.now();
  int categoryId = 0;
  int accountId = 0;
  int transferFromAccountId = 0;
  int transferToAccountId = 0;
  int transactionType = 0;

  String baseCurrency = 'INR';
  String selectedCurrency = 'INR';
  double convertedAmount = 0.0;

  List<String> availableCurrencies = ['INR'];
  Map<String, double> currencyRates = {};

  Set<Contact> splitList = {};
  SplitMode splitMode = SplitMode.equal;

  /// The amounts that were typed in, in cents and oldest first. You are null.
  final Map<Contact?, int> _typedAmounts = {};

  /// How those without a typed amount share the rest. Equally, if empty.
  final Map<Contact?, double> _restWeights = {};

  /// What the backend has, by contact. Kept here, because a save replaces the
  /// splits of [transaction] even if it fails.
  Map<int?, Split> _storedSplits = {};
  List<Category> categories = [];
  List<Account> accounts = [];
  List<Contact> myContacts = [];

  /// Who can be added to the split with one tap.
  List<Contact> get frequentSplitters =>
      myContacts.where((c) => !splitList.contains(c)).toList();

  late final ContactRepository _contactRepo;

  bool isLoading = true;
  bool loadFailed = false;

  /// Whether the splits are known, so that they can be changed and saved.
  bool get isLoaded => !isLoading && !loadFailed;

  SmartAddItemController(this.transaction) : isEdit = transaction.id != null {
    _contactRepo = sl<ContactRepository>();
    _initFromTransaction();
    _setupListeners();
    initData();
  }

  void _initFromTransaction() {
    date = transaction.date;

    if (transaction.originalCurrency != null &&
        transaction.originalCurrency!.isNotEmpty) {
      selectedCurrency = transaction.originalCurrency!;
      amountController.text =
          (transaction.originalAmount ?? 0.0).toStringAsFixed(2);
      exchangeRateController.text =
          (transaction.exchangeRate ?? 1.0).toString();
    } else {
      amountController.text = (transaction.amount == 0.0)
          ? "0.00"
          : transaction.amount.toStringAsFixed(2);
    }

    commentsController.text = transaction.comments;
    categoryId = transaction.categoryId;
    accountId = transaction.accountId;
    transferFromAccountId = transaction.fromAccountId ?? transaction.accountId;
    transferToAccountId = transaction.toAccountId ?? transaction.accountId;
    nameController.text = transaction.name;
    transactionType = transaction.transactionType;
    // The others are not known yet.
    availableCurrencies = [selectedCurrency];

    _readSplits();
  }

  void _setupListeners() {
    amountController.addListener(updateCalculatedAmount);
    exchangeRateController.addListener(updateCalculatedAmount);
  }

  Future<void> initData() async {
    isLoading = true;
    loadFailed = false;
    notifyListeners();

    try {
      await _load();
    } catch (e) {
      AppLog.e('Error loading the form', e);
      loadFailed = true;
    }

    isLoading = false;
    notifyListeners();
  }

  Future<void> _load() async {
    // All at once, because nothing can be saved before they are done.
    final (user, fullTx, allCategories, allAccounts, contacts, _) = await (
      sl<SessionService>().fetchMe(),
      // Reload transaction to get full details (like linkedTransactionId) which might be missing from list DTO
      isEdit
          ? TransactionController.findById(transaction.id!)
          : Future<Transaction?>.value(),
      CategoryController.getAllCategories(),
      AccountController.getAllAccounts(),
      _contactRepo.listMine(),
      TransactionController.loadSplits(transaction),
    ).wait;
    final linkedTx = await _loadLinked(fullTx?.linkedTransactionId);
    if (_isDisposed) return;

    // The form changes only now that everything is there. A failure leaves it
    // as it is, and nothing that was typed in meanwhile gets lost.
    baseCurrency = user.baseCurrency.isNotEmpty ? user.baseCurrency : 'INR';
    availableCurrencies = {
      baseCurrency,
      ...user.secondaryCurrencies.map((uc) => uc.currencyCode),
      if (transaction.originalCurrency?.isNotEmpty ?? false)
        transaction.originalCurrency!,
    }.toList();
    currencyRates = {
      for (final uc in user.secondaryCurrencies)
        uc.currencyCode: uc.exchangeRate
    };
    if (transaction.id == null && transaction.originalCurrency == null) {
      selectedCurrency = baseCurrency;
      exchangeRateController.text = '1.0';
    }

    categories = allCategories;
    accounts = allAccounts;
    myContacts = contacts;
    _ensureValidCategorySelection();
    _readSplits();

    // An expense that has become an income meanwhile has no splits.
    if (transactionType != transaction.transactionType) {
      setTransactionType(transactionType);
    }

    if (fullTx != null) {
      transaction.linkedTransactionId = fullTx.linkedTransactionId;
      transaction.transactionType = fullTx.transactionType;
      transaction.accountId = fullTx.accountId;
    }
    if (linkedTx != null) {
      final isDebit = transaction.transactionType == TransactionType.DEBIT;
      transferFromAccountId =
          isDebit ? transaction.accountId : linkedTx.accountId;
      transferToAccountId =
          isDebit ? linkedTx.accountId : transaction.accountId;
    }
    updateCalculatedAmount();
  }

  /// The other side of a transfer.
  Future<Transaction?> _loadLinked(int? id) async {
    if (id == null) return null;
    try {
      return await TransactionController.findById(id);
    } catch (e) {
      AppLog.e('Error loading linked transaction', e);
      return null;
    }
  }

  /// Takes over who the transaction is split with, and how.
  void _readSplits() {
    splitList = Set<Contact>.from(transaction.contacts);
    _storedSplits = {for (final s in transaction.splits) s.contactId: s};
    final splits =
        splitList.map((c) => _storedSplits[c.id]).whereType<Split>().toList();

    splitMode = SplitMode.equal;
    _typedAmounts.clear();
    _restWeights.clear();
    var values = <String>[];
    if (splits.isNotEmpty && splits.length == splitList.length) {
      final total = splits.first.totalWeight;
      final equalShare = transaction.amount / (splits.length + 1);
      if (total != null &&
          splits.every((s) => s.weight != null && s.totalWeight == total)) {
        final weights = splits.map((s) => s.weight!).toList();
        weights.insert(0, max(0, total - weights.reduce((a, b) => a + b)));
        if (weights.any((w) => (w - 1).abs() > 0.001)) {
          splitMode = SplitMode.weight;
          values = weights.map(_weightText).toList();
        }
      } else if (splits.any((s) => (s.amount - equalShare).abs() >= 0.01)) {
        // Splits are stored in the base currency.
        final rate = transaction.exchangeRate ?? 1.0;
        splitMode = SplitMode.amount;
        final amounts = splits.map((s) => _cents(s.amount / rate)).toList();
        // Another total may have been typed in already.
        final yours =
            _cents(transaction.amount / rate) - amounts.reduce((a, b) => a + b);
        for (final (i, contact) in splitList.indexed) {
          // Whoever pays the same as you shared the rest with you.
          if ((amounts[i] - yours).abs() > 1 || _isSettled(contact)) {
            _typedAmounts[contact] = amounts[i];
          }
        }
      }
    }
    _setSplitValues(values);
    _showBalancedAmounts();
  }

  bool _isSettled(Contact contact) => _storedSplits[contact.id]?.isSettled == 1;

  static String _weightText(double weight) =>
      weight.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  static int _cents(double amount) => (amount * 100).round();

  static String _amountText(int cents) =>
      cents > 0 ? (cents / 100).toStringAsFixed(2) : '';

  int get _totalCents => _cents(castAmountText2Double(amountController.text));

  /// The typed amounts that stay as they are, oldest first. One person always
  /// has to be left to take the rest, and a lower total can leave too little. The
  /// oldest amounts then give way.
  Map<Contact?, int> _fixedAmounts() {
    var rest = _totalCents;
    final fixed = <MapEntry<Contact?, int>>[];
    for (final typed in _typedAmounts.entries.toList().reversed) {
      if (fixed.length == splitList.length) break;
      if (typed.value > rest) continue;
      fixed.add(typed);
      rest -= typed.value;
    }
    return Map.fromEntries(fixed.reversed);
  }

  /// What each person pays in [SplitMode.amount], in cents. Always adds up to
  /// the total: whoever has no fixed amount shares what the others leave.
  List<int> _balancedAmounts() {
    final people = <Contact?>[null, ...splitList];
    final fixed = _fixedAmounts();
    var rest = _totalCents - fixed.values.fold<int>(0, (a, b) => a + b);
    var weights = {
      for (final person in people)
        if (!fixed.containsKey(person)) person: _restWeights[person] ?? 1.0
    };
    if (weights.values.every((w) => w == 0)) {
      weights = weights.map((person, _) => MapEntry(person, 1.0));
    }
    var weightLeft = weights.values.fold(0.0, (a, b) => a + b);
    return people.map((person) {
      final weight = weights[person];
      if (weight == null) return fixed[person]!;
      // Rounded up, so the odd cent goes to whoever comes first.
      final share = weightLeft > 0
          ? min(rest, (rest * weight / weightLeft - 1e-6).ceil())
          : 0;
      rest -= share;
      weightLeft -= weight;
      return share;
    }).toList();
  }

  /// Writes the balanced amounts into the fields, except the one at [typingIn].
  void _showBalancedAmounts({int? typingIn}) {
    // Without a total there is nothing to divide yet.
    if (splitMode != SplitMode.amount || _totalCents == 0) return;
    for (final (i, cents) in _balancedAmounts().indexed) {
      final text = _amountText(cents);
      if (i != typingIn && splitValueControllers[i].text != text) {
        splitValueControllers[i].text = text;
      }
    }
  }

  /// The weight or amount of somebody for whom nothing is typed in yet.
  String get _newSplitValue => splitMode == SplitMode.weight ? '1' : '';

  /// Replaces the split fields. People beyond the end of [values] start afresh.
  void _setSplitValues(List<String> values) {
    for (final controller in splitValueControllers) {
      controller.dispose();
    }
    splitValueControllers = List.generate(
        splitList.length + 1,
        (i) => TextEditingController(
            text: i < values.length ? values[i] : _newSplitValue));
  }

  /// What each person pays, in the currency of the amount field. You come first,
  /// then [splitList] in order.
  List<double> get splitShares {
    final total = castAmountText2Double(amountController.text);
    final values = splitValueControllers
        .map((c) => castAmountText2Double(c.text))
        .toList();
    switch (splitMode) {
      case SplitMode.equal:
        return List.filled(values.length, total / values.length);
      case SplitMode.weight:
        final totalWeight = values.reduce((a, b) => a + b);
        return values
            .map((w) => totalWeight > 0 ? total * w / totalWeight : 0.0)
            .toList();
      case SplitMode.amount:
        return _balancedAmounts().map((cents) => cents / 100).toList();
    }
  }

  void setSplitMode(SplitMode mode) {
    if (mode == splitMode) return;
    _typedAmounts.clear();
    _restWeights.clear();
    if (mode == SplitMode.amount) {
      // Amounts start from what everyone pays now.
      final shares = splitShares;
      for (var i = 0; i < shares.length; i++) {
        final person = _personAt(i);
        if (splitMode == SplitMode.weight) {
          _restWeights[person] =
              castAmountText2Double(splitValueControllers[i].text);
        }
        // Whoever has paid back should not owe something else.
        if (person != null && _isSettled(person) && shares[i] > 0) {
          _typedAmounts[person] = _cents(shares[i]);
        }
      }
    }
    splitMode = mode;
    _setSplitValues([]);
    _showBalancedAmounts();
    notifyListeners();
  }

  Contact? _personAt(int index) =>
      index == 0 ? null : splitList.elementAt(index - 1);

  /// Whether the amount at [index] stays as it is when another one changes.
  bool isSplitFixed(int index) =>
      splitMode == SplitMode.amount &&
      _fixedAmounts().containsKey(_personAt(index));

  /// Lets the amount at [index] follow the others again.
  void releaseSplit(int index) {
    _typedAmounts.remove(_personAt(index));
    _showBalancedAmounts();
    notifyListeners();
  }

  /// Takes over what was typed into the split field at [index].
  void onSplitValueChanged(int index) {
    if (splitMode == SplitMode.amount) _fixAmount(index);
    notifyListeners();
  }

  void _fixAmount(int index) {
    final person = _personAt(index);
    final field = splitValueControllers[index];
    var cents = _cents(castAmountText2Double(field.text));
    // Removed first, so that it becomes the newest.
    _typedAmounts.remove(person);
    if (_totalCents > 0) {
      final others = _fixedAmounts();
      if (field.text.isNotEmpty && others.length == splitList.length) {
        // Everyone else is fixed, but somebody has to take the rest.
        others.remove(others.keys.first);
      }
      _typedAmounts
        ..clear()
        ..addAll(others);
      final left = _totalCents - others.values.fold<int>(0, (a, b) => a + b);
      if (cents > left) {
        cents = left;
        final text = (left / 100).toStringAsFixed(2);
        field.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length));
      }
    }
    // An emptied field follows the others again.
    if (field.text.isNotEmpty) _typedAmounts[person] = cents;
    _showBalancedAmounts(typingIn: index);
  }

  void _checkSplits() {
    final shares = splitShares;
    for (final (i, contact) in splitList.indexed) {
      if (shares[i + 1] <= 0) {
        throw Exception("${contact.name} has nothing to pay in the split");
      }
    }
  }

  /// What [contact] owes in the base currency when they pay [share].
  double _owedAmount(Contact contact, double share, double exchangeRate) {
    final owed = share * exchangeRate;
    final stored = _storedSplits[contact.id]?.amount;
    if (stored == null) return owed;
    // Typed amounts are rounded to a cent of the expense's currency. Whoever
    // still pays the same there owes what is stored.
    final isRounded = splitMode == SplitMode.amount || _isSettled(contact);
    final isSame = (owed - stored).abs() < 0.005 * exchangeRate + 1e-6;
    return isRounded && isSame ? stored : owed;
  }

  /// The splits to save, in the base currency.
  List<Split> _buildSplits(double exchangeRate) {
    final shares = splitShares;
    // An equal split is one where everyone weighs the same.
    final weights = splitMode == SplitMode.equal
        ? List.filled(shares.length, 1.0)
        : splitValueControllers
            .map((c) => castAmountText2Double(c.text))
            .toList();
    final hasWeights = splitMode != SplitMode.amount;
    return [
      for (final (i, contact) in splitList.indexed)
        Split()
          ..contactId = contact.id
          ..contact = contact
          ..amount = _owedAmount(contact, shares[i + 1], exchangeRate)
          ..weight = hasWeights ? weights[i + 1] : null
          ..totalWeight = hasWeights ? weights.reduce((a, b) => a + b) : null
    ];
  }

  void updateCalculatedAmount() {
    if (selectedCurrency != baseCurrency) {
      double amt = castAmountText2Double(amountController.text);
      double rate = double.tryParse(exchangeRateController.text) ?? 1.0;
      convertedAmount = amt * rate;
    } else {
      convertedAmount = castAmountText2Double(amountController.text);
    }
    _showBalancedAmounts();
    notifyListeners();
  }

  List<Category> get filteredCategories {
    final usable = categories.where((c) => !Category.isForTransfers(c.name));
    if (transactionType == TransactionType.CREDIT) {
      return usable
          .where((c) => (c.categoryType).toUpperCase() == 'INCOME')
          .toList();
    }
    if (transactionType == TransactionType.DEBIT) {
      return usable
          .where((c) => (c.categoryType).toUpperCase() == 'EXPENSE')
          .toList();
    }
    return usable.toList();
  }

  void _ensureValidCategorySelection() {
    final filtered = filteredCategories;
    final ids = filtered.map((c) => c.id).whereType<int>().toSet();
    if (categoryId != 0 && ids.contains(categoryId)) return;
    categoryId = 0;
  }

  /// Takes over a category that was just added, and selects it if it fits.
  Future<void> addNewCategory() async {
    final known = categories.map((c) => c.id).toSet();
    categories = await CategoryController.getAllCategories();
    final added = filteredCategories.where((c) => !known.contains(c.id));
    if (added.isNotEmpty) categoryId = added.last.id!;
    notifyListeners();
  }

  /// Takes over an account that was just added, and selects it.
  Future<void> addNewAccount() async {
    final known = accounts.map((a) => a.id).toSet();
    accounts = await AccountController.getAllAccounts();
    final added = accounts.where((a) => !known.contains(a.id));
    if (added.isNotEmpty) accountId = added.last.id!;
    notifyListeners();
  }

  void setTransactionType(int type) {
    if (type == TransactionType.CREDIT || type == TransactionType.TRANSFER) {
      splitList.clear();
      _typedAmounts.clear();
      splitMode = SplitMode.equal;
      _setSplitValues([]);
    }
    transactionType = type;
    _ensureValidCategorySelection();
    notifyListeners();
  }

  void setCurrency(String currency) {
    selectedCurrency = currency;
    if (selectedCurrency == baseCurrency) {
      exchangeRateController.text = '1.0';
    } else if (currencyRates.containsKey(selectedCurrency)) {
      exchangeRateController.text = currencyRates[selectedCurrency].toString();
    }
    updateCalculatedAmount();
    notifyListeners();
  }

  void setDate(DateTime newDate) {
    date = newDate;
    notifyListeners();
  }

  void setCategory(int id) {
    categoryId = id;
    notifyListeners();
  }

  void setAccount(int id) {
    accountId = id;
    notifyListeners();
  }

  void setTransferFromAccount(int id) {
    transferFromAccountId = id;
    if (transferToAccountId == 0) transferToAccountId = id;
    notifyListeners();
  }

  void setTransferToAccount(int id) {
    transferToAccountId = id;
    notifyListeners();
  }

  void swapTransferAccounts() {
    final temp = transferFromAccountId;
    transferFromAccountId = transferToAccountId;
    transferToAccountId = temp;
    notifyListeners();
  }

  Future<void> addSplit(Contact backendContact) async {
    if (!splitList.contains(backendContact)) {
      splitList.add(backendContact);
      splitValueControllers.add(TextEditingController(text: _newSplitValue));
      _showBalancedAmounts();
      notifyListeners();
    }
  }

  void syncSplits(List<Contact> contacts) {
    final values = {
      for (final (i, contact) in splitList.indexed)
        contact: splitValueControllers[i + 1].text
    };
    final yours = splitValueControllers.first.text;
    splitList = Set<Contact>.from(contacts);
    _setSplitValues(
        [yours, ...splitList.map((c) => values[c] ?? _newSplitValue)]);
    _typedAmounts.removeWhere((c, _) => c != null && !splitList.contains(c));
    if (splitList.isEmpty) setSplitMode(SplitMode.equal);
    _showBalancedAmounts();
    notifyListeners();
  }

  void removeSplit(Contact contact, int index) {
    splitList.remove(contact);
    // index=0 is reserved for implicit "You" row in UI
    final controllerIndex = index;
    if (controllerIndex > 0 &&
        controllerIndex < splitValueControllers.length) {
      splitValueControllers[controllerIndex].dispose();
      splitValueControllers.removeAt(controllerIndex);
    }
    _typedAmounts.remove(contact);
    if (splitList.isEmpty) setSplitMode(SplitMode.equal);
    _showBalancedAmounts();
    notifyListeners();
  }

  double castAmountText2Double(String text) {
    text = text.replaceAll(",", "");
    return double.tryParse(text) ?? 0.0;
  }

  Transaction prepareTransactionForSave() {
    double inputAmount = castAmountText2Double(amountController.text);
    if (inputAmount <= 0) {
      throw Exception("Amount should be non-zero and non-negative");
    }

    if (nameController.text.trim().isEmpty) {
      throw Exception("Description has to be specified");
    }

    if (transactionType == TransactionType.TRANSFER) {
      if (transferFromAccountId == 0 || transferToAccountId == 0) {
        throw Exception("From Account and To Account has to be specified");
      }
      if (transferFromAccountId == transferToAccountId) {
        throw Exception("From Account and To Account cannot be same");
      }
    } else {
      if (categoryId == 0 || accountId == 0) {
        throw Exception("Category and Account has to be specified");
      }
    }
    _checkSplits();

    // Clone or use existing (be careful with mutation if save fails)
    // Here we mutate as per original logic but controller isolates it a bit

    // Always set original fields, even for base currency
    transaction.originalCurrency = selectedCurrency;
    transaction.originalAmount = inputAmount;

    if (selectedCurrency != baseCurrency) {
      transaction.exchangeRate =
          double.tryParse(exchangeRateController.text) ?? 1.0;
    } else {
      transaction.exchangeRate = 1.0;
    }

    // Legacy amount field (still used for display in UI until refreshed)
    transaction.amount = (inputAmount * (transaction.exchangeRate ?? 1.0));

    transaction.date = date;
    transaction.name = nameController.text.trim();

    if (transactionType == TransactionType.TRANSFER) {
      transaction.fromAccountId = transferFromAccountId;
      transaction.toAccountId = transferToAccountId;
      transaction.accountId =
          transferFromAccountId; // Source is the main account
      // Ensure category is TRANSFER
      // We might need to fetch it or let backend handle it, but for UI state:
      // transaction.categoryId = transferCategory (if available)
    } else {
      transaction.categoryId = categoryId;
      transaction.accountId = accountId;
      // Clear transfer fields if switching back
      transaction.fromAccountId = null;
      transaction.toAccountId = null;
    }

    transaction.comments = commentsController.text;
    transaction.transactionType = transactionType;

    transaction.contacts.clear();
    transaction.contacts.addAll(splitList);
    transaction.splits = _buildSplits(transaction.exchangeRate!);

    return transaction;
  }

  Future<void> callSplitPage(BuildContext context) async {
    List<Contact>? result = await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (context) => SelectBackendContactPage(selected: splitList)),
    );
    if (result != null) {
      syncSplits(result);
    }
  }

  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    amountController.removeListener(updateCalculatedAmount);
    exchangeRateController.removeListener(updateCalculatedAmount);

    commentsController.dispose();
    amountController.dispose();
    exchangeRateController.dispose();
    nameController.dispose();
    for (var controller in splitValueControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }
}
