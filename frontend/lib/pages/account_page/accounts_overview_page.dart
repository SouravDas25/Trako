import 'package:flutter/material.dart';
import 'package:tracko/component/no_accounts_view.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/component/AsynLoadState.dart';
import 'package:tracko/controllers/AccountController.dart';
import 'package:tracko/models/account.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/pages/account_page/components/account_overview_row.dart';
import 'package:tracko/pages/transaction_list_page/transaction_list_page.dart';
import 'package:tracko/di/di.dart';

class AccountsOverviewPage extends StatefulWidget {
  const AccountsOverviewPage({super.key});

  @override
  State<StatefulWidget> createState() => _AccountsOverviewPageState();
}

class _AccountsOverviewPageState extends AsyncLoadState<AccountsOverviewPage> {
  List<Account> accounts = [];

  /// Null when the balances could not be loaded.
  Map<int, double>? balances;

  @override
  asyncLoad() async {
    try {
      accounts = await AccountController.getAllAccounts();
      try {
        balances = await sl<AccountRepository>().getAccountBalances();
      } catch (_) {
        balances = null;
      }
      loadCompleteView();
    } catch (e) {
      loadFallbackView();
    }
  }

  @override
  Widget completeWidget(BuildContext context) {
    if (accounts.isEmpty) {
      return const NoAccountsView(hint: 'Add one in Settings > Accounts');
    }
    final balances = this.balances;
    return ListView.builder(
      itemCount: accounts.length,
      itemBuilder: (context, i) {
        final id = accounts[i].id ?? 0;
        return AccountOverviewRow(
          account: accounts[i],
          balance: balances == null ? null : balances[id] ?? 0.0,
          onTap: () {
            if (id == 0) return;
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TransactionListPage(initialAccountIds: [id]),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget fallbackWidget(BuildContext context) {
    return LoadErrorView(
        message: 'Could not load your accounts.', onRetry: retryLoad);
  }
}
