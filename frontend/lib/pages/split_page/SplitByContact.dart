import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/component/AsynLoadState.dart';
import 'package:tracko/component/FLushDialog.dart';
import 'package:tracko/component/LoadingDialog.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/controllers/CategoryController.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/models/split.dart';
import 'package:tracko/pages/split_page/components/contact_split_card.dart';
import 'package:tracko/pages/split_page/components/settle_actions.dart';
import 'package:tracko/pages/split_page/components/total_due_card.dart';
import 'package:tracko/repositories/split_repository.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:tracko/di/di.dart';

class SplitByContact extends StatefulWidget {
  final Contact contact;

  SplitByContact(this.contact);

  @override
  State<StatefulWidget> createState() {
    return _SplitByContactState();
  }
}

class _SplitByContactState extends AsyncLoadState<SplitByContact> {
  List<Split> splits = [];

  double get dueAmount => splits
      .where((s) => s.isSettled != 1)
      .fold(0.0, (value, s) => value + s.amount);

  late final SplitRepository _splitRepo;
  late final TransactionRepository _txRepo;

  @override
  void initState() {
    _splitRepo = sl<SplitRepository>();
    _txRepo = sl<TransactionRepository>();
    super.initState();
  }

  @override
  asyncLoad() async {
    try {
      await loadData();
      loadCompleteView();
    } catch (_) {
      loadFallbackView();
    }
  }

  loadData() async {
    final id = widget.contact.id;
    if (id == null) {
      splits = <Split>[];
      return;
    }

    splits = await _splitRepo.getByContactId(id);

    for (final split in splits) {
      split.contactId = id;
      split.contact = widget.contact;
      if (split.transactionId == 0) continue;
      try {
        split.transaction = await _txRepo.getById(split.transactionId);
        if (split.transaction != null) {
          split.transaction!.category =
              await CategoryController.findById(split.transaction!.categoryId);
        }
      } catch (e) {
        // ignore
      }
    }
  }

  Future<void> settleAll(bool settle) => _settle(splits, settle);

  /// Settles those of [changed] that are not settled yet, or takes that back.
  /// Stops at the first failure and then shows how far it got.
  Future<void> _settle(List<Split> changed, bool settle) async {
    Object? error;
    LoadingDialog.show(context);
    try {
      for (final split in changed) {
        if (split.id == null || (split.isSettled == 1) == settle) continue;
        if (settle) {
          await _splitRepo.settle(split.id!);
        } else {
          await _splitRepo.unsettle(split.id!);
        }
        split.isSettled = settle ? 1 : 0;
      }
    } catch (e) {
      error = e;
    }
    try {
      await loadData();
    } catch (_) {
      // The splits already say what is known to be settled.
    }
    if (!mounted) return;
    LoadingDialog.hide(context);
    setState(() {});
    if (error != null) {
      await FlushDialog.flash(context, "Error", ErrorUtil.message(error));
    }
  }

  AppBar _titleBar([List<Widget>? actions]) => AppBar(
      centerTitle: true, title: Text(widget.contact.name), actions: actions);

  @override
  Widget loadingWidget(BuildContext context) =>
      Scaffold(appBar: _titleBar(), body: super.loadingWidget(context));

  @override
  Widget completeWidget(BuildContext context) {
    return Scaffold(
      appBar: _titleBar([SettleMenu(onSettle: settleAll)]),
      body: SingleChildScrollView(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: SettleButtons(onSettle: settleAll),
            ),
            for (final split in splits)
              ContactSplitCard(
                split: split,
                onTap: () => _settle([split], split.isSettled != 1),
              ),
            TotalDueCard(dueAmount: dueAmount),
          ],
        ),
      ),
    );
  }

  @override
  Widget fallbackWidget(BuildContext context) {
    return Scaffold(
      appBar: _titleBar(),
      body: LoadErrorView(
          message: 'Could not load the splits.', onRetry: retryLoad),
    );
  }
}
