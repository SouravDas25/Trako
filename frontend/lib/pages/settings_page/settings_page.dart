import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/Utils/SettingUtil.dart';
import 'package:tracko/component/DeleteDialog.dart';
import 'package:tracko/component/LoadingDialog.dart';
import 'package:tracko/component/month_picker_dialog.dart';
import 'package:tracko/models/user.dart';
import 'package:tracko/pages/account_page/AccountPage.dart';
import 'package:tracko/pages/category_page/category_page.dart';
import 'package:tracko/pages/contact_page/contact_page.dart';
import '../recurring_transaction_page/recurring_transaction_list_page.dart';
import 'package:tracko/pages/settings_page/components/backend_url_dialog.dart';
import 'package:tracko/pages/settings_page/components/profile_header.dart';
import 'package:tracko/pages/settings_page/components/settings_tile.dart';
import 'package:tracko/pages/settings_page/currency_settings_page.dart';
import 'package:tracko/repositories/user_repository.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/di/di.dart';
import 'package:flutter/material.dart';
import 'package:tracko/config/api_config.dart';
import 'package:intl/intl.dart' as DateFormatter;

class SettingsPage extends StatefulWidget {
  @override
  State<StatefulWidget> createState() {
    return _SettingsPage();
  }
}

class _SettingsPage extends State<SettingsPage> {
  User? user;
  DateTime month = SettingUtil.currentMonth;

  @override
  void initState() {
    super.initState();
    initData();
  }

  void initData() async {
    try {
      user = await sl<SessionService>().fetchMe();
    } catch (e) {
      AppLog.e('Error loading user', e);
    }
    setState(() {});
  }

  void _showResetDatabaseDialog() {
    DeleteDialog.show(
        context: context,
        title: "Reset Data",
        confirmWord: "RESET",
        message:
            "Are you sure you want to delete ALL your data? This action cannot be undone.",
        deleteCallback: () async {
          LoadingDialog.show(context);
          try {
            await sl<UserRepository>().resetUserData();
            Navigator.pop(context); // Hide loading
            await _logout();
          } catch (e) {
            Navigator.pop(context); // Hide loading
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Failed to reset data: ${ErrorUtil.message(e)}')),
            );
          }
        });
  }

  void _showResetTransactionsDialog() {
    DeleteDialog.show(
        context: context,
        title: "Reset Transactions",
        message:
            "Are you sure you want to delete ALL your transactions? Accounts and Categories will be kept. This action cannot be undone.",
        deleteCallback: () async {
          LoadingDialog.show(context);
          try {
            await sl<UserRepository>().resetUserTransactions();
            Navigator.pop(context); // Hide loading
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('All transactions deleted successfully')),
            );
          } catch (e) {
            Navigator.pop(context); // Hide loading
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Failed to reset transactions: ${ErrorUtil.message(e)}')),
            );
          }
        });
  }

  void _showUpdateUrlDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => BackendUrlDialog(
        onChanged: () {
          if (mounted) setState(() {});
        },
      ),
    );
  }

  Future<void> _pickMonth() async {
    final thisYear = DateTime.now().year;
    final picked = await showMonthPicker(
      context: context,
      firstDate: DateTime(thisYear - 1, 5),
      lastDate: DateTime(thisYear + 1, 9),
      initialDate: month,
    );
    if (picked == null) return;
    month = picked;
    SettingUtil.setSelectedMonth(month);
    setState(() {});
  }

  void _open(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Future<void> _logout() async {
    await sl<SessionService>().logout();
    Navigator.of(context).pushNamedAndRemoveUntil(
      "/login",
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Settings"),
        centerTitle: true,
        elevation: 0,
      ),
      body: ListView(
        children: [
          const SizedBox(height: 20),
          ProfileHeader(user: user),
          const Divider(height: 32),
          const SettingsSectionHeader("DATA SETTINGS"),
          ..._dataSettings(),
          const SettingsSectionHeader("SYSTEM SETTINGS"),
          ..._systemSettings(),
          const Divider(),
          _signOut(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  List<Widget> _dataSettings() => [
        SettingsTile(
          icon: Icons.category,
          title: "Categories",
          color: Colors.orangeAccent,
          onTap: () => _open(CategoryPage()),
        ),
        SettingsTile(
          icon: Icons.account_balance,
          title: "Accounts",
          color: Colors.lightBlueAccent,
          onTap: () => _open(AccountPage()),
        ),
        SettingsTile(
          icon: Icons.contacts,
          title: "Contacts",
          color: Colors.tealAccent,
          onTap: () => _open(ContactPage()),
        ),
        SettingsTile(
          icon: Icons.monetization_on,
          title: "Currency Settings",
          color: Colors.greenAccent,
          onTap: () => _open(CurrencySettingsPage()),
        ),
        SettingsTile(
          icon: Icons.repeat,
          title: "Recurring Transactions",
          color: Colors.purpleAccent,
          onTap: () => _open(RecurringTransactionListPage()),
        ),
        SettingsTile(
          icon: Icons.history,
          title: "Transaction History",
          subtitle: "All changes across all transactions; restore deleted ones",
          color: Colors.blueGrey,
          onTap: () => Navigator.pushNamed(context, '/history'),
        ),
      ];

  List<Widget> _systemSettings() => [
        SettingsTile.edit(
          icon: Icons.link,
          title: "Backend URL",
          subtitle: ApiConfig.baseUrl,
          color: Colors.blueGrey,
          onTap: _showUpdateUrlDialog,
        ),
        SettingsTile.edit(
          icon: Icons.calendar_today,
          title: "Month - ${DateFormatter.DateFormat("MMMM").format(month)}",
          color: Colors.pinkAccent,
          onTap: _pickMonth,
        ),
        SettingsTile(
          icon: Icons.restore,
          title: "Reset Transactions",
          color: Colors.orange,
          onTap: _showResetTransactionsDialog,
        ),
        SettingsTile(
          icon: Icons.delete_forever,
          title: "Reset Data",
          color: Colors.red,
          onTap: _showResetDatabaseDialog,
        ),
      ];

  Widget _signOut() {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.redAccent.withOpacity(0.1),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.exit_to_app, color: Colors.redAccent),
      ),
      title: const Text("Sign-out",
          style: TextStyle(fontSize: 16, color: Colors.redAccent)),
      onTap: _logout,
    );
  }
}
