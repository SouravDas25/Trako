import '../config/api_config.dart';
import '../models/transaction.dart' as legacy;
import '../models/account.dart' as legacy_account;
import '../models/category.dart' as legacy_category;
import '../models/contact.dart' as legacy_contact;
import '../models/split.dart' as legacy_split;
import '../services/api_client.dart';
import '../Utils/enums.dart';
import '../Utils/AppLog.dart';

import '../models/transaction_period_summary.dart';
import '../models/transaction_history_entry.dart';

class TransactionRepository {
  final ApiClient _api;

  TransactionRepository({ApiClient? api}) : _api = api ?? ApiClient();

  Future<List<TransactionPeriodSummary>> getMonthlySummaries(int year,
      {List<int>? accountIds, int? categoryId}) async {
    final isSingleAccount = accountIds != null && accountIds.length == 1;
    final path = isSingleAccount
        ? "${ApiConfig.accounts}/${accountIds!.first}/summary/monthly"
        : "${ApiConfig.transactions}/summary/monthly";

    final res = await _api.get<List<dynamic>>(
      path,
      query: {
        'year': year,
        if (!isSingleAccount && accountIds != null && accountIds.isNotEmpty)
          'accountIds': accountIds.join(','),
        if (categoryId != null) 'categoryId': categoryId,
      },
    );
    return res.map((e) => TransactionPeriodSummary.fromJson(e)).toList();
  }

  Future<List<TransactionPeriodSummary>> getYearlySummaries(
      {List<int>? accountIds, int? categoryId}) async {
    final isSingleAccount = accountIds != null && accountIds.length == 1;
    final path = isSingleAccount
        ? "${ApiConfig.accounts}/${accountIds!.first}/summary/yearly"
        : "${ApiConfig.transactions}/summary/yearly";

    final res = await _api.get<List<dynamic>>(
      path,
      query: {
        if (!isSingleAccount && accountIds != null && accountIds.isNotEmpty)
          'accountIds': accountIds.join(','),
        if (categoryId != null) 'categoryId': categoryId,
      },
    );
    return res.map((e) => TransactionPeriodSummary.fromJson(e)).toList();
  }

  Future<List<legacy.Transaction>> getAll({
    int? month,
    int? year,
    DateTime? startDate,
    DateTime? endDate,
    List<int>? accountIds,
    int? categoryId,
    int page = 0,
    int size = 500,
    bool expand = false,
  }) async {
    final now = DateTime.now();
    final isSingleAccount = accountIds != null && accountIds.length == 1;
    final path = isSingleAccount
        ? "${ApiConfig.accounts}/${accountIds!.first}/transactions"
        : ApiConfig.transactions;

    final res = await _api.get<Map<String, dynamic>>(
      path,
      query: {
        if (month != null) 'month': month,
        if (year != null) 'year': year,
        if (startDate != null)
          'startDate': startDate.toIso8601String().split('T').first,
        if (endDate != null)
          'endDate': endDate.toIso8601String().split('T').first,
        'page': page,
        'size': size,
        'expand': expand,
        if (!isSingleAccount && accountIds != null && accountIds.isNotEmpty)
          'accountIds': accountIds.join(','),
        if (categoryId != null) 'categoryId': categoryId,
      },
    );

    final rows = (res['transactions'] as List<dynamic>?) ?? const <dynamic>[];
    return rows.map((e) {
      final row = e as Map<String, dynamic>;
      if (expand) {
        return _toLegacyFromExpanded(row);
      }
      return _toLegacy(row);
    }).toList();
  }

  Future<Map<String, dynamic>> getAllPaginated({
    int? month,
    int? year,
    DateTime? startDate,
    DateTime? endDate,
    List<int>? accountIds,
    int? categoryId,
    int page = 0,
    int size = 500,
    bool expand = false,
  }) async {
    final isSingleAccount = accountIds != null && accountIds.length == 1;
    final path = isSingleAccount
        ? "${ApiConfig.accounts}/${accountIds!.first}/transactions"
        : ApiConfig.transactions;

    final res = await _api.get<Map<String, dynamic>>(
      path,
      query: {
        if (month != null) 'month': month,
        if (year != null) 'year': year,
        if (startDate != null)
          'startDate': startDate.toIso8601String().split('T').first,
        if (endDate != null)
          'endDate': endDate.toIso8601String().split('T').first,
        'page': page,
        'size': size,
        'expand': expand,
        if (!isSingleAccount && accountIds != null && accountIds.isNotEmpty)
          'accountIds': accountIds.join(','),
        if (categoryId != null) 'categoryId': categoryId,
      },
    );

    final rows = (res['transactions'] as List<dynamic>?) ?? const <dynamic>[];
    final transactions = rows.map((e) {
      final row = e as Map<String, dynamic>;
      if (expand) {
        return _toLegacyFromExpanded(row);
      }
      return _toLegacy(row);
    }).toList();

    return {
      'transactions': transactions,
      'hasNext': res['hasNext'] ?? false,
      'hasPrevious': res['hasPrevious'] ?? false,
      'page': res['page'] ?? 0,
      'size': res['size'] ?? size,
      'totalPages': res['totalPages'] ?? 0,
      'totalElements': res['totalElements'] ?? 0,
    };
  }

