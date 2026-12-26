import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/Utils/WidgetUtil.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/AsynLoadState.dart';
import 'package:tracko/component/FLushDialog.dart';
import 'package:tracko/component/LabelWidget.dart';
import 'package:tracko/component/LoadingDialog.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/controllers/CategoryController.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/models/split.dart';
import 'package:tracko/repositories/split_repository.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:intl/intl.dart';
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
      this.loadCompleteView();
    } catch (_) {
      this.loadFallbackView();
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

  /// Settles everything, or takes that back. Stops at the first failure and
  /// then shows how far it got.
  Future<void> settleAll(bool settle) async {
    Object? error;
    LoadingDialog.show(context);
    try {
      for (final split in splits) {
        if (split.id == null) continue;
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
      appBar: _titleBar(
        <Widget>[
          PopupMenuButton<bool>(
            icon: Icon(Icons.more_vert),
            itemBuilder: (context) {
              return [
                PopupMenuItem<bool>(
                  child: AbsorbPointer(
                    child: TextButton.icon(
                        onPressed: () {},
                        icon: Icon(
                          Icons.check_circle,
                          color: Colors.green,
                        ),
                        label: Text("Settle All")),
                  ),
                  value: true,
                ),
                PopupMenuItem<bool>(
                  child: AbsorbPointer(
                    child: TextButton.icon(
                        onPressed: () {},
                        icon: Icon(
                          Icons.clear,
                          color: Colors.red,
                        ),
                        label: Text("Unsettle All")),
                  ),
                  value: false,
                ),
              ];
            },
            onSelected: settleAll,
          )
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: <Widget>[
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => settleAll(true),
                      child: const Text('Settle'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => settleAll(false),
                      child: const Text('Unsettle'),
                    ),
                  ),
                ],
              ),
            ),
            ListView.builder(
              physics: NeverScrollableScrollPhysics(),
              shrinkWrap: true,
              itemCount: splits.length,
              itemBuilder: (context, index) {
                final item = splits[index];
                return Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.04),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                    border: Border.all(
                      color: Theme.of(context).dividerColor.withOpacity(0.05),
                    ),
                  ),
                  margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  // The ripple of a tap would be hidden behind the colour above.
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      onTap: () async {
                        if (item.id == null) return;
                        try {
                          if (item.isSettled == 1) {
                            await _splitRepo.unsettle(item.id!);
                          } else {
                            await _splitRepo.settle(item.id!);
                          }
                        } catch (e) {
                          // ignore
                        }
                        await loadData();
                        if (mounted) setState(() {});
                      },
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Theme.of(context).primaryColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color:
                                  Theme.of(context).primaryColor.withOpacity(0.3),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Text(
                            CommonUtil.getInitials(item.transaction?.name ?? ''),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                      title: Text(
                        item.transaction?.name ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16.0,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).textTheme.bodyLarge?.color,
                        ),
                      ),
                      subtitle: Row(
                        children: <Widget>[
                          Padding(
                            padding: EdgeInsets.symmetric(vertical: 2.0),
                            child: item.isSettled == 1
                                ? Icon(
                                    Icons.check_circle,
                                    size: 14.0,
                                    color: Colors.green,
                                  )
                                : Icon(
                                    Icons.schedule,
                                    size: 14.0,
                                    color: Colors.red,
                                  ),
                          ),
                          SizedBox(width: 4),
                          Text(
                            item.isSettled == 1 ? "Settled" : "Pending",
                            style: TextStyle(
                                fontSize: 13,
                                color: item.isSettled == 1
                                    ? Colors.green
                                    : Colors.red,
                                fontWeight: FontWeight.w600),
                          )
                        ],
                      ),
                      trailing: WidgetUtil.transformAmount2TextWidget(
                          item.isSettled == 1
                              ? TransactionType.CREDIT
                              : TransactionType.DEBIT,
                          item.amount,
                          addSign: false),
                    ),
                  ),
                );
              },
            ),
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
                border: Border.all(
                  color: Theme.of(context).dividerColor.withOpacity(0.05),
                ),
              ),
              margin: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: ListTile(
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                // Gets smaller if a high amount leaves too little room.
                title: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    "Total Amount Due",
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 18.0,
                      color: Theme.of(context).textTheme.bodyLarge?.color,
                    ),
                  ),
                ),
                trailing: dueAmount <= 0.0
                    ? Container(
                        padding: EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.green.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check,
                          size: 24.0,
                          color: Colors.green,
                        ),
                      )
                    : WidgetUtil.transformAmount2TextWidget(
                        TransactionType.DEBIT, dueAmount,
                        addSign: false),
              ),
            )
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
