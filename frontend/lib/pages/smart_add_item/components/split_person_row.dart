import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/initials_avatar.dart';
import 'package:tracko/pages/smart_add_item/components/split_columns.dart';

/// One person of a split: who it is, what they pay, and the field to change it.
class SplitPersonRow extends StatelessWidget {
  /// The place in the split. You are 0.
  final int index;
  final String name;
  final String? phoneNo;
  final SplitMode mode;
  final SplitColumns columns;
  final TextEditingController valueController;
  final double share;
  final String currencySymbol;
  final VoidCallback onValueChanged;

  /// Whether the amount stays when another one changes.
  final bool isFixed;
  final VoidCallback onRelease;

  const SplitPersonRow({
    super.key,
    required this.index,
    required this.name,
    required this.phoneNo,
    required this.mode,
    required this.columns,
    required this.valueController,
    required this.share,
    required this.currencySymbol,
    required this.onValueChanged,
    required this.isFixed,
    required this.onRelease,
  });

  /// What the text next to the field says.
  static String shareText(String currencySymbol, double share) =>
      "$currencySymbol ${share.toStringAsFixed(2)}";

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).dividerColor.withOpacity(0.08),
            width: 0.5,
          ),
        ),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final isStacked = columns.isTooNarrow(constraints.maxWidth);
        // The same widgets either way. The field would otherwise lose the focus
        // when a long amount is typed in.
        return Flex(
          direction: isStacked ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment:
              isStacked ? CrossAxisAlignment.end : CrossAxisAlignment.center,
          children: [
            Flexible(
              flex: isStacked ? 0 : 1,
              fit: FlexFit.tight,
              child: _person(context),
            ),
            Padding(
              padding: EdgeInsets.only(top: isStacked ? 4 : 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: _values(context),
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _person(BuildContext context) {
    final phoneNo = this.phoneNo ?? '';
    return Row(
      children: [
        InitialsAvatar(name),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              if (phoneNo.isNotEmpty)
                Text(
                  phoneNo,
                  style: TextStyle(
                      fontSize: 12, color: Theme.of(context).hintColor),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _values(BuildContext context) => [
        if (isFixed)
          _lock(context)
        else if (mode == SplitMode.amount)
          // As high as a lock, or the rows below would move when one appears.
          SizedBox(width: 8, height: SplitColumns.lockSize.height)
        else if (mode == SplitMode.weight)
          const SizedBox(width: 8),
        if (mode != SplitMode.equal) _valueField(),
        if (mode != SplitMode.amount) ...[
          const SizedBox(width: 8),
          SizedBox(
            width: columns.share,
            child: Text(shareText(currencySymbol, share),
                textAlign: TextAlign.end, style: SplitColumns.valueStyle),
          ),
        ],
      ];

  Widget _lock(BuildContext context) {
    return IconButton(
      key: Key('split_lock_$index'),
      icon: const Icon(Icons.lock_outline, size: 18),
      color: Theme.of(context).primaryColor,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tight(SplitColumns.lockSize),
      style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      tooltip: index == 0
          ? "Adjust your amount automatically"
          : "Adjust the amount of $name automatically",
      onPressed: onRelease,
    );
  }

  Widget _valueField() {
    final isWeight = mode == SplitMode.weight;
    return SizedBox(
      width: columns.field,
      child: Semantics(
        label: isWeight ? "Weight of $name" : "Amount of $name",
        child: TextField(
          key: Key('split_value_$index'),
          controller: valueController,
          onChanged: (_) => onValueChanged(),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          textAlign: TextAlign.end,
          style: SplitColumns.valueStyle,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.all(SplitColumns.fieldPadding),
            border: SplitColumns.fieldBorder,
            hintText: isWeight ? "0" : share.toStringAsFixed(2),
          ),
        ),
      ),
    );
  }
}
