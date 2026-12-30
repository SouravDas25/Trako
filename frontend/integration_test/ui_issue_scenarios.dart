import 'dart:async';
import 'dart:math';

import 'package:another_flushbar/flushbar.dart';
import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/TransactionTile.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/component/app_dropdown.dart';
import 'package:tracko/component/transaction_list_widget.dart';
import 'package:tracko/config/api_config.dart';
import 'package:tracko/controllers/TransactionController.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/main.dart' as app;
import 'package:tracko/models/account.dart';
import 'package:tracko/models/budget_allocation_request.dart';
import 'package:tracko/models/category.dart';
import 'package:tracko/models/recurring_transaction.dart';
import 'package:tracko/models/transaction.dart';
import 'package:tracko/pages/account_page/accounts_overview_page.dart';
import 'package:tracko/pages/analytics_page/components/series_legend.dart';
import 'package:tracko/pages/budget_page/budget_page.dart';
import 'package:tracko/pages/budget_page/widgets/budget_category_tile.dart';
import 'package:tracko/pages/search_page/search_hit_tile.dart';
import 'package:tracko/pages/search_page/search_page.dart';
import 'package:tracko/pages/smart_add_item/components/transaction_type_selector.dart';
import 'package:tracko/pages/stats_page/category_transactions_page.dart';
import 'package:tracko/pages/stats_page/components/stats_category_list.dart';
import 'package:tracko/pages/transaction_list_page/daily_transaction_view.dart';
import 'package:tracko/pages/transaction_list_page/monthly_summary_view.dart';
import 'package:tracko/pages/transaction_list_page/yearly_summary_view.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/repositories/category_repository.dart';
import 'package:tracko/repositories/recurring_transaction_repository.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/services/api_client.dart';
import 'package:tracko/services/auth_service.dart';
import 'package:tracko/services/budget_service.dart';

import 'app_test.dart';

/// Nothing listens here, so a request sent to it fails like one to a server
/// that is down.
const String _deadServer = 'http://localhost:8099';

bool _nothing(RequestOptions request) => false;

/// Picks the requests that must not reach the backend.
bool Function(RequestOptions request) _unreachable = _nothing;

final Finder _homeFinder = find.byKey(const Key('home_scaffold'));
final Finder _retryFinder = find.text('Retry');

Finder _tile(String description) =>
    find.widgetWithText(TransactionTile, description);

