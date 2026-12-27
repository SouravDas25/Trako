import 'package:flutter/material.dart';
import 'package:tracko/component/empty_view.dart';

class NoAccountsView extends StatelessWidget {
  /// Tells the user how to add an account from this page.
  final String hint;

  const NoAccountsView({Key? key, required this.hint}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: EmptyView(
        icon: Icons.account_balance_wallet_rounded,
        title: "No accounts found",
        children: [
          const SizedBox(height: 8),
          Text(
            hint,
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).hintColor,
            ),
          ),
        ],
      ),
    );
  }
}
