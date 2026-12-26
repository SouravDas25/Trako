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
import 'package:tracko/component/transaction_list_widget.dart';
import 'package:tracko/config/api_config.dart';
import 'package:tracko/controllers/TransactionController.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/main.dart' as app;
import 'package:tracko/models/transaction.dart';
import 'package:tracko/pages/account_page/accounts_overview_page.dart';
import 'package:tracko/pages/analytics_page/components/series_legend.dart';
import 'package:tracko/pages/budget_page/budget_page.dart';
import 'package:tracko/pages/budget_page/widgets/budget_category_tile.dart';
import 'package:tracko/pages/search_page/search_hit_tile.dart';
import 'package:tracko/pages/search_page/search_page.dart';
import 'package:tracko/pages/stats_page/category_transactions_page.dart';
import 'package:tracko/pages/stats_page/components/stats_category_list.dart';
import 'package:tracko/pages/transaction_list_page/daily_transaction_view.dart';
import 'package:tracko/pages/transaction_list_page/monthly_summary_view.dart';
import 'package:tracko/pages/transaction_list_page/yearly_summary_view.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/repositories/category_repository.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/services/api_client.dart';
import 'package:tracko/services/auth_service.dart';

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
Future<String> _createExpense(double amount) async =>
    (await _createExpenses(1, amount)).single;

/// Saves [count] expenses through the API, oldest first.
Future<List<String>> _createExpenses(int count, double amount) async {
  await sl<AuthService>()
      .signInBasic(username: seedEmail, password: seedPassword);
  final account = (await sl<AccountRepository>().getAllAccounts())
      .firstWhere((a) => a.name == 'Cash');
  final category = (await sl<CategoryRepository>().getAll())
      .firstWhere((c) => c.name == 'FOOD');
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

Future<void> _openRecurringTransactions(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  final entry = find.text('Recurring Transactions');
  await waitFor(tester, entry);
  await pumpFor(tester, const Duration(milliseconds: 500));
  await tester.tap(entry);
  await waitFor(tester, find.byType(FloatingActionButton));
  await pumpFor(tester, const Duration(milliseconds: 500));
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
