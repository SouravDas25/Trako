import 'package:tracko/component/no_accounts_view.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/component/AccountDialog.dart';
import 'package:tracko/component/AsynLoadState.dart';
import 'package:tracko/component/FLushDialog.dart';
import 'package:tracko/component/screen.dart';
import 'package:tracko/controllers/AccountController.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/pages/account_page/components/account_card.dart';
import 'package:tracko/pages/transaction_list_page/transaction_list_page.dart';
import 'package:flutter/material.dart';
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
      loadCompleteView();
    } catch (_) {
      loadFallbackView();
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
      if (mounted) {
        FlushDialog.flash(context, "Success", "Account Deleted.");
      }
    } catch (e) {
      if (mounted) {
        FlushDialog.flash(context, "Error", ErrorUtil.message(e));
      }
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
                itemBuilder: (_, i) => _account(accounts[i]),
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

  Widget _account(Account account) {
    final id = account.id ?? 0;
    final balances = this.balances;
    return AccountCard(
      account: account,
      balance: balances == null ? null : balances[id] ?? 0.0,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              TransactionListPage(initialAccountIds: id == 0 ? null : [id]),
        ),
      ),
      onEdit: () => showDialog(
        context: context,
        builder: (_) => AccountDialog(account: account, callback: refresh),
      ),
      onDelete: () => deleteDialog(id),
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
