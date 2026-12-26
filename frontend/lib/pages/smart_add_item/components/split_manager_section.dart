import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/models/contact.dart';

class SplitManagerSection extends StatelessWidget {
  /// Whether it is still unknown who is in the split.
  final bool isLoading;
  final List<Contact> frequentSplitters;
  final Set<Contact> splitList;
  final SplitMode mode;

  /// Both have you first, then [splitList] in order.
  final List<TextEditingController> valueControllers;
  final List<double> shares;
  final String currencySymbol;
  final Function onCallSplitPage;
  final Function(Contact) onAddSplit;
  final Function(Contact, int) onDeleteSplit;
  final Function(SplitMode) onModeChanged;
  final Function(int index) onValueChanged;

  /// Whether the amount at an index stays when another one changes.
  final bool Function(int index) isFixed;
  final Function(int index) onRelease;

  const SplitManagerSection({
    Key? key,
    required this.isLoading,
    required this.frequentSplitters,
    required this.splitList,
    required this.mode,
    required this.valueControllers,
    required this.shares,
    required this.currencySymbol,
    required this.onCallSplitPage,
    required this.onAddSplit,
    required this.onDeleteSplit,
    required this.onModeChanged,
    required this.onValueChanged,
    required this.isFixed,
    required this.onRelease,
  }) : super(key: key);

  Widget _valueField(int index, String name) {
    final isWeight = mode == SplitMode.weight;
    return SizedBox(
      width: isWeight ? 56 : 96,
      child: Semantics(
        label: isWeight ? "Weight of $name" : "Amount of $name",
        child: TextField(
          key: Key('split_value_$index'),
          controller: valueControllers[index],
          onChanged: (_) => onValueChanged(index),
          keyboardType: TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          textAlign: TextAlign.end,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: OutlineInputBorder(),
            hintText: isWeight ? "0" : shares[index].toStringAsFixed(2),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final contactsList = splitList.toList(growable: false);
    final hasSplits = !isLoading && contactsList.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.call_split,
                    size: 16, color: Theme.of(context).hintColor),
                SizedBox(width: 6),
                Text(
                  "Splits",
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).hintColor,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
            TextButton.icon(
              icon: Icon(Icons.person_add_outlined, size: 18),
              label: Text("Add"),
              onPressed: isLoading ? null : () => onCallSplitPage(),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).primaryColor,
              ),
            ),
          ],
        ),
        if (frequentSplitters.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: frequentSplitters
                  .map((Contact contact) => Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: ActionChip(
                          avatar: CircleAvatar(
                            radius: 14,
                            backgroundColor: Theme.of(context).primaryColor,
                            child: Text(
                              CommonUtil.getInitials(contact.name),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 10,
                              ),
                            ),
                          ),
                          label: Text(contact.name, style: TextStyle(fontSize: 12)),
                          backgroundColor: Theme.of(context).cardColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                                color: Theme.of(context)
                                    .dividerColor
                                    .withOpacity(0.1)),
                          ),
                          onPressed: () => onAddSplit(contact),
                        ),
                      ))
                  .toList(),
            ),
          ),
          SizedBox(height: 8),
        ],
        if (isLoading)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (!hasSplits && frequentSplitters.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.group_outlined,
                    size: 16,
                    color: Theme.of(context).hintColor.withOpacity(0.4)),
                SizedBox(width: 6),
                Text(
                  "No splits yet",
                  style: TextStyle(
                    color: Theme.of(context).hintColor.withOpacity(0.6),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        if (hasSplits) ...[
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<SplitMode>(
              showSelectedIcon: false,
              style: ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                for (final m in SplitMode.values)
                  ButtonSegment(value: m, label: Text(m.label)),
              ],
              selected: {mode},
              onSelectionChanged: (selection) => onModeChanged(selection.first),
            ),
          ),
          SizedBox(height: 4),
          ListView.builder(
            physics: NeverScrollableScrollPhysics(),
            shrinkWrap: true,
            itemCount: contactsList.length + 1, // +1 for "You" row
            itemBuilder: (context, int index) {
              final share = shares[index];
              final isYouRow = index == 0;
              final Contact? element =
                  isYouRow ? null : contactsList[index - 1];
              final name = isYouRow ? "You" : (element?.name ?? '');

              return Slidable(
                enabled: !isYouRow,
                endActionPane: ActionPane(
                  motion: ScrollMotion(),
                  children: [
                    SlidableAction(
                      onPressed: (context) {
                        if (!isYouRow && element != null) {
                          onDeleteSplit(element, index);
                        }
                      },
                      backgroundColor: Theme.of(context).colorScheme.error,
                      foregroundColor: Theme.of(context).colorScheme.onError,
                      icon: Icons.delete,
                    ),
                  ],
                ),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Theme.of(context).dividerColor.withOpacity(0.08),
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: Theme.of(context).primaryColor,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              CommonUtil.getInitials(name),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600),
                              ),
                              if (!isYouRow &&
                                  element?.phoneNo != null &&
                                  element!.phoneNo!.isNotEmpty)
                                Text(
                                  element.phoneNo!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context).hintColor,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (isFixed(index))
                          IconButton(
                            key: Key('split_lock_$index'),
                            icon: Icon(Icons.lock_outline, size: 18),
                            color: Theme.of(context).primaryColor,
                            padding: EdgeInsets.zero,
                            // No higher than the field, or the rows below would
                            // move while an amount is typed in.
                            constraints: BoxConstraints.tightFor(
                                width: 40, height: 36),
                            style: IconButton.styleFrom(
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap),
                            tooltip: isYouRow
                                ? "Adjust your amount automatically"
                                : "Adjust the amount of $name automatically",
                            onPressed: () => onRelease(index),
                          )
                        else if (mode != SplitMode.equal)
                          SizedBox(width: 8),
                        if (mode != SplitMode.equal) ...[
                          _valueField(index, name),
                        ],
                        if (mode != SplitMode.amount) ...[
                          SizedBox(width: 8),
                          // Wide enough to keep the weights in one column.
                          ConstrainedBox(
                            constraints: BoxConstraints(minWidth: 96),
                            child: Text(
                              "$currencySymbol ${share.toStringAsFixed(2)}",
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          if (mode == SplitMode.amount)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Text(
                "Amounts you set are locked, the others adjust. "
                "Tap a lock to undo it.",
                style:
                    TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
              ),
            ),
        ],
      ],
    );
  }
}
