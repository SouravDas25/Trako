import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/Utils/ConstantUtil.dart';
import 'package:tracko/Utils/SettingUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/controllers/SplitController.dart';
import 'package:tracko/controllers/UserController.dart';
import 'package:tracko/models/contact.dart' as backend;
import 'package:tracko/models/account.dart';
import 'package:tracko/models/category.dart';
import 'package:tracko/models/split.dart';
import 'package:tracko/models/transaction.dart';
import 'package:tracko/models/paginated_transactions.dart';
import 'package:tracko/models/user.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:tracko/repositories/split_repository.dart';
import 'package:tracko/repositories/contact_repository.dart';
import 'package:tracko/models/transaction_period_summary.dart';
import 'package:tracko/di/di.dart';

import 'CategoryController.dart';

class TransactionController {
  static Future<bool> saveTransaction(Transaction transaction) async {
    final txRepo = sl<TransactionRepository>();

    if (transaction.transactionType == TransactionType.TRANSFER) {
      final fromId = transaction.fromAccountId;
      final toId = transaction.toAccountId;
      if (fromId == null || toId == null) {
        throw Exception(
            "From Account and To Account must be specified for transfer");
      }
      if (fromId == toId) {
        throw Exception("From Account and To Account cannot be same");
      }

      if (transaction.id == null || transaction.id == 0) {
        await txRepo.create(transaction);
      } else {
        await txRepo.update(transaction.id!, transaction);
      }
      return true;
    }

    // Taken now, because the splits may be replaced during the requests.
    final splits = List<Split>.of(transaction.splits);

    // Create or update transaction
    Transaction saved;
    if (transaction.id == null || transaction.id == 0) {
      saved = await txRepo.create(transaction);
    } else {
      saved = await txRepo.update(transaction.id!, transaction);
    }
    transaction.id = saved.id;
    transaction.amount = saved.amount;
    transaction.exchangeRate = saved.exchangeRate;
    transaction.originalAmount = saved.originalAmount;
    transaction.originalCurrency = saved.originalCurrency;

    await _saveSplits(transaction.id, splits);
    return true;
  }

  /// Makes the backend's splits of the transaction [id] the same as [splits].
  static Future<void> _saveSplits(int? id, List<Split> splits) async {
    final splitRepo = sl<SplitRepository>();
    if (id == null || id == 0) return;

    Future<void> create(Split split) async {
      split.transactionId = id;
      split.id = (await splitRepo.create(split)).id;
    }

    final toCreate = List<Split>.of(splits);
    for (final old in await splitRepo.getByTransactionId(id)) {
      if (old.id == null) continue;
      // Whoever has paid back the same amount stays settled.
      final kept = old.isSettled == 1
          ? toCreate.indexWhere((s) =>
              s.contactId == old.contactId &&
              (s.amount - old.amount).abs() < 0.005)
          : -1;
      if (kept >= 0) {
        final split = toCreate.removeAt(kept);
        if (split.weight == old.weight &&
            split.totalWeight == old.totalWeight) {
          continue;
        }
        // Created before the old one is deleted. If that fails, it is still
        // known who has paid back.
        await create(split
          ..isSettled = 1
          ..settledAt = old.settledAt);
      }
      await splitRepo.delete(old.id!);
    }

    for (final split in toCreate) {
      await create(split);
    }
  }

  /// Leaves [transaction] as it is if anything fails to load. It would otherwise
  /// look as if nobody was in the split.
  static Future<Set<backend.Contact>> loadSplits(
      Transaction transaction) async {
    final splitRepo = sl<SplitRepository>();
    final contactRepo = sl<ContactRepository>();
    final txId = transaction.id ?? 0;

    if (txId == 0) {
      transaction.splits = [];
      transaction.contacts = <backend.Contact>{};
      return transaction.contacts;
    }

    final splits = await splitRepo.getByTransactionId(txId);
    final contactsById = {
      for (final c in await contactRepo.listMine())
        if (c.id != null) c.id!: c
    };

    transaction.splits = splits;
    transaction.contacts = <backend.Contact>{};

    for (final s in splits) {
      final cid = s.contactId;
      if (cid == null) continue;
      final c = contactsById[cid];
      if (c == null) continue;
      transaction.contacts.add(c);
    }

    return transaction.contacts;
  }