  Future<void> deleteById(int id) async {
    await _api.delete<void>("${ApiConfig.transactions}/$id");
  }

  /// One page of the change history across all transactions (every create/edit/delete/revert),
  /// optionally filtered to a single [operation] server-side (e.g. `DELETE` for the recycle bin).
  Future<TransactionHistoryPageResult> getAllHistory({
    String? operation,
    int page = 0,
    int size = 30,
  }) async {
    final res = await _api.get<Map<String, dynamic>>(
      "${ApiConfig.transactions}/history",
      query: {
        if (operation != null) 'operation': operation,
        'page': page,
        'size': size,
      },
    );
    return TransactionHistoryPageResult.fromJson(res);
  }

  /// A single transaction's change timeline (create/edit/delete/revert).
  Future<List<TransactionHistoryEntry>> getHistory(int id, {String? operation}) async {
    final res = await _api.get<List<dynamic>>(
      "${ApiConfig.transactions}/$id/history",
      query: {
        if (operation != null) 'operation': operation,
      },
    );
    return res
        .map((e) => TransactionHistoryEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Rolls back to a history snapshot: undoes an edit, or restores a deleted
  /// transaction (both linked sides for a transfer).
  Future<void> revertHistory(int historyId) async {
    await _api.post<dynamic>(
        "${ApiConfig.transactions}/history/$historyId/revert");
  }

  Future<legacy.Transaction> getById(int id) async {
    final res =
        await _api.get<Map<String, dynamic>>("${ApiConfig.transactions}/$id");
    return _toLegacy(res);
  }

  legacy.Transaction _toLegacyFromExpanded(Map<String, dynamic> json) {
    final txJson = (json['transaction'] as Map<String, dynamic>?) ?? json;
    final t = _toLegacy(txJson);

    final catJson = json['category'] as Map<String, dynamic>?;
    if (catJson != null) {
      t.category = _toLegacyCategory(catJson);
    }

    final accJson = json['account'] as Map<String, dynamic>?;
    if (accJson != null) {
      t.account = _toLegacyAccount(accJson);
    }

    final splitRows = (json['splits'] as List<dynamic>?) ?? const <dynamic>[];
    t.splits = splitRows.map((row) {
      final m = row as Map<String, dynamic>;
      final splitJson = (m['split'] as Map<String, dynamic>?) ?? m;
      final s = _toLegacySplit(splitJson);

      final contactJson = m['contact'] as Map<String, dynamic>?;
      if (contactJson != null) {
        final c = legacy_contact.Contact.fromJson(contactJson);
        s.contact = c;

        t.contacts.add(c);
      }
      return s;
    }).toList();

    return t;
  }

  legacy_category.Category _toLegacyCategory(Map<String, dynamic> json) {
    final c = legacy_category.Category();
    c.id = (json['id'] as num?)?.toInt();
    c.name = (json['name'] as String?) ?? '';
    c.categoryType = (json['categoryType'] as String?) ?? 'EXPENSE';
    return c;
  }

  legacy_account.Account _toLegacyAccount(Map<String, dynamic> json) {
    final a = legacy_account.Account();
    a.id = (json['id'] as num?)?.toInt();
    a.name = (json['name'] as String?) ?? '';
    a.currency = (json['currency'] as String?) ?? 'INR';
    return a;
  }

  legacy_split.Split _toLegacySplit(Map<String, dynamic> json) {
    final s = legacy_split.Split();
    s.id = (json['id'] as num?)?.toInt();
    s.transactionId = (json['transactionId'] as num?)?.toInt() ??
        (json['transaction_id'] as num?)?.toInt() ??
        0;
    s.userId =
        int.tryParse((json['userId'] ?? json['user_id'] ?? '0').toString()) ??
            0;
    s.contactId = (json['contactId'] as num?)?.toInt() ??
        (json['contact_id'] as num?)?.toInt();
    s.amount = ((json['amount'] as num?) ?? 0).toDouble();
    s.weight = (json['weight'] as num?)?.toDouble();
    s.totalWeight = (json['totalWeight'] as num?)?.toDouble();
    s.isSettled = (json['isSettled'] ?? json['is_settled'] ?? 0) as int;
    return s;
  }

  Future<legacy.Transaction> create(legacy.Transaction t) async {
    final res = await _api.post<Map<String, dynamic>>(ApiConfig.transactions,
        data: _fromLegacy(t));
    return _toLegacy(res);
  }

  Future<legacy.Transaction> update(int id, legacy.Transaction t) async {
    final res = await _api.put<Map<String, dynamic>>(
        "${ApiConfig.transactions}/$id",
        data: _fromLegacy(t));
    return _toLegacy(res);
  }

  legacy.Transaction _toLegacy(Map<String, dynamic> json) {
    final t = legacy.Transaction();
    t.id = (json['id'] as num?)?.toInt();
    t.name = (json['name'] as String?) ?? '';
    t.comments = (json['comments'] as String?) ?? '';
    t.amount = ((json['amount'] as num?) ?? 0).toDouble();
    // date expected as ISO string
    final dateStr = json['date'] as String?;
    if (dateStr != null) {
      t.date = DateTime.tryParse(dateStr) ?? DateTime.now();
    }
    // Map enums if available
    final tt = json['transactionType'] ?? json['transaction_type'];
    if (tt is int) {
      t.transactionType = tt;
    } else if (tt is num) {
      t.transactionType = tt.toInt();
    } else if (tt is String) {
      t.transactionType = TransactionType.inttify(tt);
    }
    t.accountId =
        ((json['accountId'] ?? json['account_id']) as num?)?.toInt() ?? 0;
    t.categoryId =
        ((json['categoryId'] ?? json['category_id']) as num?)?.toInt() ?? 0;
    t.isCountable = (json['isCountable'] ?? json['is_countable'] ?? 1) as int;

    // Currency fields
    t.originalCurrency = json['originalCurrency'] as String?;
    t.originalAmount = (json['originalAmount'] as num?)?.toDouble();
    t.exchangeRate = (json['exchangeRate'] as num?)?.toDouble();

    // Transfer fields
    t.toAccountId = (json['toAccountId'] as num?)?.toInt();
    t.fromAccountId = (json['fromAccountId'] as num?)?.toInt();
    t.linkedTransactionId = (json['linkedTransactionId'] as num?)?.toInt();

    return t;
  }

  Map<String, dynamic> _fromLegacy(legacy.Transaction t) {
    final payload = {
      'transactionType': t.transactionType,
      'name': t.name,
      'date': t.date.toIso8601String(),
      'accountId': t.accountId,
      'categoryId': t.categoryId,
      'comments': t.comments, // mapped from description/comments
      'originalCurrency': t.originalCurrency,
      'originalAmount': t.originalAmount,
    };

    // Transfer fields
    if (t.toAccountId != null) payload['toAccountId'] = t.toAccountId;
    if (t.fromAccountId != null) payload['fromAccountId'] = t.fromAccountId;
    if (t.linkedTransactionId != null)
      payload['linkedTransactionId'] = t.linkedTransactionId;

    // Always send original currency fields as required by backend
    payload['originalCurrency'] = t.originalCurrency;
    payload['originalAmount'] = t.originalAmount;
    payload['exchangeRate'] = t.exchangeRate;

    // Amount is now computed by DB, but we can send it if needed (backend ignores it for persistence)
    // payload['amount'] = t.amount;

    return payload;
  }

  // Aggregation methods - backend calculates
  Future<Map<String, dynamic>> getSummary(DateTime startDate, DateTime endDate,
      {List<int>? accountIds, int? categoryId}) async {
    final res = await _api.get<Map<String, dynamic>>(
      "${ApiConfig.transactions}/summary",
      query: {
        'startDate': startDate.toIso8601String().split('T').first,
        'endDate': endDate.toIso8601String().split('T').first,
        if (accountIds != null && accountIds.isNotEmpty)
          'accountIds': accountIds.join(','),
        if (categoryId != null) 'categoryId': categoryId,
      },
    );
    return res;
  }

  Future<Map<String, dynamic>> getAccountSummary(
    int accountId,
    DateTime startDate,
    DateTime endDate, {
    bool includeRollover = true,
  }) async {
    final res = await _api.get<Map<String, dynamic>>(
      "${ApiConfig.accounts}/$accountId/summary",
      query: {
        'startDate': startDate.toIso8601String().split('T').first,
        'endDate': endDate.toIso8601String().split('T').first,
        'includeRollover': includeRollover,
      },
    );
    return res;
  }

  Future<double> getTotalIncome(
      String userId, DateTime startDate, DateTime endDate) async {
    final res = await _api.get<double>(
      "${ApiConfig.transactions}/total-income",
      query: {
        'startDate': startDate.toIso8601String().split('T').first,
        'endDate': endDate.toIso8601String().split('T').first,
      },
    );
    return res;
  }

  Future<double> getTotalExpense(
      String userId, DateTime startDate, DateTime endDate) async {
    final res = await _api.get<double>(
      "${ApiConfig.transactions}/total-expense",
      query: {
        'startDate': startDate.toIso8601String().split('T').first,
        'endDate': endDate.toIso8601String().split('T').first,
      },
    );
    return res;
  }
}
