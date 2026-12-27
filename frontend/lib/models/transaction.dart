
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/models/category.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/models/split.dart';

class Transaction {
  int? id;
  int transactionType = TransactionType.DEBIT;
  String name = '';
  String comments = '';
  DateTime date = DateTime.now();
  double amount = 0.0;
  int accountId = 0;
  int categoryId = 0;
  int isCountable = 1; // read-only, set by backend
  // Transfer Support
  int? toAccountId;
  int? fromAccountId;
  int? linkedTransactionId;

  List<Split> splits = [];
  Set<Contact> contacts = {};
  Category? category;
  Account? account;

  // Currency Support
  String? originalCurrency;
  double? originalAmount;
  double? exchangeRate;

  // Helpers
  bool get isTransfer =>
      transactionType == TransactionType.TRANSFER ||
      toAccountId != null ||
      linkedTransactionId != null;
  bool get isTransferDebit =>
      isTransfer &&
      (transactionType == TransactionType.DEBIT ||
          transactionType == TransactionType.TRANSFER);
  bool get isTransferCredit =>
      isTransfer && transactionType == TransactionType.CREDIT;

  Transaction();

  Transaction.make(this.id, this.name, this.comments, this.date, this.amount,
      this.accountId, this.categoryId);

  @override
  String toString() {
    return 'Transaction{id: $id, transactionType: ${TransactionType.stringify(transactionType)}, name: $name, comments: $comments, date: $date, amount: $amount, accountId: $accountId, categoryId: $categoryId, category: ${category.toString()}, originalCurrency: $originalCurrency, originalAmount: $originalAmount, exchangeRate: $exchangeRate}';
  }

  Transaction.defaultObject() {
    transactionType = TransactionType.DEBIT;
    comments = "";
    amount = 0.0;
    date = DateTime.now();
    name = "";
    accountId = 0;
    categoryId = 0;
  }
}
