import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/pages/smart_add_item/components/form_section_header.dart';
import 'package:tracko/pages/smart_add_item/components/frequent_splitters.dart';
import 'package:tracko/pages/smart_add_item/components/split_columns.dart';
import 'package:tracko/pages/smart_add_item/components/split_person_row.dart';
import 'package:tracko/pages/smart_add_item/controllers/split_editor.dart';

/// The part of the form that says who an expense is split with, and how.
class SplitManagerSection extends StatelessWidget {
  final SplitEditor split;

  /// Whether it is still unknown who is in the split.
  final bool isLoading;
  final List<Contact> frequentSplitters;
  final String currencySymbol;

  /// Opens the page to pick contacts.
  final VoidCallback onPickContacts;

  const SplitManagerSection({
    super.key,
    required this.split,
    required this.isLoading,
    required this.frequentSplitters,
    required this.currencySymbol,
    required this.onPickContacts,
  });

  @override
  Widget build(BuildContext context) {
    final hasSplits = !isLoading && split.people.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context),
        if (frequentSplitters.isNotEmpty) ...[
          FrequentSplitters(
              contacts: frequentSplitters, onAdd: split.add),
          const SizedBox(height: 8),
        ],
        if (isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (!hasSplits && frequentSplitters.isEmpty)
          _noSplits(context),
        if (hasSplits) ...[
          _modeSelector(),
          const SizedBox(height: 4),
          ..._people(context),
          if (split.mode == SplitMode.amount) _amountsHint(context),
        ],
      ],
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const FormSectionHeader(title: "Splits", icon: Icons.call_split),
        TextButton.icon(
          icon: const Icon(Icons.person_add_outlined, size: 18),
          label: const Text("Add"),
          onPressed: isLoading ? null : onPickContacts,
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).primaryColor,
          ),
        ),
      ],
    );
  }

  Widget _noSplits(BuildContext context) {
    final color = Theme.of(context).hintColor;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.group_outlined, size: 16, color: color.withOpacity(0.4)),
          const SizedBox(width: 6),
          Text(
            "No splits yet",
            style: TextStyle(color: color.withOpacity(0.6), fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _modeSelector() {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<SplitMode>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          for (final mode in SplitMode.values)
            ButtonSegment(value: mode, label: Text(mode.label)),
        ],
        selected: {split.mode},
        onSelectionChanged: (selection) => split.setMode(selection.first),
      ),
    );
  }

  List<Widget> _people(BuildContext context) {
    final shares = split.shares;
    final columns = SplitColumns.fit(
      context,
      mode: split.mode,
      fieldTexts: split.valueControllers.map((c) => c.text),
      shareTexts:
          shares.map((s) => SplitPersonRow.shareText(currencySymbol, s)),
    );
    return [
      for (final (index, contact) in [null, ...split.people].indexed)
        _swipeToDelete(
          context,
          contact,
          index,
          SplitPersonRow(
            index: index,
            name: contact?.name ?? "You",
            phoneNo: contact?.phoneNo,
            mode: split.mode,
            columns: columns,
            valueController: split.valueControllers[index],
            share: shares[index],
            currencySymbol: currencySymbol,
            onValueChanged: () => split.onValueChanged(index),
            isFixed: split.isFixed(index),
            onRelease: () => split.release(index),
          ),
        ),
    ];
  }

  /// Lets [contact] be deleted. You are null, and stay.
  Widget _swipeToDelete(
      BuildContext context, Contact? contact, int index, Widget row) {
    return Slidable(
      enabled: contact != null,
      endActionPane: ActionPane(
        motion: const ScrollMotion(),
        children: [
          SlidableAction(
            onPressed: (_) {
              if (contact != null) split.remove(contact, index);
            },
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
            icon: Icons.delete,
          ),
        ],
      ),
      child: row,
    );
  }

  Widget _amountsHint(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Text(
        "Amounts you set are locked, the others adjust. "
        "Tap a lock to undo it.",
        style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
      ),
    );
  }
}
