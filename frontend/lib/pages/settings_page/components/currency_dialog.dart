import 'package:flutter/material.dart';
import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/component/LoadingDialog.dart';
import 'package:tracko/component/app_dropdown.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/models/user_currency.dart';
import 'package:tracko/services/exchange_rate_service.dart';

/// Adds a currency, or changes the rate of [existing].
class CurrencyDialog extends StatefulWidget {
  final String baseCurrency;
  final UserCurrency? existing;

  /// What can be added. The first one is selected.
  final List<String> currencies;

  /// The dialog closes when this is done, and stays open if it fails.
  final Future<void> Function(UserCurrency currency) onSave;

  const CurrencyDialog({
    super.key,
    required this.baseCurrency,
    required this.currencies,
    required this.onSave,
    this.existing,
  });

  @override
  State<CurrencyDialog> createState() => _CurrencyDialogState();
}

class _CurrencyDialogState extends State<CurrencyDialog> {
  late String _currency =
      widget.existing?.currencyCode ?? widget.currencies.first;
  late final _rateController = TextEditingController(
      text: widget.existing?.exchangeRate.toString() ?? '');
  bool _isFetching = false;
  String? _rateProblem;

  @override
  void dispose() {
    _rateController.dispose();
    super.dispose();
  }

  /// Looks up what one of the currency costs in the base currency.
  Future<void> _fetchRate() async {
    setState(() => _isFetching = true);
    try {
      final rate = await sl<ExchangeRateService>()
          .getExchangeRate(_currency, widget.baseCurrency);
      if (!mounted) return;
      if (rate != null) {
        _rateController.text = rate.toString();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Failed to fetch rate")),
        );
      }
    } catch (e) {
      AppLog.e('Could not fetch the rate', e);
    } finally {
      if (mounted) setState(() => _isFetching = false);
    }
  }

  Future<void> _save() async {
    final rate = CommonUtil.parseRate(_rateController.text);
    setState(() => _rateProblem = rate == null ? CommonUtil.rateProblem : null);
    if (rate == null) return;
    final navigator = Navigator.of(context);
    LoadingDialog.show(context);
    try {
      await widget
          .onSave(UserCurrency(currencyCode: _currency, exchangeRate: rate));
      navigator.pop(); // The loading dialog.
      navigator.pop();
    } catch (e) {
      navigator.pop(); // The loading dialog.
      AppLog.e('Could not save the currency', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? "Add Currency" : "Update Rate"),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.existing == null)
            AppFormDropdown<String>(
              value: _currency,
              items: widget.currencies,
              labelBuilder: (c) => "$c (${CommonUtil.getCurrencySymbol(c)})",
              label: 'Currency',
              filled: false,
              onChanged: (value) => setState(() {
                _currency = value!;
                _rateController.clear();
              }),
            )
          else
            Text(
              "Currency: $_currency (${CommonUtil.getCurrencySymbol(_currency)})",
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          const SizedBox(height: 16),
          _rateField(),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text("Cancel"),
        ),
        ElevatedButton(onPressed: _save, child: const Text("Save")),
      ],
    );
  }

  Widget _rateField() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _rateController,
            inputFormatters: [CommonUtil.commaToPoint],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: "Exchange Rate",
              helperText: "1 $_currency = ? ${widget.baseCurrency}",
              errorText: _rateProblem,
              errorMaxLines: 2,
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (_isFetching)
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: "Fetch live rate",
            onPressed: _fetchRate,
          ),
      ],
    );
  }
}
