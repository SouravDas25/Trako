import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/TransactionTile.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/config/api_config.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/models/split.dart';
import 'package:tracko/models/transaction.dart';
import 'package:tracko/pages/history_page/transaction_history_page.dart';
import 'package:tracko/pages/search_page/search_hit_tile.dart';
import 'package:tracko/pages/smart_add_item/components/split_manager_section.dart';
import 'package:tracko/pages/split_page/SplitPage.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/repositories/category_repository.dart';
import 'package:tracko/repositories/contact_repository.dart';
import 'package:tracko/repositories/split_repository.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:tracko/services/api_client.dart';
import 'package:tracko/services/auth_service.dart';

import 'app_test.dart';

/// Nothing listens here, so a request sent to it fails like one to a server
/// that is down.
const String _deadServer = 'http://localhost:8099';

const String _splitsOfExpense = '${ApiConfig.splits}/transaction/';

Future<void> _untouched(RequestOptions request) async {}

/// Holds up the app's requests, or sends them to [_deadServer].
Future<void> Function(RequestOptions request) _intercept = _untouched;

final Finder _homeFinder = find.byKey(const Key('home_scaffold'));
final Finder _saveButton = find.byKey(const Key('add_save_button'));
final Finder _descriptionField = find.byKey(const Key('add_description_field'));

/// The field of the person at [index]. You are 0.
Finder _field(int index) => find.byKey(Key('split_value_$index'));

/// What the fields say, yours first.
List<String> _texts(WidgetTester tester) => [
      for (var i = 0; _field(i).evaluate().isNotEmpty; i++)
        tester.widget<TextField>(_field(i)).controller!.text
    ];

Finder _lock(int index) => find.byKey(Key('split_lock_$index'));

/// Whose amounts are locked. You are 0.
List<int> _locked(WidgetTester tester) => [
      for (var i = 0; _field(i).evaluate().isNotEmpty; i++)
        if (_lock(i).evaluate().isNotEmpty) i
    ];

/// As narrow as a phone, so a row that does not fit fails the test by itself.
void _usePhoneViewport(WidgetTester tester) {
  useTallViewport(tester);
  tester.view.physicalSize = const Size(360, 2000);
}

/// The narrowest phones there are.
void _useNarrowViewport(WidgetTester tester) {
  useTallViewport(tester);
  tester.view.physicalSize = const Size(320, 2000);
}

/// How many lines each text of [finder] takes.
List<int> _lines(WidgetTester tester, Finder finder) => [
      for (final element in find
          .descendant(
              of: finder, matching: find.byType(RichText), matchRoot: true)
          .evaluate())
        _lineCount(element.renderObject! as RenderParagraph)
    ];

int _lineCount(RenderParagraph paragraph) {
  var lines = 0;
  var bottom = 0.0;
  for (final box in paragraph.getBoxesForSelection(TextSelection(
      baseOffset: 0, extentOffset: paragraph.text.toPlainText().length))) {
    // Letters of different sizes in one line overlap.
    if (lines == 0 || box.top > bottom - 5) {
      lines++;
      bottom = box.bottom;
    }
  }
  return lines;
}

void _expectOneLine(WidgetTester tester, Finder finder) {
  final lines = _lines(tester, finder);
  expect(lines, isNotEmpty);
  expect(lines, everyElement(1), reason: 'lines of $finder');
}

/// Expects room for a word at least, and no more than two lines.
void _expectName(WidgetTester tester, Finder finder, Object where) {
  final name = tester.renderObject<RenderParagraph>(find.descendant(
      of: finder, matching: find.byType(RichText), matchRoot: true));
  expect(name.constraints.maxWidth, greaterThanOrEqualTo(80),
      reason: 'width of $finder: $where');
  expect(_lines(tester, finder).single, lessThanOrEqualTo(2),
      reason: 'lines of $finder: $where');
}

/// Expects that nothing of what is in the field of [finder] is cut off.
void _expectWholeField(WidgetTester tester, Finder finder) {
  final field = tester.state<EditableTextState>(
      find.descendant(of: finder, matching: find.byType(EditableText)));
  expect(field.renderEditable.maxScrollExtent, 0,
      reason: 'hidden part of "${field.textEditingValue.text}"');
}

/// Saves contacts through the API, before the app opens.
Future<List<Contact>> _createContacts(
    [List<String> names = const ['Asha', 'Bina']]) async {
  await sl<AuthService>()
      .signInBasic(username: seedEmail, password: seedPassword);
  final id = DateTime.now().microsecondsSinceEpoch;
  final repo = sl<ContactRepository>();
  return [
    for (final (i, name) in names.indexed)
      await repo.create(Contact()
        ..name = '$name $id'
        ..phoneNo = '${(id + i) % 10000000000}'.padLeft(10, '1')
        ..email = '${name.toLowerCase()}$id@example.com')
  ];
}

/// Saves an expense through the API, before the app opens, in which each of
/// [contacts] owes one of [amounts]. Those are in the base currency.
Future<Transaction> _createExpense(
  double amount,
  List<Contact> contacts,
  List<double> amounts, {
  double? weight,
  double? totalWeight,
  String currency = 'INR',
  double exchangeRate = 1,
}) async {
  final account = (await sl<AccountRepository>().getAllAccounts())
      .firstWhere((a) => a.name == 'Cash');
  final category = (await sl<CategoryRepository>().getAll())
      .firstWhere((c) => c.name == 'FOOD');
  final expense = await sl<TransactionRepository>().create(
      Transaction.defaultObject()
        ..name = 'E2E Split ${DateTime.now().microsecondsSinceEpoch}'
        ..accountId = account.id!
        ..categoryId = category.id!
        ..originalCurrency = currency
        ..originalAmount = amount
        ..exchangeRate = exchangeRate);
  for (final (i, contact) in contacts.indexed) {
    await sl<SplitRepository>().create(Split()
      ..transactionId = expense.id!
      ..contactId = contact.id
      ..amount = amounts[i]
      ..weight = weight
      ..totalWeight = totalWeight);
  }
  return expense;
}

/// Types into [field] like a person does. Without the tap, the text gets lost
/// when something else has taken the focus since the last time.
Future<void> _tapAndEnter(
    WidgetTester tester, Finder field, String value) async {
  await tester.tap(field);
  await tester.pump();
  await tester.enterText(field, value);
  await tester.pump();
}

/// Changes the total. The field reads the last two digits as decimals.
Future<void> _enterTotal(WidgetTester tester, String digits) =>
    _tapAndEnter(tester, find.byKey(const Key('add_amount_field')), digits);

/// Swipes the row of [contact] aside and deletes it.
Future<void> _removeFromSplit(WidgetTester tester, Contact contact) async {
  final row = find.descendant(
      of: find.byType(SplitManagerSection), matching: find.text(contact.name));
  await tester.drag(row, const Offset(-250, 0));
  await pumpFor(tester, const Duration(milliseconds: 600));
  await tester.tap(find.byIcon(Icons.delete).hitTestable());
  await pumpFor(tester, const Duration(milliseconds: 600));
}

/// Ticks [contacts] on the page behind the Add button, or unticks those who are
/// in the split already.
Future<void> _pickContacts(WidgetTester tester, List<Contact> contacts) async {
  await tester.tap(find.widgetWithText(TextButton, 'Add'));
  await _tickContacts(tester, contacts);
}

/// Does what [_pickContacts] does, on the page that is open already.
Future<void> _tickContacts(WidgetTester tester, List<Contact> contacts) async {
  final search = find.widgetWithText(TextField, 'Search Contacts');
  await waitFor(tester, search);
  await pumpFor(tester, const Duration(milliseconds: 500));
  for (final contact in contacts) {
    await _tapAndEnter(tester, search, contact.name);
    await pumpFor(tester, const Duration(milliseconds: 300));
    await tester.tap(find.byType(Checkbox));
    await pumpFor(tester, const Duration(milliseconds: 300));
  }
  await tester.tap(find.byIcon(Icons.check));
  await pumpFor(tester, const Duration(milliseconds: 800));
}

