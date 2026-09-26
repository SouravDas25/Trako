import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:tracko/services/api_client.dart';

/// Returns a canned response for every GET/PUT and records what was sent.
class FakeApiClient extends Fake implements ApiClient {
  FakeApiClient(this.response);

  final Map<String, dynamic> response;
  String? lastPath;
  dynamic lastData;

  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? query, CancelToken? cancelToken}) async {
    lastPath = path;
    return response as T;
  }

  @override
  Future<T> put<T>(String path, {dynamic data}) async {
    lastPath = path;
    lastData = data;
    return response as T;
  }
}

Map<String, dynamic> transactionJson({String? comments = 'Dinner with Sam'}) => {
      'id': 42,
      'transactionType': 1,
      'name': 'Restaurant',
      if (comments != null) 'comments': comments,
      'date': '2026-09-20T19:30:00.000+00:00',
      'amount': 55.0,
      'originalCurrency': 'EUR',
      'originalAmount': 55.0,
      'exchangeRate': 1.0,
      'accountId': 1,
      'categoryId': 2,
      'isCountable': 1,
    };

void main() {
  group('TransactionRepository comments mapping', () {
    test('getById reads comments from the response', () async {
      final repo = TransactionRepository(api: FakeApiClient(transactionJson()));

      final t = await repo.getById(42);

      expect(t.comments, 'Dinner with Sam');
    });

    test('getAll reads comments from each row', () async {
      final api = FakeApiClient({
        'transactions': [transactionJson()],
      });
      final repo = TransactionRepository(api: api);

      final rows = await repo.getAll();

      expect(rows.single.comments, 'Dinner with Sam');
    });

    test('getAll with expand reads comments from each row', () async {
      final api = FakeApiClient({
        'transactions': [
          {
            ...transactionJson(),
            'category': {'id': 2, 'name': 'Food', 'categoryType': 'EXPENSE'},
            'account': {'id': 1, 'name': 'Wallet', 'currency': 'EUR'},
            'splits': [],
          },
        ],
      });
      final repo = TransactionRepository(api: api);

      final rows = await repo.getAll(expand: true);

      expect(rows.single.comments, 'Dinner with Sam');
    });

    test('missing or null comments default to empty string', () async {
      final missing = await TransactionRepository(
              api: FakeApiClient(transactionJson(comments: null)))
          .getById(42);
      final explicitNull = await TransactionRepository(
              api: FakeApiClient({...transactionJson(), 'comments': null}))
          .getById(42);

      expect(missing.comments, '');
      expect(explicitNull.comments, '');
    });

    test('editing another field keeps the existing comment on update',
        () async {
      final api = FakeApiClient(transactionJson());
      final repo = TransactionRepository(api: api);

      final t = await repo.getById(42);
      t.name = 'Restaurant (edited)';
      await repo.update(42, t);

      expect(api.lastPath, '/api/transactions/42');
      expect((api.lastData as Map<String, dynamic>)['comments'],
          'Dinner with Sam');
    });
  });
}
