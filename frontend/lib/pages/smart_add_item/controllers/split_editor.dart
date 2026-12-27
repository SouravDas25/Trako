import 'dart:math';

import 'package:flutter/material.dart' hide Split;
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/models/split.dart';
import 'package:tracko/models/transaction.dart';

/// Who an expense is split with, and what each of them pays.
///
/// Listeners are told when a person, the mode or a value changes.
class SplitEditor extends ChangeNotifier {
  /// Holds the total to divide.
  final TextEditingController _totalController;

  SplitEditor(this._totalController);

  /// Without you.
  Set<Contact> people = {};
  SplitMode mode = SplitMode.equal;

  /// The weight or the amount of each person, depending on [mode]. You come
  /// first, then [people] in order.
  List<TextEditingController> valueControllers = [];

  /// The amounts that were typed in, in cents and oldest first. You are null.
  final Map<Contact?, int> _typedAmounts = {};

  /// How those without a typed amount share the rest. Equally, if empty.
  final Map<Contact?, double> _restWeights = {};

  /// What the backend has, by contact. Kept here, because a save replaces the
  /// splits of the transaction even if it fails.
  Map<int?, Split> _storedSplits = {};

  /// Takes over who the transaction is split with, and how.
  void read(Transaction transaction) {
    people = Set<Contact>.from(transaction.contacts);
    _storedSplits = {for (final s in transaction.splits) s.contactId: s};
    final splits =
        people.map((c) => _storedSplits[c.id]).whereType<Split>().toList();

    mode = SplitMode.equal;
    _typedAmounts.clear();
    _restWeights.clear();
    var values = <String>[];
    if (splits.isNotEmpty && splits.length == people.length) {
      final total = splits.first.totalWeight;
      final equalShare = transaction.amount / (splits.length + 1);
      if (total != null &&
          splits.every((s) => s.weight != null && s.totalWeight == total)) {
        final weights = splits.map((s) => s.weight!).toList();
        weights.insert(0, max(0, total - weights.reduce((a, b) => a + b)));
        if (weights.any((w) => (w - 1).abs() > 0.001)) {
          mode = SplitMode.weight;
          values = weights.map(_weightText).toList();
        }
      } else if (splits.any((s) => (s.amount - equalShare).abs() >= 0.01)) {
        // Splits are stored in the base currency.
        final rate = transaction.exchangeRate ?? 1.0;
        mode = SplitMode.amount;
        final amounts = splits.map((s) => _cents(s.amount / rate)).toList();
        // Another total may have been typed in already.
        final yours =
            _cents(transaction.amount / rate) - amounts.reduce((a, b) => a + b);
        for (final (i, contact) in people.indexed) {
          // Whoever pays the same as you shared the rest with you.
          if ((amounts[i] - yours).abs() > 1 || _isSettled(contact)) {
            _typedAmounts[contact] = amounts[i];
          }
        }
      }
    }
    _setValues(values);
    _showBalancedAmounts();
  }

  bool _isSettled(Contact contact) => _storedSplits[contact.id]?.isSettled == 1;

  static String _weightText(double weight) =>
      weight.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  static int _cents(double amount) => (amount * 100).round();

  static String _amountText(int cents) =>
      cents > 0 ? (cents / 100).toStringAsFixed(2) : '';

  double get _total => CommonUtil.parseAmount(_totalController.text);

  int get _totalCents => _cents(_total);

  /// The typed amounts that stay as they are, oldest first. One person always
  /// has to be left to take the rest, and a lower total can leave too little. The
  /// oldest amounts then give way.
  Map<Contact?, int> _fixedAmounts() {
    var rest = _totalCents;
    final fixed = <MapEntry<Contact?, int>>[];
    for (final typed in _typedAmounts.entries.toList().reversed) {
      if (fixed.length == people.length) break;
      if (typed.value > rest) continue;
      fixed.add(typed);
      rest -= typed.value;
    }
    return Map.fromEntries(fixed.reversed);
  }