Future<void> _waitUntil(
  WidgetTester tester,
  Future<bool> Function() condition,
  String Function() problem, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(timeout);
  while (!await condition()) {
    if (DateTime.now().isAfter(end)) throw TestFailure(problem());
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Saves an expense through the API, before the app opens.
Future<String> _createExpense(double amount,
        {String category = 'FOOD'}) async =>
    (await _createExpenses(1, amount, categoryName: category)).single;

/// Saves [count] expenses through the API, oldest first.
Future<List<String>> _createExpenses(int count, double amount,
    {String categoryName = 'FOOD'}) async {
  await sl<AuthService>()
      .signInBasic(username: seedEmail, password: seedPassword);
  final account = (await sl<AccountRepository>().getAllAccounts())
      .firstWhere((a) => a.name == 'Cash');
  final category = await _categoryNamed(categoryName);
  final prefix = 'E2E Expense ${DateTime.now().microsecondsSinceEpoch}';
  final descriptions = <String>[];
  for (var i = 0; i < count; i++) {
    final description = count == 1 ? prefix : '$prefix no. $i.';
    await sl<TransactionRepository>().create(Transaction.defaultObject()
      ..transactionType = TransactionType.DEBIT
      ..name = description
      ..accountId = account.id!
      ..categoryId = category.id!
      ..originalCurrency = account.currency
      ..originalAmount = amount
      ..exchangeRate = 1);
    descriptions.add(description);
  }
  return descriptions;
}

Future<Category> _categoryNamed(String name) async =>
    (await sl<CategoryRepository>().getAll()).firstWhere((c) => c.name == name);

/// What the backend has under [description] this month.
Future<Transaction> _savedTransaction(String description) async {
  final now = DateTime.now();
  final all = await sl<TransactionRepository>()
      .getAll(month: now.month, year: now.year);
  return all.singleWhere((t) => t.name == description);
}

/// Makes the internal category for transfers one for [type]. The backend creates
/// it for expenses, but the test user starts with one for incomes.
Future<void> _setTransferCategoryType(String type) async {
  await sl<AuthService>()
      .signInBasic(username: seedEmail, password: seedPassword);
  final category = await _categoryNamed('TRANSFER');
  await sl<CategoryRepository>()
      .update(category.id!, category.name, categoryType: type);
}

final Finder _categoryPicker = find.byKey(const Key('add_category_picker'));

/// Makes the transaction in the open form an Expense, an Income or a Transfer.
Future<void> _chooseKind(WidgetTester tester, String kind) async {
  await tester.tap(find.descendant(
      of: find.byType(TransactionTypeSelector), matching: find.text(kind)));
  await tester.pump();
}

/// The categories that the open form offers for a transaction of [kind].
Future<List<String>> _offeredCategories(
    WidgetTester tester, String kind) async {
  await _chooseKind(tester, kind);
  return _optionsOf(tester, _categoryPicker);
}

/// What can be chosen in the sheet that [picker] opens.
Future<List<String>> _optionsOf(WidgetTester tester, Finder picker) async {
  await tester.tap(picker);
  final options = find.descendant(
      of: find.byType(BottomSheet), matching: find.byType(ListTile));
  await waitFor(tester, options);
  await pumpFor(tester, const Duration(milliseconds: 700));
  final names = tester
      .widgetList<ListTile>(options)
      .map((option) => (option.title! as Text).data!)
      .toList();
  await tester.tapAt(const Offset(5, 5));
  await pumpFor(tester, const Duration(milliseconds: 400));
  return names;
}

/// Waits until the form for a transaction has loaded.
Future<void> _waitForForm(WidgetTester tester) async {
  final save = find.byKey(const Key('add_save_button'));
  await waitFor(tester, save);
  await _waitUntil(
      tester,
      () async => tester.widget<ElevatedButton>(save).onPressed != null,
      () => 'The form does not load');
  await pumpFor(tester, const Duration(milliseconds: 500));
}

/// Expects the open form to have no category and to ask for one, and saves it
/// with FOOD.
Future<void> _saveAfterPickingFood(WidgetTester tester) async {
  expect(find.descendant(of: _categoryPicker, matching: find.text('TRANSFER')),
      findsNothing);
  final save = find.byKey(const Key('add_save_button'));
  await tester.tap(save);
  await waitFor(tester, find.text('Category and Account has to be specified'));
  // Lets the message close.
  await pumpFor(tester, const Duration(seconds: 5));

  await selectFromPicker(tester, const Key('add_category_picker'), 'FOOD');
  await tester.tap(save);
  await _waitUntil(tester, () async => save.evaluate().isEmpty,
      () => 'The form is still open');
}

Future<void> _openRecurringTransactions(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  final entry = find.text('Recurring Transactions');
  await waitFor(tester, entry);
  await pumpFor(tester, const Duration(milliseconds: 500));
  await tester.tap(entry);
  await waitFor(tester, find.byType(FloatingActionButton));
  await pumpFor(tester, const Duration(milliseconds: 500));
}

/// Saves a recurring transaction of [type] in the category for transfers, and
/// deletes it after the test. It is not due yet.
Future<int> _createRecurring(int type) async {
  final repo = sl<RecurringTransactionRepository>();
  final account = (await sl<AccountRepository>().getAllAccounts())
      .firstWhere((a) => a.name == 'Cash');
  final start = DateTime.now().add(const Duration(days: 10));
  final recurring = await repo.create(RecurringTransaction()
    ..transactionType = type
    ..name = 'E2E Recurring ${DateTime.now().microsecondsSinceEpoch}'
    ..accountId = account.id!
    ..toAccountId = type == TransactionType.TRANSFER ? account.id : null
    ..categoryId = (await _categoryNamed('TRANSFER')).id!
    ..startDate = start
    ..nextRunDate = start
    ..originalCurrency = account.currency
    ..originalAmount = 10
    ..exchangeRate = 1);
  addTearDown(() => repo.delete(recurring.id!));
  return recurring.id!;
}

/// Opens the form of a recurring transaction, and returns its Save button.
Future<Finder> _openRecurring(WidgetTester tester, int id) async {
  final name = (await sl<RecurringTransactionRepository>().getById(id)).name;
  await _openRecurringTransactions(tester);
  await waitFor(tester, find.text(name));
  await tester.tap(find.text(name));
  final save = find.widgetWithText(ElevatedButton, 'Save');
  await waitFor(tester, save);
  await pumpFor(tester, const Duration(milliseconds: 500));
  return save;
}

final Finder _homeList = find.descendant(
    of: find.byType(DailyTransactionView), matching: find.byType(Scrollable));

final Finder _searchList = find.descendant(
    of: find.byType(SearchPage), matching: find.byType(ListView));

Finder _searchTile(String description) => find.byWidgetPredicate(
    (w) => w is SearchHitTile && w.hit.transaction.name == description,
    description: 'a search result "$description"');

double _scrollOffset(WidgetTester tester, Finder list) =>
    tester.state<ScrollableState>(list).position.pixels;

/// How many transactions the list of Home, or of Search, has loaded.
int _loadedCount(WidgetTester tester, {required bool inSearch}) {
  if (inSearch) {
    if (_searchList.evaluate().isEmpty) return 0;
    final list = tester.widget<ListView>(_searchList);
    return list.childrenDelegate.estimatedChildCount ?? 0;
  }
  final list = find.byType(TransactionListWidget);
  if (list.evaluate().isEmpty) return 0;
  return tester.widget<TransactionListWidget>(list).transactions.length;
}

/// Opens Home, scrolls to a transaction on the third page of the list, does
/// [action] with it, and checks that the list has not moved.
///
/// With [inSearch], uses the results of a search instead of Home's list.
/// With [deletes], the next transaction has to take the place of that one.
Future<void> _expectListStaysAfter(
  WidgetTester tester,
  Future<void> Function(String description) action, {
  bool deletes = false,
  bool inSearch = false,
}) async {
  // Low enough that 20 transactions, one page, do not fit.
  tester.view.physicalSize = const Size(800, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final descriptions = await _createExpenses(50, 10);
  // The newest comes first, so this is number 45 in the list.
  final tile = inSearch ? _searchTile : _tile;
  final target = tile(descriptions[5]);
  await bootToHome(tester);
  if (inSearch) {
    await tester.tap(find.byTooltip('Search'));
    final field = find.widgetWithText(TextField, 'Search transactions...');
    await waitFor(tester, field);
    await pumpFor(tester, const Duration(milliseconds: 500));
    // The number that only these transactions have in their description.
    await tester.enterText(field, descriptions[5].split(' ')[2]);
  }
  await waitFor(tester, tile(descriptions.last));
  final list = inSearch
      ? find.descendant(of: _searchList, matching: find.byType(Scrollable))
      : _homeList.first;

  final end = DateTime.now().add(const Duration(seconds: 40));
  while (target.hitTestable().evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) {
      throw TestFailure('Scrolling does not reach the third page; '
          '${_loadedCount(tester, inSearch: inSearch)} transactions are loaded');
    }
    await tester.drag(list, const Offset(0, -300));
    await pumpFor(tester, const Duration(milliseconds: 300));
  }
  // Lets the scrolling and any loading end.
  await pumpFor(tester, const Duration(seconds: 2));
  expect(target.hitTestable(), findsOneWidget);
  final offset = _scrollOffset(tester, list);
  final loaded = _loadedCount(tester, inSearch: inSearch);
  expect(loaded, greaterThan(40));

  await action(descriptions[5]);
  // Lets the list reload, and any message close.
  await pumpFor(tester, const Duration(seconds: 5));

  final result = 'Before: offset $offset, $loaded loaded. '
      'After: offset ${_scrollOffset(tester, list)}, '
      '${_loadedCount(tester, inSearch: inSearch)} loaded.';
  debugPrint('List position. $result');
  if (deletes) expect(target, findsNothing);
  final expected = deletes ? tile(descriptions[4]) : target;
  expect(expected.hitTestable(), findsOneWidget,
      reason: 'The transaction is no longer on screen. $result');
  expect(_scrollOffset(tester, list), moreOrLessEquals(offset, epsilon: 5),
      reason: result);
}

/// Opens the transaction at [tile], and leaves its form with [leave].
Future<void> _openAndLeave(
    WidgetTester tester, Finder tile, Future<void> Function() leave) async {
  await tester.tap(tile);
  final form = find.byKey(const Key('add_amount_field'));
  await waitFor(tester, form);
  // The form loads the transaction again after it opens.
  await pumpFor(tester, const Duration(seconds: 2));
  await leave();
  await _waitUntil(tester, () async => form.evaluate().isEmpty,
      () => 'The form is still open');
}

/// Opens the transaction at [tile], changes its amount to 20, and saves it.
Future<void> _changeAmountTo20(WidgetTester tester, Finder tile) =>
    _openAndLeave(tester, tile, () async {
      // The field reads the last two digits as decimals: 20.00.
      await tester.enterText(find.byKey(const Key('add_amount_field')), '2000');
      await tester.pump();
      await tester.tap(find.byKey(const Key('add_save_button')));
    });

/// The Expense figure on Home's balance card.
double? _shownExpense(WidgetTester tester) {
  final label = find.descendant(
      of: find.byType(DailyTransactionView), matching: find.text('Expense'));
  if (label.evaluate().isEmpty) return null;
  final amount = find.descendant(
    of: find.ancestor(of: label, matching: find.byType(Column)).first,
    matching: find.byType(AmountText),
  );
  return tester.widget<AmountText>(amount).amount;
}

Future<void> _expectExpenseMatchesApi(WidgetTester tester) async {
  final expected = await TransactionController.getCurrentMonthExpense();
  await _waitUntil(
    tester,
    () async => _shownExpense(tester) == expected,
    () => 'The balance card shows an expense of ${_shownExpense(tester)}, '
        'but the API says $expected',
  );
}

/// Presses the button at [finder] and returns the list that collects what the
/// app then fails to catch. Such an error would otherwise end the test while its
/// steps still run, which breaks the tests after it.
///
/// Calls the button's own callback, because the test binding runs every tap in a
/// zone of its own, where the error cannot be caught.
List<Object> _pressCollectingErrors(WidgetTester tester, Finder finder) {
  expect(finder.hitTestable(), findsOneWidget);
  final onPressed = tester.widget<TextButton>(finder).onPressed;
  final errors = <Object>[];
  runZonedGuarded(
      () => onPressed?.call(), (error, stack) => errors.add(error));
  return errors;
}

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(NavigationDestination, label));
  await pumpFor(tester, const Duration(milliseconds: 500));
}