/// Tries to save, and expects [message] instead.
Future<void> _expectRefused(WidgetTester tester, String message) async {
  await tester.tap(_saveButton);
  await waitFor(tester, find.text(message));
  // Lets the message close.
  await pumpFor(tester, const Duration(seconds: 5));
  expect(_saveButton, findsOneWidget);
}

Future<void> _addToSplit(WidgetTester tester, List<Contact> contacts) async {
  for (final contact in contacts) {
    final chip = find.widgetWithText(ActionChip, contact.name);
    await waitFor(tester, chip);
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await pumpFor(tester, const Duration(milliseconds: 300));
  }
}

Future<void> _choose(WidgetTester tester, SplitMode mode) async {
  await tester.tap(find.text(mode.label));
  await pumpFor(tester, const Duration(milliseconds: 300));
}

Future<void> _enter(WidgetTester tester, int index, String value) =>
    _tapAndEnter(tester, _field(index), value);

/// The amounts next to the names, in the order of the rows.
List<String> _shownAmounts(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(
        of: find.byType(SplitManagerSection),
        matching: find.textContaining(RegExp(r'^[A-Z]{3} -?\d+\.\d\d$'))))
    .map((text) => text.data!.split(' ').last)
    .toList();

SplitMode _shownMode(WidgetTester tester) => tester
    .widget<SegmentedButton<SplitMode>>(find.byType(SegmentedButton<SplitMode>))
    .selected
    .single;

/// The id of the transaction that the backend has under [description].
Future<int> _idOf(String description) async {
  final now = DateTime.now();
  final all = await sl<TransactionRepository>()
      .getAll(month: now.month, year: now.year);
  return all.singleWhere((t) => t.name == description).id!;
}

/// What the backend says that each of [contacts] owes for a transaction.
Future<List<Split>> _savedSplits(int id, List<Contact> contacts) async {
  final splits = await sl<SplitRepository>().getByTransactionId(id);
  expect(splits, hasLength(contacts.length));
  return [
    for (final c in contacts) splits.singleWhere((s) => s.contactId == c.id)
  ];
}

/// When [contact] has paid back. The app itself does not show it.
Future<String?> _paidAt(int id, Contact contact) async {
  final splits =
      await sl<ApiClient>().get<List<dynamic>>('$_splitsOfExpense$id');
  return splits.singleWhere((s) => s['contactId'] == contact.id)['settledAt'];
}

/// Opens the form from Home. It loads the transaction again after it opens.
Future<void> _open(WidgetTester tester, String description,
    {Duration loading = const Duration(seconds: 2)}) async {
  final tile = find.widgetWithText(TransactionTile, description);
  await waitFor(tester, tile);
  await tester.tap(tile);
  await waitFor(tester, find.byKey(const Key('add_amount_field')));
  await pumpFor(tester, loading);
}

/// Opens the form from Search, which does not know the splits.
Future<void> _openFromSearch(WidgetTester tester, String description) async {
  await tester.tap(find.byTooltip('Search'));
  final field = find.widgetWithText(TextField, 'Search transactions...');
  await waitFor(tester, field);
  await pumpFor(tester, const Duration(milliseconds: 500));
  // The number that only this expense has in its description.
  await _tapAndEnter(tester, field, description.split(' ').last);
  final tile = find.byWidgetPredicate(
      (w) => w is SearchHitTile && w.hit.transaction.name == description);
  await waitFor(tester, tile);
  await tester.tap(tile);
  await waitFor(tester, find.byKey(const Key('add_amount_field')));
  await pumpFor(tester, const Duration(milliseconds: 500));
}

/// The row of [contact] on the Splits page, once it is in view.
Future<Finder> _scrollToContact(WidgetTester tester, Contact contact) async {
  final row = find.widgetWithText(ListTile, contact.name);
  final end = DateTime.now().add(const Duration(seconds: 20));
  while (row.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) {
      throw TestFailure('${contact.name} is not on the Splits page');
    }
    final list = find
        .descendant(
            of: find.byType(SplitPage), matching: find.byType(Scrollable))
        .hitTestable();
    if (list.evaluate().isNotEmpty) {
      await tester.drag(list, const Offset(0, -300));
    }
    await pumpFor(tester, const Duration(milliseconds: 300));
  }
  // It may still be just below the edge.
  await tester.ensureVisible(row);
  await tester.pump();
  return row;
}

