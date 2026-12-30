import 'package:flutter/material.dart';
import 'package:flutter_masked_text2/flutter_masked_text2.dart';
import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/component/select_backend_contact.dart';
import 'package:tracko/controllers/AccountController.dart';
import 'package:tracko/controllers/CategoryController.dart';
import 'package:tracko/controllers/TransactionController.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/models/category.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/models/transaction.dart';
import 'package:tracko/pages/smart_add_item/controllers/split_editor.dart';
import 'package:tracko/repositories/contact_repository.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/Utils/CommonUtil.dart';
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

  /// Who pays what.
  late final SplitEditor split = SplitEditor(amountController)
    ..addListener(notifyListeners);

  List<Category> categories = [];
  List<Account> accounts = [];
  List<Contact> myContacts = [];

  /// Who can be added to the split with one tap.
  List<Contact> get frequentSplitters =>
      myContacts.where((c) => !split.people.contains(c)).toList();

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

    split.read(transaction);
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
    split.read(transaction);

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

  void updateCalculatedAmount() {
    if (selectedCurrency != baseCurrency) {
      double amt = CommonUtil.parseAmount(amountController.text);
      double rate = CommonUtil.parseRate(exchangeRateController.text) ?? 0.0;
      convertedAmount = amt * rate;
    } else {
      convertedAmount = CommonUtil.parseAmount(amountController.text);
    }
    split.onTotalChanged();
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
      split.clear();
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

  Transaction prepareTransactionForSave() {
    double inputAmount = CommonUtil.parseAmount(amountController.text);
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
    split.check();
    final exchangeRate = selectedCurrency == baseCurrency
        ? 1.0
        : CommonUtil.parseRate(exchangeRateController.text);
    if (exchangeRate == null) throw Exception(CommonUtil.rateProblem);

    // Clone or use existing (be careful with mutation if save fails)
    // Here we mutate as per original logic but controller isolates it a bit

    // Always set original fields, even for base currency
    transaction.originalCurrency = selectedCurrency;
    transaction.originalAmount = inputAmount;

    transaction.exchangeRate = exchangeRate;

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
    transaction.contacts.addAll(split.people);
    transaction.splits = split.build(transaction.exchangeRate!);

    return transaction;
  }

  Future<void> callSplitPage(BuildContext context) async {
    List<Contact>? result = await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (context) => SelectBackendContactPage(selected: split.people)),
    );
    if (result != null) {
      split.sync(result);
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
    split.dispose();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }
}
