import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Arabic-first application localisations.
///
/// The app targets Yemen, so Arabic is the primary locale and the default for
/// every widget that resolves a string. English is retained as a fallback for
/// devices configured without Arabic support.
class AppLocalizations {
  const AppLocalizations(this.locale);

  /// BCP-47 language code for Arabic.
  static const String arLanguageCode = 'ar';

  /// BCP-47 language code for the English fallback.
  static const String enLanguageCode = 'en';

  /// Locales the app ships translations for, Arabic first.
  static const List<Locale> supportedLocales = <Locale>[
    Locale(arLanguageCode),
    Locale(enLanguageCode),
  ];

  /// Default locale; Arabic is the primary locale for this app.
  static const Locale defaultLocale = Locale(arLanguageCode);

  /// Text direction for the default locale.
  static const TextDirection defaultTextDirection = TextDirection.rtl;

  /// The locale these localisations were loaded for.
  final Locale locale;

  /// Returns the [AppLocalizations] for the nearest enclosing [Localizations]
  /// scope.
  ///
  /// Falls back to Arabic if the scope is missing, so a missing localisation
  /// delegate degrades to the primary language instead of crashing.
  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        const AppLocalizations(defaultLocale);
  }

  /// Whether the resolved locale uses a right-to-left layout.
  bool get isRtl => locale.languageCode == arLanguageCode;

  String get appTitle => _t('appTitle');
  String get home => _t('home');
  String get dashboard => _t('dashboard');
  String get settings => _t('settings');
  String get language => _t('language');
  String get arabic => _t('arabic');
  String get english => _t('english');
  String get theme => _t('theme');
  String get themeLight => _t('themeLight');
  String get themeDark => _t('themeDark');
  String get themeSystem => _t('themeSystem');
  String get country => _t('country');
  String get currency => _t('currency');
  String get callingCode => _t('callingCode');
  String get foundationReady => _t('foundationReady');
  String get foundationReadyBody => _t('foundationReadyBody');
  String get retry => _t('retry');
  String get phoneOrEmail => _t('phoneOrEmail');
  String get phoneNumber => _t('phoneNumber');
  String get email => _t('email');
  String get name => _t('name');
  String get storeName => _t('storeName');
  String get password => _t('password');
  String get confirmPassword => _t('confirmPassword');
  String get createAccount => _t('createAccount');
  String get register => _t('register');
  String get noAccountCreateOne => _t('noAccountCreateOne');
  String get alreadyHaveAccount => _t('alreadyHaveAccount');
  String get enterName => _t('enterName');
  String get enterStoreName => _t('enterStoreName');
  String get enterEmail => _t('enterEmail');
  String get invalidEmail => _t('invalidEmail');
  String get enterPhone => _t('enterPhone');
  String get invalidPhone => _t('invalidPhone');
  String get enterPassword => _t('enterPassword');
  String get weakPassword => _t('weakPassword');
  String get enterPasswordAgain => _t('enterPasswordAgain');
  String get passwordsDoNotMatch => _t('passwordsDoNotMatch');
  String get signupConfirmationMessage => _t('signupConfirmationMessage');

  /// Looks up [key] in the table for the active language.
  ///
  /// Exposed so widgets can resolve strings by key without duplicating the
  /// table lookup logic; falls back to Arabic and then to the raw key.
  String localized(String key) => _t(key);

  /// Resolves a key for the active language, defaulting to Arabic.
  String _t(String key) {
    final table = isRtl ? _ar : _en;
    return table[key] ?? _ar[key] ?? key;
  }

  static const Map<String, String> _ar = <String, String>{
    'appTitle': 'مدير المتجر',
    'home': 'الرئيسية',
    'dashboard': 'لوحة التحكم',
    'settings': 'الإعدادات',
    'language': 'اللغة',
    'arabic': 'العربية',
    'english': 'الإنجليزية',
    'theme': 'المظهر',
    'themeLight': 'فاتح',
    'themeDark': 'داكن',
    'themeSystem': 'النظام',
    'country': 'الدولة',
    'currency': 'العملة',
    'callingCode': 'مفتاح الاتصال',
    'foundationReady': 'تم تجهيز البنية الأساسية',
    'foundationReadyBody':
        'الترميز واتجاه الكتابة من اليمين إلى اليسار وإعدادات التخزين المحلية جاهزة.',
    'retry': 'إعادة المحاولة',
    'phoneOrEmail': 'رقم الهاتف أو البريد الإلكتروني',
    'phoneNumber': 'رقم الهاتف',
    'email': 'البريد الإلكتروني',
    'name': 'الاسم',
    'storeName': 'اسم المتجر',
    'password': 'كلمة المرور',
    'confirmPassword': 'تأكيد كلمة المرور',
    'createAccount': 'إنشاء حساب',
    'register': 'إنشاء الحساب',
    'noAccountCreateOne': 'ليس لديك حساب؟ إنشاء حساب',
    'alreadyHaveAccount': 'لديك حساب بالفعل؟ تسجيل الدخول',
    'enterName': 'يرجى إدخال الاسم',
    'enterStoreName': 'يرجى إدخال اسم المتجر',
    'enterEmail': 'يرجى إدخال البريد الإلكتروني',
    'invalidEmail': 'البريد الإلكتروني غير صالح',
    'enterPhone': 'يرجى إدخال رقم الهاتف',
    'invalidPhone': 'رقم الهاتف غير صالح',
    'enterPassword': 'يرجى إدخال كلمة المرور',
    'weakPassword': 'كلمة المرور ضعيفة. استخدم 6 أحرف على الأقل.',
    'enterPasswordAgain': 'يرجى تأكيد كلمة المرور',
    'passwordsDoNotMatch': 'كلمتا المرور غير متطابقتين',
    'signupConfirmationMessage':
        'تم إنشاء الحساب بنجاح. يرجى تأكيد بريدك الإلكتروني ثم تسجيل الدخول.',
  };

  static const Map<String, String> _en = <String, String>{
    'appTitle': 'Store Manager',
    'home': 'Home',
    'dashboard': 'Dashboard',
    'settings': 'Settings',
    'language': 'Language',
    'arabic': 'Arabic',
    'english': 'English',
    'theme': 'Theme',
    'themeLight': 'Light',
    'themeDark': 'Dark',
    'themeSystem': 'System',
    'country': 'Country',
    'currency': 'Currency',
    'callingCode': 'Calling code',
    'foundationReady': 'Foundation ready',
    'foundationReadyBody':
        'Localisation, right-to-left layout and local storage are set up.',
    'retry': 'Retry',
    'phoneOrEmail': 'Phone number or email',
    'phoneNumber': 'Phone number',
    'email': 'Email',
    'name': 'Name',
    'storeName': 'Store name',
    'password': 'Password',
    'confirmPassword': 'Confirm password',
    'createAccount': 'Create account',
    'register': 'Register',
    'noAccountCreateOne': "Don't have an account? Create one",
    'alreadyHaveAccount': 'Already have an account? Sign in',
    'enterName': 'Please enter your name',
    'enterStoreName': 'Please enter your store name',
    'enterEmail': 'Please enter your email',
    'invalidEmail': 'Email address is invalid',
    'enterPhone': 'Please enter your phone number',
    'invalidPhone': 'Phone number is invalid',
    'enterPassword': 'Please enter your password',
    'weakPassword': 'Password is weak. Use at least 6 characters.',
    'enterPasswordAgain': 'Please confirm your password',
    'passwordsDoNotMatch': 'Passwords do not match',
    'signupConfirmationMessage':
        'Account created. Confirm your email, then sign in.',
  };

  /// Delegate that loads [AppLocalizations] for the supported locales.
  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// Resolution callback forcing Arabic as the fallback for unsupported locales.
  ///
  /// Arabic is first in [supportedLocales], so `localeResolutionCallback` can
  /// safely return it whenever Flutter reports the locale as unsupported.
  static Locale resolve(Locale? locale, Iterable<Locale> supported) {
    if (locale == null) return defaultLocale;
    for (final candidate in supported) {
      if (candidate.languageCode == locale.languageCode) return candidate;
    }
    return defaultLocale;
  }
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => AppLocalizations.supportedLocales.any(
    (l) => l.languageCode == locale.languageCode,
  );

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(AppLocalizations(locale));
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