  static Future<double> getTotalBetween(DateTime begin, DateTime end,
      [int? accountId]) async {
    final txRepo = sl<TransactionRepository>();

    final summary = accountId == null
        ? await txRepo.getSummary(
            begin,
            end,
          )
        : await txRepo.getAccountSummary(
            accountId,
            begin,
            end,
            includeRollover: false,
          );
    return (summary['netTotal'] as num?)?.toDouble() ?? 0.0;
  }

  static Future<double> getPreviousMonthTotal([int? accountId]) async {
    // SELECT SUM(amount) AS amount FROM transactions WHERE transaction_type = 'DEBIT'
    // SELECT SUM(amount) AS amount FROM transactions WHERE transaction_type = 'CREDIT'
    DateTime month = SettingUtil.previousMonth;
    DateTime nextMonth = SettingUtil.currentMonth;
    return await getTotalBetween(month, nextMonth);
  }

  static Future<double> getCurrentMonthTotal([int? accountId]) async {
    // SELECT SUM(amount) AS amount FROM transactions WHERE transaction_type = 'DEBIT'
    // SELECT SUM(amount) AS amount FROM transactions WHERE transaction_type = 'CREDIT'
    DateTime month = SettingUtil.currentMonth;
    DateTime nextMonth = SettingUtil.nextMonth;
    return await getTotalBetween(month, nextMonth);
  }

  static Future<double> getCurrentMonthIncome({List<int>? accountIds}) async {
    final summary = await getSummaryBetween(
      SettingUtil.currentMonth,
      SettingUtil.nextMonth,
      accountIds: accountIds,
    );
    return (summary['totalIncome'] as num?)?.toDouble() ?? 0.0;
  }

  static Future<double> getCurrentMonthExpense({List<int>? accountIds}) async {
    final summary = await getSummaryBetween(
      SettingUtil.currentMonth,
      SettingUtil.nextMonth,
      accountIds: accountIds,
    );
    return (summary['totalExpense'] as num?)?.toDouble() ?? 0.0;
  }

  static Future<Map<String, dynamic>> getSummaryBetween(
    DateTime begin,
    DateTime end, {
    List<int>? accountIds,
    int? categoryId,
  }) async {
    final txRepo = sl<TransactionRepository>();

    if (accountIds != null && accountIds.length == 1 && categoryId == null) {
      return await txRepo.getAccountSummary(
        accountIds.first,
        begin,
        end,
        includeRollover: true,
      );
    }

    return await txRepo.getSummary(begin, end,
        accountIds: accountIds, categoryId: categoryId);
  }

  static Future<int> totalTransactionCount({List<int>? accountIds}) async {
    final txRepo = sl<TransactionRepository>();
    DateTime month = SettingUtil.currentMonth;
    DateTime nextMonth = SettingUtil.nextMonth;

    final summary = await txRepo.getSummary(
      month,
      nextMonth,
      accountIds: accountIds,
    );
    return (summary['transactionCount'] as num?)?.toInt() ?? 0;
  }

  static Future<List<Transaction>> getTransactionsForSelectedMonth(
      {List<int>? accountIds, DateTime? month}) async {
    final txRepo = sl<TransactionRepository>();
    final DateTime start = month ?? SettingUtil.currentMonth;
    final DateTime end = DateTime.utc(start.year, start.month + 1);

    List<Transaction> transactions = await txRepo.getAll(
      startDate: start,
      endDate: end,
      accountIds: accountIds,
      page: 0,
      size: 10000,
      expand: true,
    );

    if (accountIds != null && accountIds.isNotEmpty) {
      final allowed = accountIds.toSet();
      transactions =
          transactions.where((t) => allowed.contains(t.accountId)).toList();
    }

    transactions.sort((a, b) => b.date.compareTo(a.date));

    return transactions;
  }

  static Future<PaginatedTransactions> getTransactionsForSelectedMonthPaginated(
      {List<int>? accountIds,
      DateTime? month,
      int page = 0,
      int size = 20,
      int? categoryId}) async {
    final txRepo = sl<TransactionRepository>();
    final DateTime start = month ?? SettingUtil.currentMonth;

    final response = await txRepo.getAllPaginated(
      month: start.month,
      year: start.year,
      accountIds: accountIds,
      page: page,
      size: size,
      expand: true,
      categoryId: categoryId,
    );

    return PaginatedTransactions(
      transactions: (response['transactions'] as List<dynamic>)
          .map((e) => e as Transaction)
          .toList(),
      hasNext: response['hasNext'],
      hasPrevious: response['hasPrevious'],
      page: response['page'],
      size: response['size'],
      totalPages: response['totalPages'],
      totalElements: response['totalElements'],
    );
  }

