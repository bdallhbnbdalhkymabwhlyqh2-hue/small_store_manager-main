import '../config/yemen_config.dart';

/// Validation and normalisation of Yemeni mobile phone numbers.
///
/// This is the **only** place phone rules live. Screens must call these helpers
/// rather than re-implementing prefix checks, so validation can never drift
/// between features.
///
/// All numbers are normalised to the canonical local form `7XXXXXXXX`
/// (9 digits, no `0`, no `+967`) for storage and for sending to the API.
class YemeniPhone {
  const YemeniPhone._();

  /// Valid Yemeni mobile prefixes.
  static const Set<String> validPrefixes = <String>{
    '70',
    '71',
    '73',
    '77',
    '78',
  };

  /// Number of digits in a local number once the leading `0` is removed.
  static const int localNumberLength = 9;

  /// Country calling code digits, without the `+`.
  static const String callingCodeDigits = '967';

  /// Normalises user input to the canonical local form `7XXXXXXXX`.
  ///
  /// Accepts every common Yemeni input shape:
  /// `771234567`, `+967771234567`, `00967771234567`, `967771234567`,
  /// `0771234567`, and Arabic-Indic digit variants. Separators (spaces, dashes,
  /// parentheses) are stripped.
  ///
  /// Returns `null` when the input cannot be a valid Yemeni mobile number.
  static String? normalize(String input) {
    final digits = _toWesternDigits(input);

    // Drop everything that is not a digit, including '+', spaces and dashes.
    final numeric = digits.replaceAll(RegExp(r'[^0-9]'), '');
    if (numeric.isEmpty) return null;

    var local = numeric;

    // '00967771234567' -> strip the international access code.
    if (local.startsWith('00')) {
      local = local.substring(2);
    }
    // '+967771234567' / '967771234567' -> strip the country code.
    if (local.startsWith(callingCodeDigits)) {
      local = local.substring(callingCodeDigits.length);
    }
    // '0771234567' -> drop the national trunk prefix.
    if (local.startsWith('0')) {
      local = local.substring(1);
    }

    if (!isValid(local)) return null;
    return local;
  }

  /// Whether [local] is a valid canonical Yemeni mobile number.
  ///
  /// Expects the normalised `7XXXXXXXX` form; use [normalize] first if the
  /// input may be in another format.
  static bool isValid(String local) {
    if (local.length != localNumberLength) return false;
    if (!RegExp(r'^[0-9]+$').hasMatch(local)) return false;
    return validPrefixes.contains(local.substring(0, 2));
  }

  /// Whether [input] is a valid Yemeni number in any accepted format.
  static bool isValidInput(String input) => normalize(input) != null;

  /// Converts a canonical local number to international form: `+967771234567`.
  static String toInternational(String local) =>
      '${YemenConfig.callingCode}$local';

  /// Converts any accepted input straight to international form.
  ///
  /// Returns `null` when [input] is not a valid Yemeni number.
  static String? toInternationalFormat(String input) {
    final local = normalize(input);
    return local == null ? null : toInternational(local);
  }

  /// Converts Arabic-Indic (٠-٩) and Extended Arabic-Indic (۰-۹) digits to
  /// Western digits, leaving any other character untouched.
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
