import 'dart:math';

import 'package:flutter/material.dart';
import 'package:tracko/Utils/enums.dart';

/// How wide the amounts next to the names of a split are, so that they are
/// below each other in columns.
class SplitColumns {
  static const valueStyle =
      TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
  static const double fieldPadding = 8;
  static const fieldBorder = OutlineInputBorder();
  static const lockSize = Size(40, 36);

  /// The least room for a name next to the amounts. With less than that, the
  /// amounts go below the name.
  static const double _minNameWidth = 80;
  static const double _avatarWidth = 32 + 10;

  final SplitMode mode;

  /// Of the field to type a weight or an amount in.
  final double field;

  /// Of the text that says what somebody pays.
  final double share;

  const SplitColumns._(this.mode, this.field, this.share);

  /// Wide enough for the longest of [fieldTexts] and [shareTexts].
  factory SplitColumns.fit(
    BuildContext context, {
    required SplitMode mode,
    required Iterable<String> fieldTexts,
    required Iterable<String> shareTexts,
  }) {
    final field = switch (mode) {
      SplitMode.equal => 0.0,
      SplitMode.weight => 56.0,
      SplitMode.amount => max(
          96.0,
          // With room for the cursor.
          _widest(context, fieldTexts, Theme.of(context).textTheme.bodyLarge) +
              2 * (fieldPadding + fieldBorder.gapPadding) +
              4),
    };
    final share = mode == SplitMode.amount
        ? 0.0
        : max(96.0,
            _widest(context, shareTexts, DefaultTextStyle.of(context).style));
    return SplitColumns._(mode, field, share);
  }

  static double _widest(
      BuildContext context, Iterable<String> texts, TextStyle? base) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var widest = 0.0;
    for (final text in texts) {
      painter.text = TextSpan(text: text, style: base?.merge(valueStyle));
      painter.layout();
      widest = max(widest, painter.width);
    }
    painter.dispose();
    return widest.ceilToDouble();
  }

  /// Whether a row of this [width] has too little room for a name as well.
  bool isTooNarrow(double width) {
    final gaps = switch (mode) {
      SplitMode.equal => 8,
      SplitMode.weight => 8 + 8,
      SplitMode.amount => lockSize.width,
    };
    return width - _avatarWidth - gaps - field - share < _minNameWidth;
  }
}