  static Future<double> getMonthIncome(DateTime month,
      {List<int>? accountIds}) async {
    final nextMonth = DateTime.utc(month.year, month.month + 1);
    final summary = await getSummaryBetween(
      month,
      nextMonth,
      accountIds: accountIds,
    );
    return (summary['totalIncome'] as num?)?.toDouble() ?? 0.0;
  }

  static Future<double> getMonthExpense(DateTime month,
      {List<int>? accountIds}) async {
    final nextMonth = DateTime.utc(month.year, month.month + 1);
    final summary = await getSummaryBetween(
      month,
      nextMonth,
      accountIds: accountIds,
    );
    return (summary['totalExpense'] as num?)?.toDouble() ?? 0.0;
  }

  static Future<List<TransactionPeriodSummary>> getMonthlySummaries(int year,
      {List<int>? accountIds, int? categoryId}) async {
    final txRepo = sl<TransactionRepository>();
    return await txRepo.getMonthlySummaries(year,
        accountIds: accountIds, categoryId: categoryId);
  }

  static Future<List<TransactionPeriodSummary>> getYearlySummaries(
      {List<int>? accountIds, int? categoryId}) async {
    final txRepo = sl<TransactionRepository>();
    return await txRepo.getYearlySummaries(
        accountIds: accountIds, categoryId: categoryId);
  }

  static _preloadTransactions(Transaction transaction) async {
    // Load category via CategoryController (already migrated to backend)
    transaction.category =
        await CategoryController.findById(transaction.categoryId);
    await loadSplits(transaction);
  }

  static Future<List<Transaction>> getRecentTransaction() async {
    final txRepo = sl<TransactionRepository>();
    DateTime month = SettingUtil.currentMonth;
    List<Transaction> transactions = await txRepo.getAll(
      month: month.month,
      year: month.year,
      page: 0,
      size: 5,
      expand: true,
    );

    return transactions;
  }

  static Future<Transaction> fromJson(dynamic jsonResponse) async {
    bool valid = jsonResponse['valid'];
    if (!valid) return Transaction();
    Transaction transaction = new Transaction();
    transaction.amount = jsonResponse['amounts'][0];
    transaction.comments = jsonResponse['request']['text'];
    transaction.date = DateTime.parse(jsonResponse['request']['date']);
    if (jsonResponse['dates'] != null) {
      transaction.date = DateTime.parse(jsonResponse['dates'][0].toString());
    }
    transaction.transactionType = TransactionType.inttify(jsonResponse['type']);

    transaction.name = "Item";
    transaction.accountId = Account.defaultAccountId();
    if (jsonResponse['entity'] != null && jsonResponse['entity'].length > 0) {
      dynamic entity = jsonResponse['entity'][0];
      transaction.name = entity['name'];
      transaction.category =
          await CategoryController.findOrCreateByName(entity['category']);
      transaction.categoryId = transaction.category?.id ?? 0;
//      transaction.logo = entity['logo'];
    } else {
      transaction.categoryId = 0;
      transaction.category = null;
    }
    transaction.contacts = <backend.Contact>{};
    TransactionController._preloadTransactions(transaction);
//    if (transaction.logo == null && transaction.category != null) {
//      transaction.logo =
//          CommonUtil.categoryName2ImageUrl(transaction.category.name);
//    } else {
//      Category category = await CategoryController.getDefaultCategory();
//      transaction.logo = CommonUtil.categoryName2ImageUrl(category.name);
//    }

    return transaction;
  }

  static Future<Transaction> findById(int id) async {
    final txRepo = sl<TransactionRepository>();
    return await txRepo.getById(id);
  }

  static Future<int> deleteById(int transactionId) async {
    // The backend deletes the splits as well. It restores them from the recycle
    // bin only if they are still there when it deletes the transaction.
    await sl<TransactionRepository>().deleteById(transactionId);
    return transactionId;
  }

  static void clear() async {
    // Backend route doesn't expose bulk delete; perform best-effort by fetching and deleting
    final txRepo = sl<TransactionRepository>();

    final all = await txRepo.getAll(
      page: 0,
      size: 10000,
      expand: false,
    );
    for (final t in all) {
      if (t.id != null) {
        await txRepo.deleteById(t.id!);
      }
    }
  }
}
