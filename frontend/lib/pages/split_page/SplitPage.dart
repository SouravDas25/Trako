import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/component/FLushDialog.dart';
import 'package:tracko/component/empty_view.dart';
import 'package:tracko/component/interfaces.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/models/contact.dart';
import 'package:tracko/pages/split_page/SplitByContact.dart';
import 'package:tracko/pages/split_page/components/contact_due_card.dart';
import 'package:tracko/repositories/contact_repository.dart';
import 'package:tracko/repositories/split_repository.dart';
import 'package:flutter/material.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:tracko/di/di.dart';

class _ContactDue {
  final Contact contact;
  final double dueAmount;

  _ContactDue(this.contact, this.dueAmount);
}

class SplitPage extends StatefulWidget {
  final bool showAppBar;

  SplitPage({super.key, this.showAppBar = false});

  @override
  State<StatefulWidget> createState() {
    return _SplitPage();
  }
}

class _SplitPage extends RefreshableState<SplitPage> {
  RefreshController refreshController = RefreshController();
  late final ContactRepository _contactRepo;
  late final SplitRepository _splitRepo;
  List<_ContactDue> contacts = [];

  _SplitPage();

  @override
  void initState() {
    _contactRepo = sl<ContactRepository>();
    _splitRepo = sl<SplitRepository>();
    super.initState();
  }

  @override
  void didUpdateWidget(SplitPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    asyncLoad();
//    print("didUpdateWidget");
  }

  @override
  asyncLoad() async {
    try {
      await _loadDues();
      loadCompleteView();
    } catch (_) {
      loadFallbackView();
    }
  }

  @override
  void refresh() async {
    try {
      await _loadDues();
      if (!mounted) return;
      setState(() {
        refreshController.refreshCompleted();
      });
    } catch (e) {
      if (!mounted) return;
      refreshController.refreshFailed();
      FlushDialog.flash(context, "Error", ErrorUtil.message(e));
    }
  }

  Future<void> _loadDues() async {
    final list = await _contactRepo.listMine();
    final dues = await Future.wait(list.map((c) async {
      final id = c.id;
      if (id == null) return _ContactDue(c, 0.0);
      final unsettled = await _splitRepo.getUnsettledByContactId(id);
      final due = unsettled.fold(0.0, (value, s) => value + s.amount);
      return _ContactDue(c, due);
    }));
    dues.sort((a, b) => b.dueAmount.compareTo(a.dueAmount));
    contacts = dues;
  }

  @override
  Widget fallbackWidget(BuildContext context) {
    return LoadErrorView(
        message: 'Could not load your splits.', onRetry: retryLoad);
  }

  Widget _emptyView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: EmptyView(
          icon: Icons.call_split_rounded,
          title: "No Splits Available",
          children: [
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: retryLoad,
              style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              child: const Text('Retry'),
            )
          ],
        ),
      ),
    );
  }

  @override
  Widget completeWidget(BuildContext context) {
    if (contacts.isEmpty) return _emptyView(context);
    return SmartRefresher(
      controller: refreshController,
      enablePullDown: true,
      enablePullUp: false,
      onRefresh: () {
        refresh();
      },
      child: ListView.builder(
        itemBuilder: (_, int index) {
          final row = contacts[index];
          return ContactDueCard(
            contact: row.contact,
            dueAmount: row.dueAmount,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => SplitByContact(row.contact)),
            ),
          );
        },
        itemCount: contacts.length,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = super.build(context);
    if (widget.showAppBar) {
      return Scaffold(
        appBar: AppBar(title: const Text('Splits')),
        body: body,
      );
    }
    return body;
  }
}