  /// What each person pays in [SplitMode.amount], in cents. Always adds up to
  /// the total: whoever has no fixed amount shares what the others leave.
  List<int> _balancedAmounts() {
    final everyone = <Contact?>[null, ...people];
    final fixed = _fixedAmounts();
    var rest = _totalCents - fixed.values.fold<int>(0, (a, b) => a + b);
    var weights = {
      for (final person in everyone)
        if (!fixed.containsKey(person)) person: _restWeights[person] ?? 1.0
    };
    if (weights.values.every((w) => w == 0)) {
      weights = weights.map((person, _) => MapEntry(person, 1.0));
    }
    var weightLeft = weights.values.fold(0.0, (a, b) => a + b);
    return everyone.map((person) {
      final weight = weights[person];
      if (weight == null) return fixed[person]!;
      // Rounded up, so the odd cent goes to whoever comes first.
      final share = weightLeft > 0
          ? min(rest, (rest * weight / weightLeft - 1e-6).ceil())
          : 0;
      rest -= share;
      weightLeft -= weight;
      return share;
    }).toList();
  }

  /// Lets the amounts follow a new total.
  void onTotalChanged() => _showBalancedAmounts();

  /// Writes the balanced amounts into the fields, except the one at [typingIn].
  void _showBalancedAmounts({int? typingIn}) {
    // Without a total there is nothing to divide yet.
    if (mode != SplitMode.amount || _totalCents == 0) return;
    for (final (i, cents) in _balancedAmounts().indexed) {
      final text = _amountText(cents);
      if (i != typingIn && valueControllers[i].text != text) {
        valueControllers[i].text = text;
      }
    }
  }

  /// The weight or amount of somebody for whom nothing is typed in yet.
  String get _newValue => mode == SplitMode.weight ? '1' : '';

  /// Replaces the split fields. People beyond the end of [values] start afresh.
  void _setValues(List<String> values) {
    for (final controller in valueControllers) {
      controller.dispose();
    }
    valueControllers = List.generate(
        people.length + 1,
        (i) => TextEditingController(
            text: i < values.length ? values[i] : _newValue));
  }

  /// What each person pays, in the currency of the amount field. You come first,
  /// then [people] in order.
  List<double> get shares {
    final total = _total;
    final values = valueControllers
        .map((c) => CommonUtil.parseAmount(c.text))
        .toList();
    switch (mode) {
      case SplitMode.equal:
        return List.filled(values.length, total / values.length);
      case SplitMode.weight:
        final totalWeight = values.reduce((a, b) => a + b);
        return values
            .map((w) => totalWeight > 0 ? total * w / totalWeight : 0.0)
            .toList();
      case SplitMode.amount:
        return _balancedAmounts().map((cents) => cents / 100).toList();
    }
  }

  void setMode(SplitMode newMode) {
    if (newMode == mode) return;
    _typedAmounts.clear();
    _restWeights.clear();
    if (newMode == SplitMode.amount) {
      // Amounts start from what everyone pays now.
      final current = shares;
      for (var i = 0; i < current.length; i++) {
        final person = _personAt(i);
        if (mode == SplitMode.weight) {
          _restWeights[person] =
              CommonUtil.parseAmount(valueControllers[i].text);
        }
        // Whoever has paid back should not owe something else.
        if (person != null && _isSettled(person) && current[i] > 0) {
          _typedAmounts[person] = _cents(current[i]);
        }
      }
    }
    mode = newMode;
    _setValues([]);
    _showBalancedAmounts();
    notifyListeners();
  }

  Contact? _personAt(int index) =>
      index == 0 ? null : people.elementAt(index - 1);

  /// Whether the amount at [index] stays as it is when another one changes.
  bool isFixed(int index) =>
      mode == SplitMode.amount &&
      _fixedAmounts().containsKey(_personAt(index));

  /// Lets the amount at [index] follow the others again.
  void release(int index) {
    _typedAmounts.remove(_personAt(index));
    _showBalancedAmounts();
    notifyListeners();
  }

  /// Takes over what was typed into the split field at [index].
  void onValueChanged(int index) {
    if (mode == SplitMode.amount) _fixAmount(index);
    notifyListeners();
  }

