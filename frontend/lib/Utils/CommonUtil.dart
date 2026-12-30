import 'package:flutter/services.dart';
import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/Utils/ConstantUtil.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/di/di.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

const double billion = 1000000000;
const double million = 1000000;

class CommonUtil {
  static String getCurrencySymbol(String currencyCode) {
    return ConstantUtil.currencyToSymbol[currencyCode] ?? currencyCode;
  }

  static String humanDate(var date, {format}) {
    if (date.runtimeType == String) {
      if (format != null) {
        DateFormat dfrmt = DateFormat(format);
        date = dfrmt.parse(date);
      } else {
        date = DateTime.parse(date);
      }
    }
    // Format as "Jan 15, 2026"
    return DateFormat('MMM dd, yyyy').format(date);
  }

  static String toCurrency(double amount, {String? currencyCode}) {
    String symbol = sl<SessionService>().currentCurrencySymbol;
    String code = currencyCode ?? 'INR';
    if (currencyCode != null) {
      symbol = getCurrencySymbol(currencyCode);
    }
    double absAmount = amount.abs();
    bool isINR = code == 'INR';
    String tail = "";
    NumberFormat formatCurrency;

    bool isJPYorCNY = code == 'JPY' || code == 'CNY';
    bool isNegative = amount < 0;
    double displayAmount = amount.abs();

    if (isINR) {
      if (absAmount >= 10000000) {
        displayAmount = absAmount / 10000000;
        tail = " crore";
      } else if (absAmount >= 100000) {
        displayAmount = absAmount / 100000;
        tail = " lakh";
      }
      bool hasFraction = (displayAmount * 100).round() % 100 != 0;
      formatCurrency = NumberFormat.currency(
        locale: 'en_IN',
        decimalDigits: hasFraction ? 2 : 0,
        symbol: symbol,
      );
    } else {
      if (absAmount >= million && absAmount < billion) {
        displayAmount = absAmount / million;
        tail = " million";
      } else if (absAmount >= billion) {
        displayAmount = absAmount / billion;
        tail = " billion";
      }
      int decimalDigits =
          isJPYorCNY ? 0 : ((displayAmount * 100).round() % 100 != 0 ? 2 : 0);
      formatCurrency = NumberFormat.currency(
        locale: 'en_US',
        decimalDigits: decimalDigits,
        symbol: symbol,
      );
    }
    String formatted = formatCurrency.format(displayAmount) + tail;
    // Place negative sign after symbol (e.g., ₹-9.88 lakh)
    if (isNegative) {
      if (formatted.startsWith(symbol)) {
        formatted = '$symbol-${formatted.substring(symbol.length)}';
      } else if (formatted.startsWith('¥')) {
        // For JPY/CNY
        formatted = '¥-${formatted.substring(1)}';
      } else {
        formatted = '-$formatted';
      }
    }
    return formatted;
  }

  /// The number in an amount field, or 0 if there is none.
  static double parseAmount(String text) =>
      double.tryParse(text.replaceAll(",", "")) ?? 0.0;

  static const String rateProblem =
      'The exchange rate has to be a number above zero';

  /// The exchange rate in [text], or null if there is no usable one. Do not
  /// replace that with 1, or a wrong amount gets saved.
  static double? parseRate(String text) {
    final rate = double.tryParse(text.trim());
    return rate != null && rate.isFinite && rate > 0 ? rate : null;
  }

  /// For the field of an exchange rate. Many keyboards only have a comma there.
  static final TextInputFormatter commaToPoint =
      TextInputFormatter.withFunction((_, value) =>
          value.copyWith(text: value.text.replaceAll(',', '.')));

  /// Formats an amount with a specific currency code, using the same logic as
  /// [toCurrency] but allowing the caller to override the currency.
  static String toCurrencyWithCurrency(double amount, String currencyCode) {
    return toCurrency(amount, currencyCode: currencyCode);
  }

  static String toSign(int type) {
    if (type == TransactionType.DEBIT) return " - ";
    if (type == TransactionType.TRANSFER) return " ";
    return " + ";
  }

  static Color toTypeColor(int type) {
    if (type == TransactionType.DEBIT) return Colors.red;
    if (type == TransactionType.CREDIT) return Colors.green;
    return Colors.grey;
  }

  static getInitials(string) {
    var names = string.split(' '),
        initials = names[0].substring(0, 1).toUpperCase();

    if (names.length > 1) {
      String lastname = names[names.length - 1].trim();
      if (lastname.isNotEmpty) {
        lastname = lastname.substring(0, 1);
        RegExp exp = RegExp(r"[a-zA-Z]+");
        if (exp.hasMatch(lastname)) initials += lastname.toLowerCase();
      }
    }
    return initials;
  }

  static bool isDigit(int rune) => rune ^ 0x30 <= 9;

  static String charAt(String subject, int position) {
    if (subject.length <= position || subject.length + position < 0) {
      return '';
    }

    int realPosition = position < 0 ? subject.length + position : position;

    return subject[realPosition];
  }

  static String extractPhoneNumber(String s) {
    try {
      int i;
      int len = s.length;
//    int number = 0;
      String sb = "";
      for (i = 0; i < len; i++) {
        int c = int.tryParse(charAt(s, i)) ?? 0;
        sb += c.toString();
      }
      return sb.substring(sb.length - 10, sb.length);
    } catch (e) {
      AppLog.e('No phone number in the text', e);
    }
    return '';
  }
}
