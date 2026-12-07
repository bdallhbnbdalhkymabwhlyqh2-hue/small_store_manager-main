import 'package:intl/intl.dart';

import '../config/yemen_config.dart';

/// Currency helpers bound to the Yemeni Rial.
class MoneyFormatter {
  const MoneyFormatter._();

  static const String _localeTag = 'ar';

  /// Formats [amount] as a Yemeni Rial string, e.g. `12,500 ر.ي`.
  ///
  /// [withSymbol] controls whether the Arabic symbol (`ر.ي`) or the ISO code
  /// (`YER`) is appended.
  static String format(
    num amount, {
    bool withSymbol = true,
    int? decimalDigits,
  }) {
    final format = NumberFormat.currency(
      locale: _localeTag,
      symbol: withSymbol
          ? YemenConfig.currencySymbolAr
          : YemenConfig.currencySymbolEn,
      decimalDigits: decimalDigits ?? YemenConfig.currencyDecimalDigits,
    );
    return format.format(amount);
  }

  /// Parses a user-entered amount back into a [double].
  ///
  /// Accepts Western (`12500`) and Arabic-Indic (`١٢٥٠٠`) digits, and returns
  /// `null` when the input is empty or cannot be interpreted as a number.
  static double? tryParse(String input) {
    final normalised = _toWesternDigits(input).trim();
    if (normalised.isEmpty) return null;
    final cleaned = normalised.replaceAll(RegExp(r'[^0-9.\-]'), '');
    return double.tryParse(cleaned);
  }

  /// Converts Arabic-Indic digits to Western digits, leaving other input as-is.
  static String _toWesternDigits(String input) {
    const arabicIndic = '٠١٢٣٤٥٦٧٨٩';
    const extendedArabicIndic = '۰۱۲۳۴۵۶۷۸۹';
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      final index = arabicIndic.indexOf(char);
      if (index != -1) {
        buffer.write(index);
        continue;
      }
      final extIndex = extendedArabicIndic.indexOf(char);
      buffer.write(extIndex != -1 ? extIndex : char);
    }
    return buffer.toString();
  }
}