  void _fixAmount(int index) {
    final person = _personAt(index);
    final field = valueControllers[index];
    var cents = _cents(CommonUtil.parseAmount(field.text));
    // Removed first, so that it becomes the newest.
    _typedAmounts.remove(person);
    if (_totalCents > 0) {
      final others = _fixedAmounts();
      if (field.text.isNotEmpty && others.length == people.length) {
        // Everyone else is fixed, but somebody has to take the rest.
        others.remove(others.keys.first);
      }
      _typedAmounts
        ..clear()
        ..addAll(others);
      final left = _totalCents - others.values.fold<int>(0, (a, b) => a + b);
      if (cents > left) {
        cents = left;
        final text = (left / 100).toStringAsFixed(2);
        field.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length));
      }
    }
    // An emptied field follows the others again.
    if (field.text.isNotEmpty) _typedAmounts[person] = cents;
    _showBalancedAmounts(typingIn: index);
  }

  /// Throws if somebody has nothing to pay.
  void check() {
    final shares = this.shares;
    for (final (i, contact) in people.indexed) {
      if (shares[i + 1] <= 0) {
        throw Exception("${contact.name} has nothing to pay in the split");
      }
    }
  }

  /// What [contact] owes in the base currency when they pay [share].
  double _owedAmount(Contact contact, double share, double exchangeRate) {
    final owed = share * exchangeRate;
    final stored = _storedSplits[contact.id]?.amount;
    if (stored == null) return owed;
    // Typed amounts are rounded to a cent of the expense's currency. Whoever
    // still pays the same there owes what is stored.
    final isRounded = mode == SplitMode.amount || _isSettled(contact);
    final isSame = (owed - stored).abs() < 0.005 * exchangeRate + 1e-6;
    return isRounded && isSame ? stored : owed;
  }

  /// The splits to save, in the base currency.
  List<Split> build(double exchangeRate) {
    final shares = this.shares;
    // An equal split is one where everyone weighs the same.
    final weights = mode == SplitMode.equal
        ? List.filled(shares.length, 1.0)
        : valueControllers
            .map((c) => CommonUtil.parseAmount(c.text))
            .toList();
    final hasWeights = mode != SplitMode.amount;
    return [
      for (final (i, contact) in people.indexed)
        Split()
          ..contactId = contact.id
          ..contact = contact
          ..amount = _owedAmount(contact, shares[i + 1], exchangeRate)
          ..weight = hasWeights ? weights[i + 1] : null
          ..totalWeight = hasWeights ? weights.reduce((a, b) => a + b) : null
    ];
  }

  void add(Contact contact) {
    if (!people.contains(contact)) {
      people.add(contact);
      valueControllers.add(TextEditingController(text: _newValue));
      _showBalancedAmounts();
      notifyListeners();
    }
  }

  void sync(List<Contact> contacts) {
    final values = {
      for (final (i, contact) in people.indexed)
        contact: valueControllers[i + 1].text
    };
    final yours = valueControllers.first.text;
    people = Set<Contact>.from(contacts);
    _setValues(
        [yours, ...people.map((c) => values[c] ?? _newValue)]);
    _typedAmounts.removeWhere((c, _) => c != null && !people.contains(c));
    if (people.isEmpty) setMode(SplitMode.equal);
    _showBalancedAmounts();
    notifyListeners();
  }

  void remove(Contact contact, int index) {
    people.remove(contact);
    // You are 0, and stay.
    if (index > 0 && index < valueControllers.length) {
      valueControllers.removeAt(index).dispose();
    }
    _typedAmounts.remove(contact);
    if (people.isEmpty) setMode(SplitMode.equal);
    _showBalancedAmounts();
    notifyListeners();
  }

  /// Splits with nobody.
  void clear() {
    people.clear();
    _typedAmounts.clear();
    mode = SplitMode.equal;
    _setValues([]);
    notifyListeners();
  }

  @override
  void dispose() {
    for (final controller in valueControllers) {
      controller.dispose();
    }
    super.dispose();
  }
}
