/// Yemen-specific, hard-coded deployment configuration.
///
/// This app is built for a single market (Yemen), so these values are
/// intentionally constants rather than user-editable settings. If the app is
/// ever opened up to other markets, this file is the single place to change.
class YemenConfig {
  const YemenConfig._();

  /// ISO 3166-1 alpha-2 country code.
  static const String countryCode = 'YE';

  /// ISO 3166-1 alpha-2 region code.
  static const String regionCode = 'YE';

  /// English display name of the country.
  static const String countryNameEn = 'Yemen';

  /// Arabic display name of the country.
  static const String countryNameAr = 'اليمن';

  /// International dialling prefix, without the leading `+` in the digits.
  static const String callingCode = '+967';

  /// Whether [callingCode] already includes the international `+` marker.
  static const bool callingCodeIncludesPlus = true;

  /// ISO 4217 currency code.
  static const String currencyCode = 'YER';

  /// Arabic currency symbol for the Yemeni Rial.
  static const String currencySymbolAr = 'ر.ي';

  /// Latin transliteration of the currency symbol, used as an accessible label.
  static const String currencySymbolEn = 'YER';

  /// Number of decimal digits used when rendering currency amounts.
  ///
  /// The Yemeni Rial is commonly traded and displayed without fractional
  /// units, so amounts render as whole Rials by default.
  static const int currencyDecimalDigits = 0;

  /// BCP-47 locale tag for the primary (Arabic) locale.
  static const String primaryLocaleTag = 'ar';

  /// Time zone identifier for Yemen.
  static const String timeZoneId = 'Asia/Aden';

  /// Default digits shape used for number input/display.
  ///
  /// Arabic-Indic digits (`٠١٢٣`) are the convention in Yemen; Western digits
  /// remain available through [useWesternDigits].
  static const bool useArabicIndicDigits = false;

  /// Combines the country calling code with a national number.
  ///
  /// Non-digit characters in [nationalNumber] are stripped and a single `+` is
  /// normalised, so `07xxxxxxx` becomes `+9677xxxxxxx`.
  static String formatPhoneNumber(String nationalNumber) {
    final digits = nationalNumber.replaceAll(RegExp(r'[^0-9]'), '');
    final trimmed = digits.startsWith('0') ? digits.substring(1) : digits;
    return '$callingCode$trimmed';
  }
}