/// Makes the open page as narrow as a phone. A row that does not fit then fails
/// the test by itself.
Future<void> _usePhoneWidth(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 780);
  await pumpFor(tester, const Duration(milliseconds: 500));
}

Future<void> _openDeleteDialog(WidgetTester tester, String description) async {
  await waitFor(tester, _tile(description));
  await tester.drag(_tile(description), const Offset(-500, 0));
  await pumpFor(tester, const Duration(milliseconds: 600));
  await tester.tap(find.text('Delete'));
  await waitFor(tester, find.byType(AlertDialog));
  await pumpFor(tester, const Duration(milliseconds: 300));
}

/// Texts inside [area] that are smaller than [minimum].
List<String> _textsSmallerThan(double minimum, Finder area) {
  final tooSmall = <String>{};
  void check(InlineSpan span, double inherited) {
    if (span is! TextSpan) return;
    // Icons are drawn as text too.
    if (span.style?.fontFamily?.contains('MaterialIcons') ?? false) return;
    final size = span.style?.fontSize ?? inherited;
    if ((span.text ?? '').trim().isNotEmpty && size < minimum) {
      tooSmall.add('"${span.text}" ($size)');
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      check(child, size);
    }
  }

  final texts = find.descendant(of: area, matching: find.byType(RichText));
  for (final element in texts.evaluate()) {
    check((element.widget as RichText).text, 14);
  }
  return tooSmall.toList();
}

