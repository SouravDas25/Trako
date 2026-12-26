import 'package:tracko/component/no_accounts_view.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/Utils/WidgetUtil.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/component/AccountDialog.dart';
import 'package:tracko/component/AsynLoadState.dart';
import 'package:tracko/component/FLushDialog.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/component/screen.dart';
import 'package:tracko/controllers/AccountController.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/pages/transaction_list_page/transaction_list_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:tracko/di/di.dart';

class AccountPage extends StatefulWidget {
  @override
  State<StatefulWidget> createState() {
    return AccountPageState();
  }
}

class AccountPageState extends AsyncLoadState<AccountPage> {
  List<Account> accounts = [];
  /// Null when the balances could not be loaded.
  Map<int, double>? balances;
  final RefreshController refreshController = RefreshController();

  @override
  void dispose() {
    refreshController.dispose();
    super.dispose();
  }

  @override
  asyncLoad() async {
    try {
      await initData();
      this.loadCompleteView();
    } catch (_) {
      this.loadFallbackView();
    }
  }

  initData() async {
    accounts = await AccountController.getAllAccounts();
    try {
      balances = await sl<AccountRepository>().getAccountBalances();
    } catch (_) {
      balances = null;
    }
  }

  Future<void> refresh() async {
    try {
      await initData();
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

  void deleteDialog(int id) async {
    try {
      await AccountController.deleteAccount(id);
      if (this.mounted)
        FlushDialog.flash(context, "Success", "Account Deleted.");
    } catch (e) {
      if (this.mounted)
        FlushDialog.flash(context, "Error", ErrorUtil.message(e));
    }
    if (mounted) await refresh();
  }

  AppBar _titleBar() => AppBar(
        title: Text("Accounts"),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(Icons.swap_horiz),
            tooltip: 'Transfer Money',
            onPressed: () {
              Navigator.pushNamed(context, '/transfer');
            },
          ),
        ],
      );

  @override
  Widget loadingWidget(BuildContext context) =>
      Scaffold(appBar: _titleBar(), body: super.loadingWidget(context));

  @override
  Widget completeWidget(BuildContext context) {
    final balances = this.balances;
    return Scaffold(
      appBar: _titleBar(),
      body: SmartRefresher(
        controller: refreshController,
        enablePullDown: true,
        enablePullUp: false,
        onRefresh: () async {
          await refresh();
        },
        child: accounts.isEmpty
            ? const NoAccountsView(hint: 'Tap + to create a new account')
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                itemBuilder: (context, i) {
                  return Slidable(
                    // delegate: new SlidableScrollDelegate(), // Removed in flutter_slidable 3.x
                    child: Container(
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
                      margin: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: ListTile(
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        leading: Container(
                          width: 48,
                          height: 48,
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
                              CommonUtil.getInitials(accounts[i].name),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                          ),
                        ),
                        title: Text(
                          accounts[i].name,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).textTheme.bodyLarge?.color,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4.0),
                          child: Text(
                            accounts[i].currency,
                            style: TextStyle(
                              fontSize: 13,
                              color: Theme.of(context).hintColor,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        onTap: () {
                          final id = accounts[i].id ?? 0;
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => TransactionListPage(
                                initialAccountIds: id == 0 ? null : [id],
                              ),
                            ),
                          );
                        },
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AmountText(
                              amount: balances == null
                                  ? null
                                  : balances[accounts[i].id ?? 0] ?? 0.0,
                              currencyCode: accounts[i].currency,
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 24,
                                color: Theme.of(context).primaryColor,
                              ),
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (_) => AccountDialog(
                                    account: accounts[i],
                                    callback: refresh,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    endActionPane: ActionPane(
                      motion: ScrollMotion(),
                      children: [
                        SlidableAction(
                          onPressed: (context) {
                            deleteDialog(accounts[i].id ?? 0);
                          },
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                          icon: Icons.delete,
                          label: 'Delete',
                        ),
                      ],
                    ),
                  );
                },
                itemCount: accounts.length,
              ),
      ),
      floatingActionButton: FloatingActionButton(
          child: Icon(Icons.add),
          onPressed: () {
            showDialog(
              context: context,
              builder: (_) => AccountDialog(
                callback: refresh,
              ),
            );
          }),
    );
  }

  @override
  Widget fallbackWidget(BuildContext context) {
    return Screen(
      titleName: "Accounts",
      body: LoadErrorView(
          message: 'Could not load your accounts.', onRetry: retryLoad),
    );
  }
}
