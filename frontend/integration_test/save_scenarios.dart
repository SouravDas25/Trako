import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/TransactionTile.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/models/recurring_transaction.dart';
import 'package:tracko/models/split.dart';
import 'package:tracko/models/transaction.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/repositories/category_repository.dart';
import 'package:tracko/repositories/recurring_transaction_repository.dart';
import 'package:tracko/repositories/split_repository.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:tracko/services/auth_service.dart';

import 'app_test.dart';

final Finder _homeFinder = find.byKey(const Key('home_scaffold'));
final Finder _loginFinder = find.byKey(const Key('login_submit'));
final Finder _rateField = find.widgetWithText(TextField, '80.5');
final Finder _rateProblem = find.textContaining('exchange rate has to be');

Future<int> _accountId() async =>
    (await sl<AccountRepository>().getAllAccounts())
        .firstWhere((a) => a.name == 'Cash')
        .id!;

Future<int> _categoryId() async => (await sl<CategoryRepository>().getAll())
    .firstWhere((c) => c.name == 'FOOD')
    .id!;

Future<void> _logIn() =>
    sl<AuthService>().signInBasic(username: seedEmail, password: seedPassword);

/// Saves an expense of 10 USD at a rate of 80.5 through the API.
Future<Transaction> _createDollarExpense() async {
  await _logIn();
  return sl<TransactionRepository>().create(Transaction.defaultObject()
    ..transactionType = TransactionType.DEBIT
    ..name = 'E2E Dollars ${DateTime.now().microsecondsSinceEpoch}'
    ..accountId = await _accountId()
    ..categoryId = await _categoryId()
    ..originalCurrency = 'USD'
    ..originalAmount = 10
    ..exchangeRate = 80.5);
}

Future<double?> _savedRate(int id) async =>
    (await sl<TransactionRepository>().getById(id)).exchangeRate;

/// Opens the expense, types [rate] as its exchange rate, and presses Save.
Future<void> _saveWithRate(
    WidgetTester tester, Transaction expense, String rate) async {
  final tile = find.widgetWithText(TransactionTile, expense.name);
  await waitFor(tester, tile);
  await tester.tap(tile);
  await waitFor(tester, _rateField, timeout: const Duration(seconds: 10));
  // The form loads the transaction again after it opens.
  await pumpFor(tester, const Duration(seconds: 2));
  await tester.enterText(_rateField, rate);
  await tester.pump();
  await tester.tap(find.byKey(const Key('add_save_button')));
}

/// What is entered is saved, or refused with a message.
void saveScenarios() {
  group('An exchange rate', () {
    testWidgets('with a comma is saved as it is', (WidgetTester tester) async {
      useTallViewport(tester);
      await setupDI();
      final expense = await _createDollarExpense();
      await bootToHome(tester);

      await _saveWithRate(tester, expense, '109,78');
      await waitFor(tester, _homeFinder);
      await pumpFor(tester, const Duration(seconds: 1));

      expect(await _savedRate(expense.id!), 109.78);
    });

    for (final rate in ['', '1.2.3', '0']) {
      testWidgets('of "$rate" is refused', (WidgetTester tester) async {
        useTallViewport(tester);
        await setupDI();
        final expense = await _createDollarExpense();
        await bootToHome(tester);

        await _saveWithRate(tester, expense, rate);
        await waitFor(tester, _rateProblem,
            timeout: const Duration(seconds: 5));
        // Lets the message close, so that it does not outlive the test.
        await pumpFor(tester, const Duration(seconds: 5));

        expect(await _savedRate(expense.id!), 80.5);
      });
    }

    testWidgets('of a recurring transaction is refused, too',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await setupDI();
      await _logIn();
      final repository = sl<RecurringTransactionRepository>();
      final start = DateTime.now().add(const Duration(days: 10));
      final recurring = await repository.create(RecurringTransaction()
        ..transactionType = TransactionType.DEBIT
        ..name = 'E2E Recurring ${DateTime.now().microsecondsSinceEpoch}'
        ..accountId = await _accountId()
        ..categoryId = await _categoryId()
        ..startDate = start
        ..nextRunDate = start
        ..originalCurrency = 'USD'
        ..originalAmount = 10
        ..exchangeRate = 80.5);
      addTearDown(() => repository.delete(recurring.id!));
      await bootToHome(tester);

      await tester.tap(find.byTooltip('Settings'));
      final entry = find.text('Recurring Transactions');
      await waitFor(tester, entry);
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(entry);
      await waitFor(tester, find.text(recurring.name));
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(find.text(recurring.name));
      await waitFor(tester, _rateField, timeout: const Duration(seconds: 10));
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.enterText(_rateField, '1.2.3');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));

      await waitFor(tester, _rateProblem, timeout: const Duration(seconds: 5));
      await pumpFor(tester, const Duration(seconds: 5));
      expect((await repository.getById(recurring.id!)).exchangeRate, 80.5);
    });
  });

  group('A refused request', () {
    /// The backend answers 401 for a split of an expense that is gone.
    Future<int?> saveSplitOfMissingExpense() async {
      try {
        await sl<SplitRepository>().create(Split()
          ..transactionId = 99999999
          ..amount = 1);
        return null;
      } on DioException catch (e) {
        return e.response?.statusCode;
      }
    }

    testWidgets('does not sign the user out', (WidgetTester tester) async {
      await bootToHome(tester);

      expect(await saveSplitOfMissingExpense(), 401);
      await pumpFor(tester, const Duration(seconds: 2));

      expect(_homeFinder, findsOneWidget);
      expect(await sl<AccountRepository>().getAllAccounts(), isNotEmpty);
    });

    testWidgets('signs the user out if the login is not valid any more',
        (WidgetTester tester) async {
      await bootToHome(tester);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('jwt_token', 'invalid');

      expect(await saveSplitOfMissingExpense(), 401);

      await waitFor(tester, _loginFinder);
    });
  });
}