/// The WCAG contrast ratio. Text needs at least 4.5 to be easy to read.
double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return (max(first, second) + 0.05) / (min(first, second) + 0.05);
}

Future<void> _bootToLogin(WidgetTester tester) async {
  await sl<SessionService>().logout();
  app.main();
  await waitFor(tester, find.byKey(const Key('login_submit')));
}

/// One test per UI problem that the app once had.
void uiIssueScenarios() {
  group('Fixed UI issues', () {
    setUpAll(() async {
      await setupDI();
      sl<ApiClient>().dio.interceptors.insert(
        0,
        InterceptorsWrapper(onRequest: (request, handler) {
          if (_unreachable(request)) request.baseUrl = _deadServer;
          handler.next(request);
        }),
      );
    });

    tearDown(() => _unreachable = _nothing);

    group('the balance card follows', () {
      testWidgets('an added transaction', (WidgetTester tester) async {
        useTallViewport(tester);
        await bootToHome(tester);
        await _expectExpenseMatchesApi(tester);

        await addTransactionFromHome(tester);
        await _expectExpenseMatchesApi(tester);
      });

      testWidgets('an edited transaction', (WidgetTester tester) async {
        useTallViewport(tester);
        final description = await _createExpense(1200);
        await bootToHome(tester);
        await waitFor(tester, _tile(description));
        await _expectExpenseMatchesApi(tester);
        final before = await TransactionController.getCurrentMonthExpense();

        await tester.tap(_tile(description));
        await waitFor(tester, find.byKey(const Key('add_amount_field')));
        // The form loads the transaction again after it opens.
        await pumpFor(tester, const Duration(seconds: 2));
        // The field reads the last two digits as decimals: 1500.00.
        await tester.enterText(
            find.byKey(const Key('add_amount_field')), '150000');
        await tester.pump();
        await tester.tap(find.byKey(const Key('add_save_button')));
        await waitFor(tester, _homeFinder);

        expect(await TransactionController.getCurrentMonthExpense(),
            before + 300);
        await _expectExpenseMatchesApi(tester);
      });
    });

    testWidgets('a transaction added from an account is listed there',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await bootToHome(tester);
      await _openTab(tester, 'Accounts');
      await waitFor(tester, find.text('Cash'));
      await tester.tap(find.text('Cash'));
      final addButton = find.byType(FloatingActionButton);
      await waitFor(tester, addButton);
      await waitFor(tester, find.byType(TransactionListWidget));
      await pumpFor(tester, const Duration(milliseconds: 500));

      final description =
          await submitTransactionFromHome(tester, addButton: addButton);
      await waitFor(tester, _tile(description));
      await _expectExpenseMatchesApi(tester);
    });

    testWidgets('a deleted transaction leaves the list and the balance card',
        (WidgetTester tester) async {
      useTallViewport(tester);
      final description = await _createExpense(700);
      await bootToHome(tester);
      await waitFor(tester, _tile(description));
      await _expectExpenseMatchesApi(tester);

      await _openDeleteDialog(tester, description);
      final errors = _pressCollectingErrors(
          tester, find.widgetWithText(TextButton, 'Yes'));

      final now = DateTime.now();
      await _waitUntil(
        tester,
        () async => (await sl<TransactionRepository>()
                .getAll(month: now.month, year: now.year))
            .every((t) => t.name != description),
        () => 'The backend still has the transaction',
      );
      await _waitUntil(
        tester,
        () async => _tile(description).evaluate().isEmpty,
        () => 'The transaction is deleted, but Home still lists it. '
            'Errors in the app: ${errors.map((e) => e is DioException ? '${e.requestOptions.method} ${e.requestOptions.path} -> ${e.response?.statusCode}' : e)}',
      );
      await _expectExpenseMatchesApi(tester);
      expect(errors, isEmpty);
    });

    group('a failed load offers a retry', () {
      testWidgets('for transactions', (WidgetTester tester) async {
        useTallViewport(tester);
        final description = await _createExpense(100);
        _unreachable = (request) =>
            request.method == 'GET' && request.path == ApiConfig.transactions;
        await bootToHome(tester);
        await waitFor(tester, _retryFinder,
            timeout: const Duration(seconds: 10));

        _unreachable = _nothing;
        await tester.tap(_retryFinder);
        await waitFor(tester, _tile(description));
      });

      testWidgets('for accounts', (WidgetTester tester) async {
        useTallViewport(tester);
        await bootToHome(tester);
        _unreachable = (request) => request.path == ApiConfig.accounts;
        await _openTab(tester, 'Accounts');
        await waitFor(tester, _retryFinder,
            timeout: const Duration(seconds: 10));

        _unreachable = _nothing;
        await tester.tap(_retryFinder);
        await waitFor(tester, find.text('Cash'));
      });

      testWidgets('and unknown balances are not shown as zero',
          (WidgetTester tester) async {
        useTallViewport(tester);
        await _createExpense(100);
        await bootToHome(tester);
        final balances = await sl<AccountRepository>().getAccountBalances();
        expect(balances.values, isNot(contains(0)));

        _unreachable = (request) => request.path == ApiConfig.accountBalances;
        await _openTab(tester, 'Accounts');
        await waitFor(tester, find.text('Cash'));
        final zeros = find.descendant(
          of: find.byType(AccountsOverviewPage),
          matching: find
              .byWidgetPredicate((w) => w is AmountText && w.amount == 0),
        );
        expect(zeros, findsNothing);
      });
    });

    testWidgets('a failed save does not show the technical error',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await bootToHome(tester);
      _unreachable = (request) =>
          request.method == 'POST' && request.path == ApiConfig.transactions;
      await submitTransactionFromHome(tester);

      final message = find.byWidgetPredicate(
          (w) => w is Flushbar || w is SnackBar,
          description: 'an error message');
      await waitFor(tester, message);
      final technical = find
          .descendant(of: message, matching: find.textContaining('Exception'))
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .toList();
      // Lets the message close, so that it does not outlive the test.
      await pumpFor(tester, const Duration(seconds: 5));
      expect(technical, isEmpty);
    });

    group('no text is smaller than 12', () {
      testWidgets('on Home', (WidgetTester tester) async {
        useTallViewport(tester);
        final description = await _createExpense(100);
        await bootToHome(tester);
        await waitFor(tester, _tile(description));
        expect(_textsSmallerThan(12, find.byType(DailyTransactionView)),
            isEmpty);
      });

      testWidgets('on Budget', (WidgetTester tester) async {
        useTallViewport(tester);
        await bootToHome(tester);
        await _openTab(tester, 'Budget');
        await waitFor(tester, find.byType(BudgetCategoryTile));
        expect(_textsSmallerThan(12, find.byType(BudgetPage)), isEmpty);
      });
    });

    testWidgets('the delete question has no typo',
        (WidgetTester tester) async {
      useTallViewport(tester);
      final description = await _createExpense(100);
      await bootToHome(tester);
      await _openDeleteDialog(tester, description);
      expect(find.textContaining('Are you sure you want to delete'),
          findsOneWidget);
    });

    testWidgets('Reset Data needs more than one tap to confirm',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await bootToHome(tester);
      // Never reaches the backend: the other tests need this user's data.
      var resetSent = false;
      _unreachable = (request) {
        final isReset = request.method == 'DELETE' &&
            request.path.startsWith(ApiConfig.users);
        resetSent = resetSent || isReset;
        return isReset;
      };

      await tester.tap(find.byTooltip('Settings'));
      await waitFor(tester, find.text('Reset Data'));
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(find.text('Reset Data'));
      await waitFor(tester, find.byType(AlertDialog));
      await pumpFor(tester, const Duration(milliseconds: 300));
      _pressCollectingErrors(
          tester,
          find
              .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.byType(TextButton))
              .last);
      await pumpFor(tester, const Duration(seconds: 2));
      expect(resetSent, isFalse);

      await tester.enterText(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.byType(TextField)),
          'RESET');
      await pumpFor(tester, const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(TextButton, 'Yes'));
      await _waitUntil(tester, () async => resetSent,
          () => 'Typing RESET and confirming does not send the reset');
      // Lets the error message close, so that it does not outlive the test.
      await pumpFor(tester, const Duration(seconds: 5));
    });

    group('the list keeps its place after a transaction is', () {
      testWidgets('opened and closed', (WidgetTester tester) async {
        await _expectListStaysAfter(tester,
            (tx) => _openAndLeave(tester, _tile(tx), () => tester.pageBack()));
      });

      testWidgets('edited and saved', (WidgetTester tester) async {
        late String edited;
        late Transaction before;
        await _expectListStaysAfter(tester, (tx) async {
          edited = tx;
          before = tester.widget<TransactionTile>(_tile(tx)).transaction;
          await _changeAmountTo20(tester, _tile(tx));
        });
        final after = tester.widget<TransactionTile>(_tile(edited)).transaction;
        expect(after, isNot(same(before)),
            reason: 'The list did not load again');
        expect(after.originalAmount, 20);
      });

      testWidgets('deleted', (WidgetTester tester) async {
        await _expectListStaysAfter(tester, (tx) async {
          await _openDeleteDialog(tester, tx);
          await tester.tap(find.widgetWithText(TextButton, 'Yes'));
        }, deletes: true);
      });

      testWidgets('edited and saved from Search', (WidgetTester tester) async {
        late String edited;
        await _expectListStaysAfter(tester, (tx) async {
          edited = tx;
          await _changeAmountTo20(tester, _searchTile(tx));
        }, inSearch: true);
        final after = tester.widget<SearchHitTile>(_searchTile(edited));
        expect(after.hit.transaction.originalAmount, 20);
      });
    });

    testWidgets('a transfer is once in Search, and looks like on Home',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await sl<AuthService>()
          .signInBasic(username: seedEmail, password: seedPassword);
      final accounts = sl<AccountRepository>();
      final transactions = sl<TransactionRepository>();
      final cash = (await accounts.getAllAccounts())
          .firstWhere((a) => a.name == 'Cash');
      final id = DateTime.now().microsecondsSinceEpoch;
      final bank = await accounts.createAccount('E2E Bank $id', cash.currency);
      final transfer = await transactions.create(Transaction.defaultObject()
        ..transactionType = TransactionType.TRANSFER
        ..name = 'E2E Transfer $id'
        ..accountId = cash.id!
        ..toAccountId = bank.id
        ..originalCurrency = cash.currency
        ..originalAmount = 10
        ..exchangeRate = 1);
      // Other tests expect "Cash" to be the only account.
      addTearDown(() async {
        await transactions.deleteById(transfer.id!);
        await accounts.deleteAccount(bank.id!);
      });
      await bootToHome(tester);

      Color? colorIn(Finder tile) => tester
          .widget<AmountText>(
              find.descendant(of: tile, matching: find.byType(AmountText)))
          .color;
      await waitFor(tester, _tile(transfer.name));
      final onHome = colorIn(_tile(transfer.name));

      await tester.tap(find.byTooltip('Search'));
      final field = find.widgetWithText(TextField, 'Search transactions...');
      await waitFor(tester, field);
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.enterText(field, '$id');
      final hit = _searchTile(transfer.name);
      await waitFor(tester, hit);
      expect(hit, findsOneWidget);
      expect(colorIn(hit), onHome);
      expect(find.descendant(of: hit, matching: find.textContaining('Cash')),
          findsOneWidget);
    });

    group('on a phone', () {
      testWidgets('all of the Stats filters are in view',
          (WidgetTester tester) async {
        useTallViewport(tester);
        await _createExpense(100);
        await bootToHome(tester);
        await _openTab(tester, 'Stats');
        await _usePhoneWidth(tester);
        await waitFor(tester, find.byType(PieChart));

        expect(find.text('All Accounts').hitTestable(), findsOneWidget);
        expect(find.text('Custom').hitTestable(), findsOneWidget);
        // The header names the kind too, so it is there twice once chosen.
        expect(find.text('Income'), findsOneWidget);
        await tester.tap(find.text('Income'));
        await pumpFor(tester, const Duration(seconds: 1));
        expect(find.text('Income'), findsNWidgets(2));
      });

      testWidgets('all of the Analytics filters are in view',
          (WidgetTester tester) async {
        useTallViewport(tester);
        await _createExpense(100);
        await bootToHome(tester);
        await _openTab(tester, 'Analytics');
        await _usePhoneWidth(tester);
        await waitFor(tester, find.byType(LineChart));

        await tester.tap(find.text('Filters'));
        await pumpFor(tester, const Duration(milliseconds: 500));
        expect(find.text('All Accounts').hitTestable(), findsOneWidget);
        expect(find.text('All Categories').hitTestable(), findsOneWidget);

        await tester.tap(find.text('Description'));
        await waitFor(tester, find.byType(LineChart));
        final legend = find.descendant(
            of: find.byType(SeriesLegend), matching: find.byType(Wrap));
        await waitFor(tester, legend);
      });
    });

    testWidgets('a category opens on the tab that matches the Stats period',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await _createExpense(100);
      await bootToHome(tester);
      await _openTab(tester, 'Stats');
      final category = find.descendant(
          of: find.byType(StatsCategoryList), matching: find.text('FOOD'));

      await waitFor(tester, category);
      await tester.tap(category);
      await waitFor(tester, find.byType(CategoryTransactionsPage));
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(find.byType(MonthlySummaryView), findsOneWidget);

      await tester.pageBack();
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(find.text('Y'));
      await pumpFor(tester, const Duration(milliseconds: 500));
      await waitFor(tester, category);
      await tester.tap(category);
      await waitFor(tester, find.byType(CategoryTransactionsPage));
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(find.byType(YearlySummaryView), findsOneWidget);
    });

    testWidgets('the ring in Stats rounds like the list below it',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await _createExpense(100);
      // 44.7% of all expenses, together with the new one.
      final others = await TransactionController.getCurrentMonthExpense();
      final description = await _createExpense(
          (others * 0.447 / 0.553 * 100).round() / 100,
          category: 'HEALTH');
      final expense = await _savedTransaction(description);
      // Otherwise the next run would find another share.
      addTearDown(() => sl<TransactionRepository>().deleteById(expense.id!));
      await bootToHome(tester);
      await _openTab(tester, 'Stats');
      await waitFor(tester, find.byType(PieChart));

      expect(
          find.descendant(
              of: find.byType(StatsCategoryList), matching: find.text('44.7%')),
          findsOneWidget);
      final ring = tester.widget<PieChart>(find.byType(PieChart)).data;
      expect(ring.sections.map((s) => s.title), contains('45%'));
    });

    testWidgets('a tap on Active in the recurring form can be seen',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await bootToHome(tester);
      await _openRecurringTransactions(tester);
      await tester.tap(find.byType(FloatingActionButton));
      final active = find.widgetWithText(SwitchListTile, 'Active');
      await waitFor(tester, active);
      await pumpFor(tester, const Duration(milliseconds: 500));

      // Flutter itself fails the test if the ripple would be hidden.
      await tester.tap(active);
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(tester.widget<SwitchListTile>(active).value, isFalse);
    });

    group('the internal category for transfers is hidden', () {
      setUp(() => _setTransferCategoryType('EXPENSE'));
      tearDown(() => _setTransferCategoryType('INCOME'));

      testWidgets('in the form for an expense or an income',
          (WidgetTester tester) async {
        useTallViewport(tester);
        await bootToHome(tester);
        for (final (type, kind, other) in [
          ('EXPENSE', 'Expense', 'TRAVEL'),
          ('INCOME', 'Income', 'INCOME'),
        ]) {
          await _setTransferCategoryType(type);
          await tester.tap(find.byKey(const Key('home_add_button')));
          await _waitForForm(tester);
          final offered = await _offeredCategories(tester, kind);
          expect(offered, contains(other));
          expect(offered, isNot(contains('TRANSFER')));
          await tester.pageBack();
          await pumpFor(tester, const Duration(milliseconds: 500));
        }
      });

      testWidgets('so an expense that is in it needs another one',
          (WidgetTester tester) async {
        useTallViewport(tester);
        final description = await _createExpense(100, category: 'TRANSFER');
        final expense = await _savedTransaction(description);
        addTearDown(() => sl<TransactionRepository>().deleteById(expense.id!));
        await bootToHome(tester);

        await waitFor(tester, _tile(description));
        await tester.tap(_tile(description));
        await _waitForForm(tester);
        await _saveAfterPickingFood(tester);
        expect((await _savedTransaction(description)).categoryId,
            (await _categoryNamed('FOOD')).id);
      });

      testWidgets('so a transfer that becomes an expense needs another one',
          (WidgetTester tester) async {
        useTallViewport(tester);
        final accounts = sl<AccountRepository>();
        final transactions = sl<TransactionRepository>();
        final cash = (await accounts.getAllAccounts())
            .firstWhere((a) => a.name == 'Cash');
        final id = DateTime.now().microsecondsSinceEpoch;
        final bank =
            await accounts.createAccount('E2E Bank $id', cash.currency);
        final transfer = await transactions.create(Transaction.defaultObject()
          ..transactionType = TransactionType.TRANSFER
          ..name = 'E2E Transfer $id'
          ..accountId = cash.id!
          ..fromAccountId = cash.id
          ..toAccountId = bank.id
          ..originalCurrency = cash.currency
          ..originalAmount = 10
          ..exchangeRate = 1);
        // Other tests expect "Cash" to be the only account.
        addTearDown(() async {
          await transactions.deleteById(transfer.id!);
          await accounts.deleteAccount(bank.id!);
        });
        await bootToHome(tester);

        await waitFor(tester, _tile(transfer.name));
        await tester.tap(_tile(transfer.name));
        await _waitForForm(tester);
        await _chooseKind(tester, 'Expense');
        await _saveAfterPickingFood(tester);
        final saved = await transactions.getById(transfer.id!);
        expect(saved.categoryId, (await _categoryNamed('FOOD')).id);
        expect(saved.linkedTransactionId, isNull);
      });

      testWidgets('in the form for a recurring transaction',
          (WidgetTester tester) async {
        useTallViewport(tester);
        await bootToHome(tester);
        await _openRecurringTransactions(tester);
        for (final (type, kind, other) in [
          ('EXPENSE', 'Expense', 'TRAVEL'),
          ('INCOME', 'Income', 'INCOME'),
        ]) {
          await _setTransferCategoryType(type);
          await tester.tap(find.byType(FloatingActionButton));
          await waitFor(tester, _categoryPicker);
          await pumpFor(tester, const Duration(milliseconds: 500));
          final offered = await _offeredCategories(tester, kind);
          expect(offered, contains(other));
          expect(offered, isNot(contains('TRANSFER')));
          await tester.pageBack();
          await pumpFor(tester, const Duration(milliseconds: 500));
        }
      });

      testWidgets('so a recurring transaction that is in it needs another one',
          (WidgetTester tester) async {
        useTallViewport(tester);
        final id = await _createRecurring(TransactionType.DEBIT);
        await bootToHome(tester);

        final save = await _openRecurring(tester, id);
        await tester.tap(save);
        await waitFor(tester, find.text('Please select a category'),
            timeout: const Duration(seconds: 5));

        await selectFromPicker(
            tester, const Key('add_category_picker'), 'FOOD');
        await tester.tap(save);
        await _waitUntil(tester, () async => save.evaluate().isEmpty,
            () => 'The form is still open');
        final saved = await sl<RecurringTransactionRepository>().getById(id);
        expect(saved.categoryId, (await _categoryNamed('FOOD')).id);
      });

      testWidgets('but a recurring transfer stays in it',
          (WidgetTester tester) async {
        useTallViewport(tester);
        final id = await _createRecurring(TransactionType.TRANSFER);
        await bootToHome(tester);

        final save = await _openRecurring(tester, id);
        await tester.tap(save);
        await _waitUntil(tester, () async => save.evaluate().isEmpty,
            () => 'The form is still open');
        final saved = await sl<RecurringTransactionRepository>().getById(id);
        expect(saved.categoryId, (await _categoryNamed('TRANSFER')).id);
      });

      testWidgets('on the page to change or delete categories',
          (WidgetTester tester) async {
        useTallViewport(tester);
        await bootToHome(tester);
        await tester.tap(find.byTooltip('Settings'));
        await waitFor(tester, find.text('Categories'));
        await pumpFor(tester, const Duration(milliseconds: 500));
        await tester.tap(find.text('Categories'));
        await waitFor(tester, find.text('TRAVEL'));
        expect(find.text('TRANSFER'), findsNothing);
      });

      testWidgets('in the filters of Analytics, which leaves transfers out',
          (WidgetTester tester) async {
        useTallViewport(tester);
        await bootToHome(tester);
        await _openTab(tester, 'Analytics');
        await waitFor(tester, find.byType(LineChart));
        await tester.tap(find.text('Filters'));
        await pumpFor(tester, const Duration(milliseconds: 500));

        final offered = await _optionsOf(tester, find.text('All Categories'));
        expect(offered, contains('TRAVEL'));
        expect(offered, isNot(contains('TRANSFER')));
      });

      testWidgets('and a new recurring transfer is saved in it',
          (WidgetTester tester) async {
        useTallViewport(tester);
        await sl<AuthService>()
            .signInBasic(username: seedEmail, password: seedPassword);
        final now = DateTime.now();
        final name = 'E2E Recurring ${now.microsecondsSinceEpoch}';
        final accounts = sl<AccountRepository>();
        final bank = await accounts.createAccount('Bank of $name', 'INR');
        final repo = sl<RecurringTransactionRepository>();
        Future<RecurringTransaction?> saved() async =>
            (await repo.getAll()).where((r) => r.name == name).firstOrNull;
        // Other tests expect "Cash" to be the only account.
        addTearDown(() async {
          final id = (await saved())?.id;
          if (id != null) await repo.delete(id);
          final transactions = sl<TransactionRepository>();
          for (final t in await transactions.getAll(
              month: now.month, year: now.year)) {
            if (t.name == name) await transactions.deleteById(t.id!);
          }
          await accounts.deleteAccount(bank.id!);
        });
        await bootToHome(tester);
        await _openRecurringTransactions(tester);
        await tester.tap(find.byType(FloatingActionButton));
        await waitFor(tester, find.text('Transfer'));
        await pumpFor(tester, const Duration(milliseconds: 500));

        await tester.tap(find.text('Transfer'));
        await pumpFor(tester, const Duration(milliseconds: 500));
        for (final (label, account) in [
          ('From Account', 'Cash'),
          ('To Account', bank.name),
        ]) {
          await tester.tap(find.ancestor(
              of: find.text(label),
              matching: find.byWidgetPredicate(
                  (w) => w is AppBottomSheetPicker<Account>)));
          await pumpFor(tester, const Duration(milliseconds: 700));
          await tester.tap(find.widgetWithText(ListTile, account).last);
          await pumpFor(tester, const Duration(milliseconds: 600));
        }
        for (final (field, text) in [
          ('add_amount_field', '5000'),
          ('add_description_field', name),
        ]) {
          await tester.tap(find.byKey(Key(field)));
          await tester.pump();
          await tester.enterText(find.byKey(Key(field)), text);
          await tester.pump();
        }
        final save = find.widgetWithText(ElevatedButton, 'Save');
        await tester.tap(save);
        await _waitUntil(tester, () async => save.evaluate().isEmpty,
            () => 'The form is still open');

        expect((await saved())?.categoryId,
            (await _categoryNamed('TRANSFER')).id);
        expect((await saved())?.toAccountId, bank.id);
      });

      testWidgets('on Budget, unless there is money in it',
          (WidgetTester tester) async {
        useTallViewport(tester);
        final now = DateTime.now();
        final next = DateTime(now.year, now.month + 1);
        await sl<BudgetService>().allocateFunds(BudgetAllocationRequest(
            month: next.month,
            year: next.year,
            categoryId: (await _categoryNamed('TRANSFER')).id!,
            amount: 50));
        await bootToHome(tester);
        await _openTab(tester, 'Budget');

        Finder row(String name) =>
            find.widgetWithText(BudgetCategoryTile, name);
        await waitFor(tester, row('TRAVEL'));
        expect(row('TRANSFER'), findsNothing);

        // Otherwise the rows would not add up to the total.
        final nextMonth = find.byTooltip('Next month');
        // Home has one too, and can still be sliding out.
        await _waitUntil(tester, () async => nextMonth.evaluate().length == 1,
            () => 'The other tab is still visible');
        await tester.tap(nextMonth);
        await pumpFor(tester, const Duration(milliseconds: 500));
        await waitFor(tester, row('TRAVEL'));
        expect(row('TRANSFER'), findsOneWidget);
      });
    });

    testWidgets('the login button is teal like the app, with readable text',
        (WidgetTester tester) async {
      await _bootToLogin(tester);
      final finder = find.byKey(const Key('login_submit'));
      final button = tester.widget<ElevatedButton>(finder);
      final theme = Theme.of(tester.element(finder));
      final colour = button.style?.backgroundColor?.resolve({}) ??
          theme.colorScheme.primary;
      expect(colour.value, theme.colorScheme.primary.value);

      double hue(Color c) => HSLColor.fromColor(c).hue;
      expect(hue(colour), closeTo(hue(Colors.teal), 15));

      final label = tester.widget<RichText>(
          find.descendant(of: finder, matching: find.byType(RichText)));
      expect(_contrast(label.text.style!.color!, colour),
          greaterThanOrEqualTo(4.5));

      // Icons and headings all over the app are drawn in this colour.
      expect(_contrast(theme.primaryColor, theme.scaffoldBackgroundColor),
          greaterThanOrEqualTo(4.5));
    });
  });
}
