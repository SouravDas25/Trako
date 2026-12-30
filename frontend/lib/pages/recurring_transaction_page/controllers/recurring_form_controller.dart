import 'package:flutter/material.dart';
import 'package:flutter_masked_text2/flutter_masked_text2.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/models/category.dart';
import 'package:tracko/models/recurring_transaction.dart';
import 'package:tracko/models/user.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/repositories/category_repository.dart';
import 'package:tracko/repositories/recurring_transaction_repository.dart';
import 'package:tracko/services/SessionService.dart';

/// What is filled in on the form of a recurring transaction.
class RecurringFormController extends ChangeNotifier {
  /// The one that is edited, or null for a new one.
  final RecurringTransaction? transaction;

  final amountController = MoneyMaskedTextController(
      decimalSeparator: '.', thousandSeparator: ',', initialValue: 0.0);
  final exchangeRateController = TextEditingController(text: '1.0');
  late final nameController =
      TextEditingController(text: transaction?.name ?? '');

  late int transactionType =
      transaction?.transactionType ?? TransactionType.DEBIT;
  late Frequency frequency = transaction?.frequency ?? Frequency.MONTHLY;
  late DateTime startDate = transaction?.startDate ?? DateTime.now();
  late DateTime? endDate = transaction?.endDate;
  late bool isActive = transaction?.isActive ?? true;

  late int? accountId = _idOrNull(transaction?.accountId);
  late int? toAccountId = transaction?.toAccountId;
  late int? categoryId = _idOrNull(transaction?.categoryId);

  String baseCurrency = 'INR';
  String selectedCurrency = 'INR';
  double convertedAmount = 0.0;
  List<String> availableCurrencies = ['INR'];
  Map<String, double> currencyRates = {};

  List<Account> accounts = [];
  List<Category> _categories = [];
  bool isLoading = true;
  bool isSaving = false;
  bool _isDisposed = false;

  RecurringFormController(this.transaction) {
    final currency = _transactionCurrency;
    if (currency != null) {
      selectedCurrency = currency;
      amountController.text =
          (transaction?.originalAmount ?? 0.0).toStringAsFixed(2);
      exchangeRateController.text =
          (transaction?.exchangeRate ?? 1.0).toString();
    } else {
      amountController.text = (transaction?.amount ?? 0.0).toStringAsFixed(2);
    }
    amountController.addListener(_updateConvertedAmount);
    exchangeRateController.addListener(_updateConvertedAmount);
  }

  static int? _idOrNull(int? id) => id == 0 ? null : id;

  String? get _transactionCurrency {
    final currency = transaction?.originalCurrency ?? '';
    return currency.isEmpty ? null : currency;
  }

  /// Loads what can be chosen. Throws if that fails.
  Future<void> load() async {
    try {
      final loadedAccounts = await sl<AccountRepository>().getAllAccounts();
      final loadedCategories = await sl<CategoryRepository>().getAll();
      final user = await sl<SessionService>().fetchMe();
      if (_isDisposed) return;

      accounts = loadedAccounts;
      _categories = loadedCategories;
      _dropHiddenCategory();
      _readCurrencies(user);
      if (accounts.isNotEmpty) accountId ??= accounts.first.id;
      _updateConvertedAmount();
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  void _readCurrencies(User user) {
    baseCurrency = user.baseCurrency.isNotEmpty ? user.baseCurrency : 'INR';
    availableCurrencies = {
      baseCurrency,
      ...user.secondaryCurrencies.map((uc) => uc.currencyCode),
      if (_transactionCurrency != null) _transactionCurrency!,
    }.toList();
    currencyRates = {
      for (final uc in user.secondaryCurrencies)
        uc.currencyCode: uc.exchangeRate
    };
    if (transaction == null) {
      selectedCurrency = baseCurrency;
      exchangeRateController.text = '1.0';
    } else if (_transactionCurrency != null) {
      selectedCurrency = _transactionCurrency!;
    }
  }

  void _updateConvertedAmount() {
    convertedAmount =
        CommonUtil.parseAmount(amountController.text) * (_exchangeRate ?? 0.0);
    notifyListeners();
  }

  /// Null if what is filled in cannot be used.
  double? get _exchangeRate => selectedCurrency == baseCurrency
      ? 1.0
      : CommonUtil.parseRate(exchangeRateController.text);

  void setCurrency(String currency) {
    selectedCurrency = currency;
    if (currency == baseCurrency) {
      exchangeRateController.text = '1.0';
    } else if (currencyRates.containsKey(currency)) {
      exchangeRateController.text = currencyRates[currency].toString();
    }
    _updateConvertedAmount();
  }

  void setTransactionType(int type) {
    transactionType = type;
    if (type == TransactionType.TRANSFER) {
      categoryId = null;
    } else {
      _dropHiddenCategory();
    }
    notifyListeners();
  }

  /// Makes a [change] to one of the fields.
  void update(VoidCallback change) {
    change();
    notifyListeners();
  }

  /// Lets go of a category that is not offered. It would be saved without being
  /// shown. A transfer has one that is never shown.
  void _dropHiddenCategory() {
    if (transactionType == TransactionType.TRANSFER) return;
    if (!filteredCategories.any((c) => c.id == categoryId)) categoryId = null;
  }

  /// The categories that fit the type.
  List<Category> get filteredCategories {
    return _categories.where((c) {
      if (Category.isForTransfers(c.name)) return false;
      if (transactionType == TransactionType.CREDIT) {
        return c.categoryType == 'INCOME';
      }
      if (transactionType == TransactionType.DEBIT) {
        return c.categoryType == 'EXPENSE';
      }
      return true;
    }).toList();
  }

  /// What is still missing before it can be saved, or null.
  String? get problem {
    final isTransfer = transactionType == TransactionType.TRANSFER;
    if (accountId == null) return 'Please select an account';
    if (categoryId == null && !isTransfer) return 'Please select a category';
    if (toAccountId == null && isTransfer) {
      return 'Please select a destination account';
    }
    if (nameController.text.isEmpty) return 'Please enter a description';
    if (_exchangeRate == null) return CommonUtil.rateProblem;
    return null;
  }

  /// Saves what is filled in. Throws if that fails.
  Future<void> save() async {
    update(() => isSaving = true);
    try {
      final rt = _filledIn();
      final repository = sl<RecurringTransactionRepository>();
      if (rt.id != null) {
        await repository.update(rt.id!, rt);
      } else {
        await repository.create(rt);
      }
    } catch (_) {
      update(() => isSaving = false);
      rethrow;
    }
  }

  RecurringTransaction _filledIn() {
    final rt = transaction ?? RecurringTransaction();
    final amount = CommonUtil.parseAmount(amountController.text);
    rt.name = nameController.text;
    // Always set, even for the base currency.
    rt.originalCurrency = selectedCurrency;
    rt.originalAmount = amount;
    rt.exchangeRate = _exchangeRate;
    // Only shown until the list loads again.
    rt.amount = amount * _exchangeRate!;
    rt.transactionType = transactionType;
    rt.frequency = frequency;
    rt.startDate = startDate;
    if (transaction == null) rt.nextRunDate = startDate;
    rt.endDate = endDate;
    rt.isActive = isActive;
    rt.accountId = accountId!;
    rt.categoryId = categoryId ?? 0;
    rt.toAccountId =
        transactionType == TransactionType.TRANSFER ? toAccountId : null;
    return rt;
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    amountController.dispose();
    exchangeRateController.dispose();
    nameController.dispose();
    super.dispose();
  }
}