Future<void> _save(WidgetTester tester) async {
  final end = DateTime.now().add(const Duration(seconds: 20));
  while (tester.widget<ElevatedButton>(_saveButton).onPressed == null) {
    if (DateTime.now().isAfter(end)) throw TestFailure('Save stays disabled');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.tap(_saveButton);
  while (_saveButton.evaluate().isNotEmpty) {
    if (DateTime.now().isAfter(end)) throw TestFailure('The form is still open');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Sends the app's requests through [_intercept] in the tests of a group.
void _setUpIntercept() {
  final interceptor = InterceptorsWrapper(onRequest: (request, handler) async {
    await _intercept(request);
    handler.next(request);
  });

  setUpAll(() async {
    await setupDI();
    sl<ApiClient>().dio.interceptors.insert(0, interceptor);
  });
  tearDown(() => _intercept = _untouched);
  tearDownAll(() => sl<ApiClient>().dio.interceptors.remove(interceptor));
}

/// Splitting an expense by weight, and by amounts that are typed in.
void splitScenarios() {
  group('Splitting an expense', () {
    setUpAll(setupDI);

    testWidgets('by weight follows the total, also after it is opened again',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      await bootToHome(tester);

      // 100.00 in total.
      final description =
          await submitTransactionFromHome(tester, beforeSave: () async {
        await _addToSplit(tester, contacts);
        expect(_shownMode(tester), SplitMode.equal);
        expect(_shownAmounts(tester), ['33.33', '33.33', '33.33']);

        await _choose(tester, SplitMode.weight);
        expect(_shownAmounts(tester), ['33.33', '33.33', '33.33']);
        await _enter(tester, 0, '2');
        await _enter(tester, 2, '1.5');
        await _enter(tester, 1, '0.5');
        expect(_shownAmounts(tester), ['50.00', '12.50', '37.50']);
      });
      await waitFor(tester, _homeFinder);

      final id = await _idOf(description);
      var saved = await _savedSplits(id, contacts);
      expect(saved.map((s) => s.amount), [12.5, 37.5]);
      expect(saved.map((s) => s.weight), [0.5, 1.5]);
      expect(saved.map((s) => s.totalWeight), [4, 4]);

      await _open(tester, description);
      expect(_shownMode(tester), SplitMode.weight);
      expect(_texts(tester), ['2', '0.5', '1.5']);

      await _enterTotal(tester, '20000');
      expect(_shownAmounts(tester), ['100.00', '25.00', '75.00']);
      await _save(tester);

      saved = await _savedSplits(id, contacts);
      expect(saved.map((s) => s.amount), [25, 75]);
    });

    testWidgets('leaves the amounts you have set alone when you set another',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts =
          await _createContacts(['Asha', 'Bina', 'Chitra', 'Dev']);
      await bootToHome(tester);

      // 100.00 in total, for five people.
      final description =
          await submitTransactionFromHome(tester, beforeSave: () async {
        await _addToSplit(tester, contacts);
        await _choose(tester, SplitMode.amount);
        expect(_texts(tester), List.filled(5, '20.00'));
        expect(_locked(tester), isEmpty);

        await _enter(tester, 1, '30');
        expect(_texts(tester), ['17.50', '30', '17.50', '17.50', '17.50']);
        await _enter(tester, 2, '10');
        expect(_texts(tester), ['20.00', '30.00', '10', '20.00', '20.00']);
        await _enter(tester, 3, '25');
        expect(_texts(tester), ['17.50', '30.00', '10.00', '25', '17.50']);
        expect(_locked(tester), [1, 2, 3]);

        // No more than what the locked amounts leave.
        await _enter(tester, 4, '99');
        expect(_texts(tester), ['', '30.00', '10.00', '25.00', '35.00']);
        await _enter(tester, 4, '15');
        expect(_texts(tester), ['20.00', '30.00', '10.00', '25.00', '15']);

        await tester.tap(_lock(2));
        await tester.pump();
        expect(_locked(tester), [1, 3, 4]);
        expect(_texts(tester), ['15.00', '30.00', '15.00', '25.00', '15.00']);
      });
      await waitFor(tester, _homeFinder);

      final id = await _idOf(description);
      final before = await _savedSplits(id, contacts);
      expect(before.map((s) => s.amount), [30, 15, 25, 15]);
      expect(before.map((s) => s.weight), everyElement(isNull));
      await sl<SplitRepository>().settle(before.last.id!);

      // Bina pays the same as you, so she still adjusts. Dev has paid back.
      await _open(tester, description);
      expect(_shownMode(tester), SplitMode.amount);
      expect(_locked(tester), [1, 3, 4]);
      await _enter(tester, 1, '40');
      expect(_texts(tester), ['10.00', '40', '10.00', '25.00', '15.00']);
      await _save(tester);

      final after = await _savedSplits(id, contacts);
      expect(after.map((s) => s.amount), [40, 10, 25, 15]);
      expect(after.map((s) => s.isSettled), [0, 0, 0, 1]);
    });

    testWidgets('by typed amounts always adds up to the total',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      await bootToHome(tester);

      final description =
          await submitTransactionFromHome(tester, beforeSave: () async {
        await _addToSplit(tester, contacts);
        await _choose(tester, SplitMode.weight);
        await _enter(tester, 0, '2');
        await _choose(tester, SplitMode.amount);
        // Still shared by weight, as long as nothing is typed in.
        expect(_texts(tester), ['50.00', '25.00', '25.00']);
        await _enter(tester, 1, '40');
        expect(_texts(tester), ['40.00', '40', '20.00']);

        // Bina can take what Asha leaves, but no more.
        await _enter(tester, 2, '500');
        expect(_texts(tester), ['', '40.00', '60.00']);
        // An emptied field adjusts again.
        await _enter(tester, 2, '');
        expect(_locked(tester), [1]);
        await _enter(tester, 0, '100');
        expect(_texts(tester), ['60.00', '40.00', '']);
      });
      await waitFor(tester,
          find.text('${contacts[1].name} has nothing to pay in the split'));
      // Lets the message close.
      await pumpFor(tester, const Duration(seconds: 5));

      // With everyone else locked, the oldest amount has to give way.
      await _enter(tester, 0, '50');
      await _enter(tester, 2, '30');
      expect(_texts(tester), ['50.00', '20.00', '30']);
      expect(_locked(tester), [0, 2]);

      // Locked amounts stay when the total changes, here to 200.00.
      await _enterTotal(tester, '20000');
      expect(_texts(tester), ['50.00', '120.00', '30.00']);
      await _save(tester);
      final saved = await _savedSplits(await _idOf(description), contacts);
      expect(saved.map((s) => s.amount), [120, 30]);
    });

    testWidgets('equally follows the total, also after it is opened again',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      await bootToHome(tester);

      // 100.00 in total.
      final description = await submitTransactionFromHome(tester,
          beforeSave: () => _addToSplit(tester, contacts));
      await waitFor(tester, _homeFinder);
      final id = await _idOf(description);
      var saved = await _savedSplits(id, contacts);
      expect(saved.map((s) => s.amount), everyElement(closeTo(33.33, 0.01)));
      expect(saved.map((s) => s.weight), [1, 1]);
      expect(saved.map((s) => s.totalWeight), [3, 3]);

      await _open(tester, description);
      expect(_shownMode(tester), SplitMode.equal);
      await _enterTotal(tester, '30000');
      expect(_shownAmounts(tester), ['100.00', '100.00', '100.00']);
      await _save(tester);
      saved = await _savedSplits(id, contacts);
      expect(saved.map((s) => s.amount), [100, 100]);
    });

    testWidgets('can leave you out, but nobody else',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(100, [], []);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await _addToSplit(tester, contacts);
      await _choose(tester, SplitMode.weight);
      await _enter(tester, 0, '0');
      await _enter(tester, 2, '');
      expect(_shownAmounts(tester), ['0.00', '100.00', '0.00']);
      await _expectRefused(
          tester, '${contacts[1].name} has nothing to pay in the split');
      expect(await sl<SplitRepository>().getByTransactionId(expense.id!),
          isEmpty);

      await _enter(tester, 2, '3');
      expect(_shownAmounts(tester), ['0.00', '25.00', '75.00']);
      await _save(tester);
      final saved = await _savedSplits(expense.id!, contacts);
      expect(saved.map((s) => s.amount), [25, 75]);
      expect(saved.map((s) => s.totalWeight), [4, 4]);

      await _open(tester, expense.name);
      expect(_texts(tester), ['0', '1', '3']);
    });

    testWidgets('opens splits from before there were weights as they are',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final equal = await _createExpense(120, contacts, [40, 40]);
      final custom = await _createExpense(120, contacts, [70, 20]);
      await bootToHome(tester);

      await _open(tester, equal.name);
      expect(_shownMode(tester), SplitMode.equal);
      expect(_shownAmounts(tester), ['40.00', '40.00', '40.00']);
      await tester.pageBack();
      await pumpFor(tester, const Duration(seconds: 1));

      await _open(tester, custom.name);
      expect(_shownMode(tester), SplitMode.amount);
      expect(_texts(tester), ['30.00', '70.00', '20.00']);
      expect(_locked(tester), [1, 2]);
      await _save(tester);
      final saved = await _savedSplits(custom.id!, contacts);
      expect(saved.map((s) => s.amount), [70, 20]);
    });

    testWidgets('keeps who has paid back, as long as their amount is the same',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, contacts, [30, 30],
          weight: 1, totalWeight: 3);
      final before = await _savedSplits(expense.id!, contacts);
      await sl<SplitRepository>().settle(before.first.id!);
      await bootToHome(tester);

      // Something other than the split changes.
      await _open(tester, expense.name);
      final description = '${expense.name} edited';
      await _tapAndEnter(tester, _descriptionField, description);
      await _save(tester);
      var after = await _savedSplits(expense.id!, contacts);
      expect(after.first.id, before.first.id);
      expect(after.map((s) => s.isSettled), [1, 0]);

      // Asha has paid back 30, so the others share what is left.
      await _open(tester, description);
      await _choose(tester, SplitMode.amount);
      expect(_locked(tester), [1]);
      await _enter(tester, 2, '50');
      expect(_texts(tester), ['10.00', '30.00', '50']);
      await _save(tester);
      after = await _savedSplits(expense.id!, contacts);
      expect(after.map((s) => s.amount), [30, 50]);
      expect(after.map((s) => s.isSettled), [1, 0]);

      // She owes another amount now, so she has not paid it back.
      await _open(tester, description);
      await _enter(tester, 1, '35');
      await _save(tester);
      after = await _savedSplits(expense.id!, contacts);
      expect(after.map((s) => s.amount), [35, 50]);
      expect(after.map((s) => s.isSettled), [0, 0]);
    });

    testWidgets('stays by weight when somebody who has paid back owes the same',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, contacts, [30, 30],
          weight: 1, totalWeight: 3);
      final before = await _savedSplits(expense.id!, contacts);
      await sl<SplitRepository>().settle(before.first.id!);
      final paidAt = await _paidAt(expense.id!, contacts.first);
      expect(paidAt, isNotNull);
      await bootToHome(tester);

      // You take two parts of a higher total, so the others still owe 30.
      await _open(tester, expense.name);
      await _enterTotal(tester, '12000');
      await _choose(tester, SplitMode.weight);
      await _enter(tester, 0, '2');
      expect(_shownAmounts(tester), ['60.00', '30.00', '30.00']);
      await _save(tester);

      final after = await _savedSplits(expense.id!, contacts);
      expect(after.map((s) => (s.amount, s.weight, s.totalWeight, s.isSettled)),
          [(30, 1, 4, 1), (30, 1, 4, 0)]);
      expect(await _paidAt(expense.id!, contacts.first), paidAt);

      await _open(tester, expense.name);
      expect(_shownMode(tester), SplitMode.weight);
      expect(_texts(tester), ['2', '1', '1']);
    });

    testWidgets('comes back with the expense from the recycle bin',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, contacts, [30, 30],
          weight: 1, totalWeight: 3);
      final before = await _savedSplits(expense.id!, contacts);
      await sl<SplitRepository>().settle(before.first.id!);
      await bootToHome(tester);

      final tile = find.widgetWithText(TransactionTile, expense.name);
      await waitFor(tester, tile);
      await tester.drag(tile, const Offset(-300, 0));
      await pumpFor(tester, const Duration(milliseconds: 600));
      await tester.tap(find.text('Delete'));
      await waitFor(tester, find.byType(AlertDialog));
      await pumpFor(tester, const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(TextButton, 'Yes'));
      final end = DateTime.now().add(const Duration(seconds: 20));
      while (tile.evaluate().isNotEmpty) {
        if (DateTime.now().isAfter(end)) {
          throw TestFailure('The expense is not deleted');
        }
        await tester.pump(const Duration(milliseconds: 100));
      }

      await tester.tap(find.widgetWithText(NavigationDestination, 'Accounts'));
      // The tab slides in.
      await pumpFor(tester, const Duration(milliseconds: 800));
      final account = find.text('Cash').hitTestable();
      await waitFor(tester, account);
      await tester.tap(account);
      await waitFor(tester, find.byTooltip('Recycle bin'));
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip('Recycle bin'));
      final deleted = find.widgetWithText(ListTile, expense.name);
      await waitFor(tester, deleted);
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(
          find.descendant(of: deleted, matching: find.text('Restore')));
      await waitFor(tester, find.byType(AlertDialog));
      await pumpFor(tester, const Duration(milliseconds: 300));
      await tester.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('Restore')));
      await waitFor(tester, find.text('Transaction restored'));

      final after = await _savedSplits(expense.id!, contacts);
      expect(after.map((s) => s.amount), [30, 30]);
      expect(after.map((s) => s.weight), [1, 1]);
      expect(after.map((s) => s.totalWeight), [3, 3]);
      expect(after.map((s) => s.isSettled), [1, 0]);
    });

    testWidgets('is typed in the currency of the expense',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(100, [], [],
          currency: 'USD', exchangeRate: 80);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await _addToSplit(tester, contacts);
      expect(find.text('USD 33.33'), findsNWidgets(3));
      await _choose(tester, SplitMode.amount);
      await _enter(tester, 1, '25');
      await _enter(tester, 2, '35.50');
      expect(_texts(tester), ['39.50', '25.00', '35.50']);
      await _save(tester);

      // Splits are stored in the base currency.
      final saved = await _savedSplits(expense.id!, contacts);
      expect(saved.map((s) => s.amount), [2000, 2840]);

      await _open(tester, expense.name);
      expect(_texts(tester), ['39.50', '25.00', '35.50']);
      expect(_locked(tester), [1, 2]);
    });

    testWidgets('adjusts when people join and leave',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final [asha, bina] = contacts;
      final expense = await _createExpense(100, [], []);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await _addToSplit(tester, [asha]);
      await _choose(tester, SplitMode.amount);
      await _enter(tester, 1, '40');
      expect(_texts(tester), ['60.00', '40']);

      // Asha's amount is set, so Bina takes from yours.
      await _addToSplit(tester, [bina]);
      expect(_texts(tester), ['30.00', '40.00', '30.00']);
      expect(_locked(tester), [1]);
      await _removeFromSplit(tester, bina);
      expect(_texts(tester), ['60.00', '40.00']);

      // The contact page knows that Asha is in the split.
      await _pickContacts(tester, [bina]);
      expect(_texts(tester), ['30.00', '40.00', '30.00']);
      expect(_locked(tester), [1]);
      await _save(tester);
      final saved = await _savedSplits(expense.id!, contacts);
      expect(saved.map((s) => s.amount), [40, 30]);

      await _open(tester, expense.name);
      await _removeFromSplit(tester, asha);
      await _removeFromSplit(tester, bina);
      expect(find.byType(SegmentedButton<SplitMode>), findsNothing);
      await _save(tester);
      expect(await sl<SplitRepository>().getByTransactionId(expense.id!),
          isEmpty);
    });

    testWidgets('ends when the expense becomes an income',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(100, contacts, [70, 20]);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await tester.tap(find.text('Income'));
      await pumpFor(tester, const Duration(milliseconds: 300));
      expect(find.byType(SplitManagerSection), findsNothing);
      await selectFromPicker(tester, const Key('add_category_picker'), 'INCOME');
      await _save(tester);
      expect(await sl<SplitRepository>().getByTransactionId(expense.id!),
          isEmpty);
    });

    testWidgets('shows on the Splits page what everyone owes',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(100, [], []);
      await _createExpense(50, [contacts.first], [12.5]);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await _addToSplit(tester, contacts);
      await _choose(tester, SplitMode.weight);
      await _enter(tester, 1, '2');
      await _save(tester);

      await tester.tap(find.byTooltip('Splits'));
      for (final (contact, amount) in [
        (contacts[0], 50 + 12.5),
        (contacts[1], 25.0),
      ]) {
        final row = await _scrollToContact(tester, contact);
        expect(
            tester
                .widget<AmountText>(find.descendant(
                    of: row, matching: find.byType(AmountText)))
                .amount,
            amount);
      }
    });

    testWidgets('shows on Home with how many contacts it is',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expected = {
        await _createExpense(30, [], []): 'FOOD',
        await _createExpense(30, [contacts.first], [15]): 'FOOD • 1 contact',
        await _createExpense(30, contacts, [10, 10]): 'FOOD • 2 contacts',
      };
      await bootToHome(tester);

      for (final MapEntry(key: expense, value: text) in expected.entries) {
        final tile = find.widgetWithText(TransactionTile, expense.name);
        await waitFor(tester, tile);
        expect(find.descendant(of: tile, matching: find.text(text)),
            findsOneWidget);
      }
    });

    testWidgets('can be read on a narrow phone with long names and high amounts',
        (WidgetTester tester) async {
      _useNarrowViewport(tester);
      final contacts = await _createContacts(
          ['Asha', 'Bina', 'Venkatanarasimharajuvaripeta Krishnamurthy']);
      final expense =
          await _createExpense(98765432.40, [], []);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await _addToSplit(tester, contacts);
      for (final mode in SplitMode.values) {
        await _choose(tester, mode);
        if (mode == SplitMode.amount) {
          final below = tester.getTopLeft(_field(3));
          await _enter(tester, 1, '1');
          expect(_locked(tester), [1]);
          expect(tester.getTopLeft(_field(3)).dy, below.dy);

          // With a lock, there is even less room. The layout may change while
          // somebody is typing, but must not take the keyboard away.
          await _enter(tester, 0, '1');
          await _enter(tester, 3, '1');
          await _enter(tester, 3, '24691358.10');
          final typingIn = find.descendant(
              of: _field(3), matching: find.byType(EditableText));
          expect(tester.widget<EditableText>(typingIn).focusNode.hasFocus, true);
          expect(_locked(tester), [0, 1, 3]);
        }
        final inForm = find.byType(SplitManagerSection);
        for (final name in ['You', ...contacts.map((c) => c.name)]) {
          _expectName(tester,
              find.descendant(of: inForm, matching: find.text(name)), mode);
        }
        _expectWholeField(tester, find.byKey(const Key('add_amount_field')));
        for (var i = 0; i < _texts(tester).length; i++) {
          _expectWholeField(tester, _field(i));
        }
        if (mode != SplitMode.amount) {
          final amounts = find.descendant(
              of: inForm, matching: find.text('INR 24691358.10'));
          expect(amounts, findsNWidgets(4));
          _expectOneLine(tester, amounts);
        }
      }
      await _save(tester);

      await tester.tap(find.byTooltip('Splits'));
      final row = find.widgetWithText(ListTile, contacts.last.name);
      await waitFor(tester, row);
      await pumpFor(tester, const Duration(milliseconds: 500));
      _expectName(tester, find.text(contacts.last.name), 'Splits page');
      _expectOneLine(tester,
          find.descendant(of: row, matching: find.byType(AmountText)));

      await tester.tap(row);
      await waitFor(tester, find.textContaining('Total Amount Due'));
      await pumpFor(tester, const Duration(milliseconds: 500));
      final amounts = find.textContaining('2.47 crore');
      expect(amounts, findsNWidgets(2));
      _expectOneLine(tester, amounts);
      _expectName(tester, find.text(expense.name), 'page of the contact');
      final label = find.textContaining('Total Amount Due');
      _expectOneLine(tester, label);
      expect(tester.getTopRight(label).dx,
          lessThanOrEqualTo(tester.getTopLeft(amounts.last).dx));
    });
  });

  group('The form of a split expense', () {
    _setUpIntercept();

    /// Lets the stored splits arrive [after] everything else.
    void delaySplits(Duration after) =>
        _intercept = (request) => request.path.startsWith(_splitsOfExpense)
            ? Future.delayed(after)
            : Future.value();

    testWidgets('saves the new total, even if it is still loading',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, contacts, [30, 30],
          weight: 1, totalWeight: 3);
      await bootToHome(tester);

      // The stored splits arrive while the save waits for its answer.
      _intercept = (request) => request.method == 'PUT'
          ? Future.delayed(const Duration(seconds: 3))
          : request.path.startsWith(_splitsOfExpense)
              ? Future.delayed(const Duration(milliseconds: 1500))
              : Future.value();
      await _open(tester, expense.name,
          loading: const Duration(milliseconds: 500));
      await _enterTotal(tester, '18000');
      await _save(tester);

      _intercept = _untouched;
      final saved = await _savedSplits(expense.id!, contacts);
      expect(saved.map((s) => s.amount), [60, 60]);
    });

    testWidgets('keeps splits that it has not loaded yet',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, contacts, [30, 30],
          weight: 1, totalWeight: 3);
      await bootToHome(tester);

      delaySplits(const Duration(seconds: 2));
      await _openFromSearch(tester, expense.name);
      await _tapAndEnter(tester, _descriptionField, '${expense.name} edited');
      await _save(tester);

      _intercept = _untouched;
      final saved = await _savedSplits(expense.id!, contacts);
      expect(saved.map((s) => s.amount), [30, 30]);
      expect((await sl<TransactionRepository>().getById(expense.id!)).name,
          '${expense.name} edited');
    });

    testWidgets('keeps a change that is made as soon as it allows one',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, contacts, [30, 30],
          weight: 1, totalWeight: 3);
      await bootToHome(tester);

      delaySplits(const Duration(seconds: 2));
      await _open(tester, expense.name,
          loading: const Duration(milliseconds: 500));
      await waitFor(tester, find.text(SplitMode.weight.label));
      await _choose(tester, SplitMode.weight);
      await _enter(tester, 0, '2');
      // Lets the loading end.
      await pumpFor(tester, const Duration(seconds: 3));
      expect(_shownMode(tester), SplitMode.weight);
      expect(_texts(tester), ['2', '1', '1']);
    });

    testWidgets('has no split if it became an income while it was loading',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, contacts, [30, 30],
          weight: 1, totalWeight: 3);
      await bootToHome(tester);

      delaySplits(const Duration(seconds: 2));
      await _open(tester, expense.name,
          loading: const Duration(milliseconds: 500));
      await _enterTotal(tester, '18000');
      await tester.tap(find.text('Income'));
      // Lets the loading end.
      await pumpFor(tester, const Duration(seconds: 3));
      await selectFromPicker(tester, const Key('add_category_picker'), 'INCOME');
      await _save(tester);

      _intercept = _untouched;
      expect(await sl<SplitRepository>().getByTransactionId(expense.id!),
          isEmpty);
      final saved = await sl<TransactionRepository>().getById(expense.id!);
      expect(saved.transactionType, TransactionType.CREDIT);
      expect(saved.originalAmount, 180);
    });

    testWidgets('lets the same people adjust to a total typed while it loads',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(100, contacts, [30, 35]);
      await bootToHome(tester);

      delaySplits(const Duration(seconds: 2));
      await _open(tester, expense.name,
          loading: const Duration(milliseconds: 500));
      await _enterTotal(tester, '20000');
      // Lets the loading end.
      await pumpFor(tester, const Duration(seconds: 3));
      // Bina pays the same as you, so she still adjusts.
      expect(_texts(tester), ['85.00', '30.00', '85.00']);
      expect(_locked(tester), [1]);
    });

    testWidgets('shows the currency of the expense while it is loading',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final expense = await _createExpense(100, [], [],
          currency: 'USD', exchangeRate: 80);
      await bootToHome(tester);

      delaySplits(const Duration(seconds: 2));
      await _open(tester, expense.name,
          loading: const Duration(milliseconds: 500));
      final currency = find.byType(DropdownButton<String>);
      expect(tester.widget<DropdownButton<String>>(currency).value, 'USD');
      // What is typed in before the end of the loading stays.
      await _tapAndEnter(
          tester,
          find.descendant(
              of: find
                  .ancestor(
                      of: find.text('Exchange Rate:'),
                      matching: find.byType(Row))
                  .first,
              matching: find.byType(TextField)),
          '90');
      await _save(tester);

      _intercept = _untouched;
      final saved = await sl<TransactionRepository>().getById(expense.id!);
      expect(saved.originalCurrency, 'USD');
      expect(saved.amount, 9000);
    });

    for (final (what, path) in [
      ('splits', _splitsOfExpense),
      ('contacts', ApiConfig.contacts),
    ]) {
      testWidgets('does not delete the splits if the $what do not load',
          (WidgetTester tester) async {
        _usePhoneViewport(tester);
        final contacts = await _createContacts();
        final expense = await _createExpense(90, contacts, [30, 30],
            weight: 1, totalWeight: 3);
        await bootToHome(tester);

        _intercept = (request) async {
          if (request.method != 'GET' || !request.path.startsWith(path)) return;
          await Future.delayed(const Duration(seconds: 2));
          request.baseUrl = _deadServer;
        };
        await _openFromSearch(tester, expense.name);
        final description = '${expense.name} edited';
        await _tapAndEnter(tester, _descriptionField, description);
        // Lets the loading fail. Windows takes a while to refuse a connection.
        await pumpFor(tester, const Duration(seconds: 6));
        _intercept = _untouched;
        await tester.tap(_saveButton);
        await pumpFor(tester, const Duration(seconds: 2));
        var saved = await _savedSplits(expense.id!, contacts);
        expect(saved.map((s) => s.amount), [30, 30]);

        await waitFor(tester, find.text('Retry'));
        await tester.tap(find.text('Retry'));
        await waitFor(tester, find.byType(SegmentedButton<SplitMode>));
        expect(_shownAmounts(tester), ['30.00', '30.00', '30.00']);
        await _save(tester);
        saved = await _savedSplits(expense.id!, contacts);
        expect(saved.map((s) => s.amount), [30, 30]);
        expect((await sl<TransactionRepository>().getById(expense.id!)).name,
            description);
      });
    }

    for (final what in ['category', 'account']) {
      testWidgets('keeps the split when a new $what is added from there',
          (WidgetTester tester) async {
        _usePhoneViewport(tester);
        final contacts = await _createContacts();
        final expense = await _createExpense(90, contacts, [30, 30],
            weight: 1, totalWeight: 3);
        await bootToHome(tester);

        await _open(tester, expense.name);
        await _choose(tester, SplitMode.amount);
        await _enter(tester, 1, '40');
        expect(_texts(tester), ['25.00', '40', '25.00']);

        final picker = find.byKey(Key('add_${what}_picker'));
        final row =
            find.ancestor(of: picker, matching: find.byType(Row)).first;
        await tester.tap(
            find.descendant(of: row, matching: find.byIcon(Icons.add)));
        final dialog = find.byType(AlertDialog);
        await waitFor(tester, dialog);
        await pumpFor(tester, const Duration(milliseconds: 500));
        final name = 'E2E $what ${DateTime.now().microsecondsSinceEpoch}';
        await _tapAndEnter(
            tester,
            find
                .descendant(of: dialog, matching: find.byType(TextField))
                .first,
            name);
        await tester.tap(find.descendant(
            of: dialog, matching: find.widgetWithText(ElevatedButton, 'Add')));
        // Lets the dialog close, and the form load what it needs.
        await pumpFor(tester, const Duration(seconds: 2));
        expect(_texts(tester), ['25.00', '40', '25.00']);
        expect(_locked(tester), [1]);
        // The new one is selected.
        expect(find.descendant(of: picker, matching: find.text(name)),
            findsOneWidget);
        await _save(tester);

        final saved = await _savedSplits(expense.id!, contacts);
        expect(saved.map((s) => s.amount), [40, 25]);
        final after = await sl<TransactionRepository>().getById(expense.id!);
        if (what == 'category') {
          final all = await sl<CategoryRepository>().getAll();
          expect(after.categoryId, all.singleWhere((c) => c.name == name).id);
        } else {
          final all = await sl<AccountRepository>().getAllAccounts();
          expect(after.accountId, all.singleWhere((a) => a.name == name).id);
          // Other tests expect every expense to be in the same account.
          await sl<TransactionRepository>().deleteById(expense.id!);
          await sl<AccountRepository>().deleteAccount(after.accountId);
        }
      });
    }

    testWidgets('adds people to those who are in the split already',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts =
          await _createContacts(['Asha', 'Bina', 'Chitra', 'Dev']);
      final [asha, bina, chitra, dev] = contacts;
      final expense = await _createExpense(100, [asha, bina], [30, 20]);
      final before = await _savedSplits(expense.id!, [asha, bina]);
      await sl<SplitRepository>().settle(before.first.id!);
      await bootToHome(tester);

      await _open(tester, expense.name);
      expect(_texts(tester), ['50.00', '30.00', '20.00']);
      expect(_locked(tester), [1, 2]);
      await _pickContacts(tester, [chitra]);
      expect(_texts(tester), ['25.00', '30.00', '20.00', '25.00']);
      expect(_locked(tester), [1, 2]);

      // Whoever is unticked leaves.
      await _pickContacts(tester, [bina]);
      expect(_texts(tester), ['35.00', '30.00', '35.00']);
      expect(_locked(tester), [1]);

      // Whoever is not in the split has a chip.
      Finder chip(Contact c) => find.widgetWithText(ActionChip, c.name);
      expect(chip(asha), findsNothing);
      expect(chip(chitra), findsNothing);
      expect(chip(bina), findsOneWidget);
      await _addToSplit(tester, [dev]);
      expect(_texts(tester), ['23.34', '30.00', '23.33', '23.33']);
      await _save(tester);

      final after = await _savedSplits(expense.id!, [asha, chitra, dev]);
      expect(after.map((s) => s.amount), [30, 23.33, 23.33]);
      expect(after.map((s) => s.isSettled), [1, 0, 0]);
    });

    testWidgets('keeps the weights when people are added or leave',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts(['Asha', 'Bina', 'Chitra']);
      final [asha, bina, chitra] = contacts;
      final expense = await _createExpense(100, [asha, bina], [20, 20],
          weight: 1, totalWeight: 3);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await _choose(tester, SplitMode.weight);
      await _enter(tester, 0, '2');
      await _enter(tester, 1, '3');
      await _pickContacts(tester, [chitra]);
      expect(_texts(tester), ['2', '3', '1', '1']);
      await _pickContacts(tester, [bina]);
      expect(_texts(tester), ['2', '3', '1']);

      await _pickContacts(tester, [asha, chitra]);
      expect(find.byType(SegmentedButton<SplitMode>), findsNothing);
      await _save(tester);
      expect(await sl<SplitRepository>().getByTransactionId(expense.id!),
          isEmpty);
    });

    testWidgets('keeps who has paid back in a foreign currency',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      const share = 100 * 80 / 3;
      final expense = await _createExpense(100, contacts, [share, share],
          weight: 1, totalWeight: 3, currency: 'USD', exchangeRate: 80);
      final before = await _savedSplits(expense.id!, contacts);
      await sl<SplitRepository>().settle(before.first.id!);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await _choose(tester, SplitMode.amount);
      expect(_locked(tester), [1]);
      await _enter(tester, 2, '40');
      expect(_texts(tester), ['26.67', '33.33', '40']);
      await _save(tester);

      final after = await _savedSplits(expense.id!, contacts);
      expect(after.map((s) => (s.amount, s.isSettled)),
          [(before.first.amount, 1), (3200, 0)]);
    });

    testWidgets('keeps amounts that are no whole cents in a foreign currency',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(100, contacts, [2000, 3000],
          currency: 'USD', exchangeRate: 83.5);
      final before = await _savedSplits(expense.id!, contacts);
      await sl<SplitRepository>().settle(before.first.id!);
      await bootToHome(tester);

      // Only the description changes.
      await _open(tester, expense.name);
      expect(_texts(tester), ['40.12', '23.95', '35.93']);
      final description = '${expense.name} edited';
      await _tapAndEnter(tester, _descriptionField, description);
      await _save(tester);
      var after = await _savedSplits(expense.id!, contacts);
      expect(after.map((s) => (s.amount, s.isSettled)), [(2000, 1), (3000, 0)]);

      // Another amount is another debt.
      await _open(tester, description);
      await _enter(tester, 1, '23.96');
      await _save(tester);
      after = await _savedSplits(expense.id!, contacts);
      expect(after.first.amount, closeTo(23.96 * 83.5, 0.001));
      expect(after.map((s) => s.isSettled), [0, 0]);
    });

    testWidgets('knows who has paid back after a failed save',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, contacts, [30, 30],
          weight: 1, totalWeight: 3);
      final before = await _savedSplits(expense.id!, contacts);
      await sl<SplitRepository>().settle(before.first.id!);
      await bootToHome(tester);

      await _open(tester, expense.name);
      _intercept = (request) async {
        if (request.method == 'PUT') request.baseUrl = _deadServer;
      };
      await _expectRefused(tester,
          'Could not reach the server. Please check your connection.');

      _intercept = _untouched;
      await _choose(tester, SplitMode.amount);
      expect(_locked(tester), [1]);
      await _enter(tester, 2, '50');
      expect(_texts(tester), ['10.00', '30.00', '50']);
      await _save(tester);
      final after = await _savedSplits(expense.id!, contacts);
      expect(after.map((s) => s.amount), [30, 50]);
      expect(after.map((s) => s.isSettled), [1, 0]);
    });

    testWidgets('can open the history and leave it before it has loaded',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      await _createContacts([]);
      final expense = await _createExpense(90, [], []);
      await bootToHome(tester);
      await _open(tester, expense.name);

      for (final fails in [false, true]) {
        _intercept = (request) async {
          if (!request.path.endsWith('/history')) return;
          await Future.delayed(const Duration(seconds: 2));
          if (fails) request.baseUrl = _deadServer;
        };
        await tester.tap(find.byTooltip('History'));
        final page = find.byType(TransactionHistoryPage);
        await waitFor(tester, page);
        await pumpFor(tester, const Duration(milliseconds: 500));
        await tester.pageBack();
        // The answer arrives after the page is gone.
        await pumpFor(tester, const Duration(seconds: 4));
        expect(page, findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('says whose amount a lock belongs to',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(100, contacts, [70, 20]);
      await bootToHome(tester);

      await _open(tester, expense.name);
      await _enter(tester, 0, '20');
      expect(_locked(tester), [0, 2]);
      expect(tester.widget<IconButton>(_lock(0)).tooltip, contains('your'));
      expect(tester.widget<IconButton>(_lock(2)).tooltip,
          contains(contacts[1].name));
    });
  });

  group('While it is still loading,', () {
    _setUpIntercept();

    /// Leaves the page that [open] opens, before the requests for something
    /// under [path] are answered.
    Future<void> openAndLeave(WidgetTester tester, String path, Finder open,
        String title) async {
      _intercept = (request) => request.path.startsWith(path)
          ? Future.delayed(const Duration(seconds: 3))
          : Future.value();
      await tester.tap(open);
      await pumpFor(tester, const Duration(seconds: 1));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      await tester.pageBack();
      // The answer arrives after the page is gone.
      await pumpFor(tester, const Duration(seconds: 4));
      expect(open, findsOneWidget);
    }

    testWidgets('the page to pick contacts can be left',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      await _createContacts();
      final expense = await _createExpense(90, [], []);
      await bootToHome(tester);
      await _open(tester, expense.name);
      await openAndLeave(tester, ApiConfig.contacts,
          find.widgetWithText(TextButton, 'Add'), 'Select Contacts');
    });

    testWidgets('the page of a contact can be left',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final [asha] = await _createContacts(['Asha']);
      await _createExpense(90, [asha], [45]);
      await bootToHome(tester);
      await tester.tap(find.byTooltip('Splits'));
      await openAndLeave(tester, ApiConfig.splits,
          await _scrollToContact(tester, asha), asha.name);
    });

    for (final (title, path) in [
      ('Accounts', ApiConfig.accounts),
      ('Categories', ApiConfig.categories),
      ('Contacts', ApiConfig.contacts),
    ]) {
      testWidgets('the page $title in the settings can be left',
          (WidgetTester tester) async {
        _usePhoneViewport(tester);
        await bootToHome(tester);
        await tester.tap(find.byTooltip('Settings'));
        final entry = find.text(title);
        await waitFor(tester, entry);
        await pumpFor(tester, const Duration(milliseconds: 500));
        await openAndLeave(tester, path, entry, title);
      });
    }
  });

  // The backend keeps the space, and the circle shows the first letter.
  group('A contact whose name starts with a space is shown', () {
    Future<void> expectRow(
        WidgetTester tester, String name, String initial) async {
      await tester.scrollUntilVisible(find.text(name), 500,
          scrollable: find.byType(Scrollable).last);
      expect(
          find.descendant(
              of: find.widgetWithText(ListTile, name),
              matching: find.text(initial)),
          findsOneWidget);
    }

    testWidgets('on the page Contacts', (WidgetTester tester) async {
      final [asha] = await _createContacts([' Asha']);
      addTearDown(() => sl<ContactRepository>().delete(asha.id!));
      _usePhoneViewport(tester);
      await bootToHome(tester);
      await tester.tap(find.byTooltip('Settings'));
      await waitFor(tester, find.text('Contacts'));
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(find.text('Contacts'));
      await waitFor(tester, find.byType(ListTile));
      await pumpFor(tester, const Duration(milliseconds: 500));
      await expectRow(tester, asha.name, 'A');
    });

    testWidgets('where a contact is added to a split',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final [asha] = await _createContacts([' Asha']);
      addTearDown(() => sl<ContactRepository>().delete(asha.id!));
      await bootToHome(tester);
      await tester.tap(find.byKey(const Key('home_add_button')));

      final chip = find.widgetWithText(ActionChip, asha.name);
      await waitFor(tester, chip);
      expect(
          find.descendant(of: chip, matching: find.text('A')), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Add'));
      final search = find.widgetWithText(TextField, 'Search Contacts');
      await waitFor(tester, search);
      await pumpFor(tester, const Duration(milliseconds: 500));
      await _tapAndEnter(tester, search, asha.name.trim());
      await pumpFor(tester, const Duration(milliseconds: 300));
      await expectRow(tester, asha.name, 'A');
      await tester.tap(find.byType(Checkbox));
      await pumpFor(tester, const Duration(milliseconds: 300));
      expect(
          find.descendant(
              of: find.widgetWithText(Chip, asha.name),
              matching: find.text('A')),
          findsOneWidget);
    });
  });

  group('After a failed load', () {
    _setUpIntercept();

    /// Lets every request for something under [path] fail, but not so fast that
    /// nobody sees the page loading.
    void breakLoading(String path) => _intercept = (request) async {
          if (!request.path.startsWith(path)) return;
          await Future.delayed(const Duration(seconds: 1));
          request.baseUrl = _deadServer;
        };
    final retry = find.text('Retry');

    /// Waits for the error, and for the page around it to finish opening.
    Future<void> waitForError(WidgetTester tester) async {
      await waitFor(tester, retry, timeout: const Duration(seconds: 10));
      await pumpFor(tester, const Duration(milliseconds: 500));
    }

    testWidgets('the Splits page says so, and can be tried again',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final [asha] = await _createContacts(['Asha']);
      await _createExpense(90, [asha], [45]);
      await bootToHome(tester);

      breakLoading(ApiConfig.splits);
      await tester.tap(find.byTooltip('Splits'));
      await waitForError(tester);
      expect(find.text('No Splits Available'), findsNothing);
      expect(find.byType(LoadErrorView), findsOneWidget);

      _intercept = _untouched;
      await tester.tap(retry);
      await _scrollToContact(tester, asha);

      // The list stays when it cannot be loaded again.
      breakLoading(ApiConfig.contacts);
      final list = find.descendant(
          of: find.byType(SplitPage), matching: find.byType(Scrollable));
      tester.state<ScrollableState>(list).position.jumpTo(0);
      await tester.pump();
      final shown = tester.widgetList(find.byType(ListTile)).length;
      await tester.drag(list, const Offset(0, 400));
      await waitFor(
          tester,
          find.text(
              'Could not reach the server. Please check your connection.'),
          timeout: const Duration(seconds: 10));
      expect(find.byType(ListTile), findsNWidgets(shown));
      // Lets the message close.
      await pumpFor(tester, const Duration(seconds: 5));
    });

    testWidgets('the page to pick contacts can be left, or tried again',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final contacts = await _createContacts();
      final expense = await _createExpense(90, [], []);
      await bootToHome(tester);
      await _open(tester, expense.name);

      breakLoading(ApiConfig.contacts);
      final add = find.widgetWithText(TextButton, 'Add');
      await tester.tap(add);
      await waitForError(tester);
      await tester.pageBack();
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(_saveButton, findsOneWidget);

      await tester.tap(add);
      await waitForError(tester);
      await tester.tap(retry);
      await tester.pump();
      expect(retry, findsNothing);
      await waitForError(tester);

      _intercept = _untouched;
      await tester.tap(retry);
      await _tickContacts(tester, contacts);
      expect(_shownAmounts(tester), ['30.00', '30.00', '30.00']);
    });

    testWidgets('the page of a contact can be left, or tried again',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final [asha] = await _createContacts(['Asha']);
      final expense = await _createExpense(90, [asha], [45]);
      await bootToHome(tester);
      await tester.tap(find.byTooltip('Splits'));
      final contact = await _scrollToContact(tester, asha);

      breakLoading(ApiConfig.splits);
      await tester.tap(contact);
      await waitForError(tester);
      expect(find.text(asha.name), findsOneWidget);
      await tester.pageBack();
      await pumpFor(tester, const Duration(milliseconds: 500));

      await tester.tap(contact);
      await waitForError(tester);

      _intercept = _untouched;
      await tester.tap(retry);
      final row = find.widgetWithText(ListTile, expense.name);
      await waitFor(tester, row);
      expect(find.descendant(of: row, matching: find.text('Pending')),
          findsOneWidget);
      await tester.tap(row);
      await waitFor(
          tester, find.descendant(of: row, matching: find.text('Settled')));
      final [split] = await _savedSplits(expense.id!, [asha]);
      expect(split.isSettled, 1);
    });
  });

  group('On the page of a contact,', () {
    _setUpIntercept();

    /// Lets the second of the next changes fail, and with [andLoading] also
    /// everything that is loaded after it.
    void failAfterFirstChange({required bool andLoading}) {
      var changes = 0;
      _intercept = (request) async {
        final isChange = request.method == 'PATCH';
        if (isChange) changes++;
        if (changes > 1 && (isChange || andLoading)) {
          request.baseUrl = _deadServer;
        }
      };
    }

    /// Expects the page to show what the backend has: [settled] of the three
    /// splits of [contact] are settled.
    Future<void> expectSettled(
        WidgetTester tester, Contact contact, int settled) async {
      await waitFor(tester, find.text('Settled'),
          timeout: const Duration(seconds: 10));
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Settled'), findsNWidgets(settled));
      expect(find.text('Pending'), findsNWidgets(3 - settled));

      final unsettled =
          await sl<SplitRepository>().getUnsettledByContactId(contact.id!);
      expect(unsettled, hasLength(3 - settled));
      final due = unsettled.fold(0.0, (sum, split) => sum + split.amount);
      final total = find.widgetWithText(ListTile, 'Total Amount Due');
      expect(
          find.descendant(
              of: total,
              matching: due > 0
                  ? find.text(CommonUtil.toCurrency(due))
                  : find.byIcon(Icons.check)),
          findsOneWidget);
    }

    Future<void> pressButton(WidgetTester tester, String label) =>
        tester.tap(find.widgetWithText(ElevatedButton, label));

    Future<void> chooseInMenu(WidgetTester tester, String label) async {
      await tester.tap(find.byIcon(Icons.more_vert));
      await waitFor(tester, find.text(label));
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((w) => w is PopupMenuItem)));
      await pumpFor(tester, const Duration(milliseconds: 500));
    }

    for (final (where, choose, settle, unsettle) in [
      ('buttons', pressButton, 'Settle', 'Unsettle'),
      ('menu', chooseInMenu, 'Settle All', 'Unsettle All'),
    ]) {
      testWidgets('the $where show what got settled if a request fails',
          (WidgetTester tester) async {
        _usePhoneViewport(tester);
        final [asha] = await _createContacts(['Asha']);
        for (final amount in [10.0, 20.0, 40.0]) {
          await _createExpense(90, [asha], [amount]);
        }
        await bootToHome(tester);
        await tester.tap(find.byTooltip('Splits'));
        await tester.tap(await _scrollToContact(tester, asha));
        await waitFor(tester, find.text('Pending'));
        await pumpFor(tester, const Duration(milliseconds: 500));

        final error = find.text(
            'Could not reach the server. Please check your connection.');
        failAfterFirstChange(andLoading: false);
        await choose(tester, settle);
        await waitFor(tester, error, timeout: const Duration(seconds: 10));
        _intercept = _untouched;
        await expectSettled(tester, asha, 1);
        // Lets the message close.
        await pumpFor(tester, const Duration(seconds: 5));

        await choose(tester, settle);
        await pumpFor(tester, const Duration(seconds: 2));
        await expectSettled(tester, asha, 3);

        failAfterFirstChange(andLoading: true);
        await choose(tester, unsettle);
        await waitFor(tester, error, timeout: const Duration(seconds: 10));
        _intercept = _untouched;
        await expectSettled(tester, asha, 2);
        await pumpFor(tester, const Duration(seconds: 5));
      });

      testWidgets('the $where leave a payment from before as it is',
          (WidgetTester tester) async {
        _usePhoneViewport(tester);
        final [asha] = await _createContacts(['Asha']);
        final paid = await _createExpense(90, [], []);
        await sl<SplitRepository>().create(Split()
          ..transactionId = paid.id!
          ..contactId = asha.id
          ..amount = 45
          ..isSettled = 1
          ..settledAt = DateTime.utc(2026, 1, 5, 10));
        final paidAt = await _paidAt(paid.id!, asha);
        expect(paidAt, startsWith('2026-01-05'));
        for (final amount in [10.0, 20.0]) {
          await _createExpense(90, [asha], [amount]);
        }
        await bootToHome(tester);
        await tester.tap(find.byTooltip('Splits'));
        await tester.tap(await _scrollToContact(tester, asha));
        await waitFor(tester, find.text('Pending'));
        await pumpFor(tester, const Duration(milliseconds: 500));

        var changes = 0;
        _intercept = (request) async {
          if (request.method == 'PATCH') changes++;
        };
        await choose(tester, settle);
        await pumpFor(tester, const Duration(seconds: 2));
        await expectSettled(tester, asha, 3);
        expect(await _paidAt(paid.id!, asha), paidAt);
        // The app does not even ask to settle that one again.
        expect(changes, 2);
      });
    }

    testWidgets('a split can be read even if its expense does not load',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final [asha] = await _createContacts(['Asha']);
      await _createExpense(90, [asha], [45]);
      await bootToHome(tester);
      await tester.tap(find.byTooltip('Splits'));
      final contact = await _scrollToContact(tester, asha);

      _intercept = (request) async {
        if (request.path.startsWith(ApiConfig.transactions)) {
          request.baseUrl = _deadServer;
        }
      };
      await tester.tap(contact);
      await waitFor(tester, find.text('Pending'),
          timeout: const Duration(seconds: 10));
      expect(find.text('?'), findsOneWidget);
    });

    testWidgets('a tap on a split says so if it cannot be changed',
        (WidgetTester tester) async {
      _usePhoneViewport(tester);
      final [asha] = await _createContacts(['Asha']);
      final expense = await _createExpense(90, [asha], [45]);
      await bootToHome(tester);
      await tester.tap(find.byTooltip('Splits'));
      await tester.tap(await _scrollToContact(tester, asha));
      final row = find.widgetWithText(ListTile, expense.name);
      await waitFor(tester, row);
      await pumpFor(tester, const Duration(milliseconds: 500));

      for (final (before, after) in [
        ('Pending', 'Settled'),
        ('Settled', 'Pending'),
      ]) {
        Finder state(String text) =>
            find.descendant(of: row, matching: find.text(text));

        // Without a connection, the splits cannot be loaded again either.
        _intercept = (request) async => request.baseUrl = _deadServer;
        await tester.tap(row);
        await waitFor(
            tester,
            find.text(
                'Could not reach the server. Please check your connection.'),
            timeout: const Duration(seconds: 10));
        expect(state(before), findsOneWidget);
        // Lets the message close.
        await pumpFor(tester, const Duration(seconds: 5));
        expect(find.byType(CircularProgressIndicator), findsNothing);

        _intercept = _untouched;
        await tester.tap(row);
        await waitFor(tester, state(after));
        await pumpFor(tester, const Duration(milliseconds: 500));
        final [split] = await _savedSplits(expense.id!, [asha]);
        expect(split.isSettled, after == 'Settled' ? 1 : 0);
      }
    });
  });
}
