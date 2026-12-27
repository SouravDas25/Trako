import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/Utils/ConstantUtil.dart';
import 'package:tracko/Utils/WidgetUtil.dart';
import 'package:tracko/component/LoadingDialog.dart';
import 'package:tracko/models/user_currency.dart';
import 'package:tracko/repositories/user_currency_repository.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/services/exchange_rate_service.dart';
import 'package:tracko/di/di.dart';
import 'package:flutter/material.dart';
import 'package:tracko/pages/settings_page/components/currency_dialog.dart';

class CurrencySettingsPage extends StatefulWidget {
  @override
  _CurrencySettingsPageState createState() => _CurrencySettingsPageState();
}

class _CurrencySettingsPageState extends State<CurrencySettingsPage> {
  late String baseCurrency;
  List<UserCurrency> secondaryCurrencies = [];
  late final UserCurrencyRepository _repo;
  late final ExchangeRateService _rateService;
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _repo = sl<UserCurrencyRepository>();
    _rateService = sl<ExchangeRateService>();
    _loadData();
  }

  _loadData() async {
    try {
      final user = await sl<SessionService>().fetchMe();
      baseCurrency = user.baseCurrency;
      secondaryCurrencies = await _repo.getAll();
    } catch (e) {
      AppLog.e('Currency settings', e);
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  void _showCurrencyDialog({UserCurrency? existing}) {
    final available = ConstantUtil.CURRENCIES
        .where((c) =>
            c != baseCurrency &&
            !secondaryCurrencies.any((sc) => sc.currencyCode == c))
        .toList();
    showDialog(
      context: context,
      builder: (_) => CurrencyDialog(
        baseCurrency: baseCurrency,
        existing: existing,
        currencies: available.isEmpty ? [baseCurrency] : available,
        onSave: (currency) async {
          await _repo.save(currency);
          final updatedList = await _repo.getAll();
          if (mounted) setState(() => secondaryCurrencies = updatedList);
        },
      ),
    );
  }

  _deleteCurrency(String code) async {
    try {
      LoadingDialog.show(context);
      await _repo.delete(code);

      final updatedList = await _repo.getAll();
      setState(() {
        secondaryCurrencies = updatedList;
      });

      Navigator.pop(context);
    } catch (e) {
      Navigator.pop(context);
      AppLog.e('Currency settings', e);
    }
  }

  _refreshAllRates() async {
    if (secondaryCurrencies.isEmpty) {
      WidgetUtil.toast("No secondary currencies to update");
      return;
    }

    try {
      LoadingDialog.show(context);
      // Fetch rates where 1 Base = X Secondary
      // We need 1 Secondary = Y Base, which is 1/X
      final rates = await _rateService.getRatesForBase(baseCurrency);

      if (rates != null) {
        int updatedCount = 0;
        for (var uc in secondaryCurrencies) {
          final code = uc.currencyCode;
          if (rates.containsKey(code)) {
            final rateToSecondary = rates[code];
            if (rateToSecondary != null && rateToSecondary > 0) {
              final newRate = 1 / rateToSecondary;
              await _repo.save(
                  UserCurrency(currencyCode: code, exchangeRate: newRate));
              updatedCount++;
            }
          }
        }

        final updatedList = await _repo.getAll();
        setState(() {
          secondaryCurrencies = updatedList;
        });

        Navigator.pop(context); // hide loading
        WidgetUtil.toast("Updated $updatedCount currencies");
      } else {
        Navigator.pop(context); // hide loading
        WidgetUtil.toast("Failed to fetch rates");
      }
    } catch (e) {
      Navigator.pop(context); // hide loading
      AppLog.e('Currency settings', e);
      WidgetUtil.toast("Error updating rates");
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text("Currency Settings")),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text("Currency Settings"),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh),
            tooltip: "Refresh all rates",
            onPressed: _refreshAllRates,
          )
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showCurrencyDialog(),
        child: Icon(Icons.add),
      ),
      body: ListView(
        children: [
          ListTile(
            title: Text("Base Currency"),
            subtitle: Text(
                "$baseCurrency (${CommonUtil.getCurrencySymbol(baseCurrency)})"),
            leading: CircleAvatar(
                child: Text(CommonUtil.getCurrencySymbol(baseCurrency))),
          ),
          Divider(),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text("Secondary Currencies",
                style:
                    TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
          ),
          if (secondaryCurrencies.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text("No secondary currencies configured."),
            ),
          ...secondaryCurrencies.map((uc) {
            return ListTile(
              title: Text(
                  "${uc.currencyCode} (${CommonUtil.getCurrencySymbol(uc.currencyCode)})"),
              subtitle: Text(
                  "Rate: 1 ${uc.currencyCode} = ${uc.exchangeRate} $baseCurrency"),
              leading: Icon(Icons.monetization_on_outlined),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.edit, color: Colors.blue),
                    onPressed: () => _showCurrencyDialog(existing: uc),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete, color: Colors.red),
                    onPressed: () => _deleteCurrency(uc.currencyCode),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
