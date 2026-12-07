import 'dart:convert';

/// Paper targets supported by the print preference model.
enum PrintPaperSize { a4, a5, thermal80, thermal58 }

/// Page direction for page-based paper sizes.
enum PrintPageOrientation { portrait, landscape }

/// Relative document text size.
enum PrintFontSize { small, medium, large }

/// Relative document margins.
enum PrintMarginSize { narrow, normal, wide }

/// Amount of spacing between document rows.
enum PrintContentDensity { compact, comfortable }

/// Document type whose settings are selected in the settings screen.
enum PrintSettingsScope { defaults, reports, salesInvoices, purchaseInvoices }

extension PrintSettingsScopeLabels on PrintSettingsScope {
  /// Stable key used in the local settings map.
  String get storageKey => switch (this) {
    PrintSettingsScope.defaults => 'defaults',
    PrintSettingsScope.reports => 'reports',
    PrintSettingsScope.salesInvoices => 'sales_invoices',
    PrintSettingsScope.purchaseInvoices => 'purchase_invoices',
  };
}

/// Preferences for one generated document.
///
/// These values are persisted in Phase 1. PDF generators can consume them in
/// Phase 2 without changing the Hive schema or introducing another adapter.
class PrintSettings {
  const PrintSettings({
    this.paperSize = PrintPaperSize.a4,
    this.orientation = PrintPageOrientation.portrait,
    this.fontSize = PrintFontSize.medium,
    this.margins = PrintMarginSize.normal,
    this.contentDensity = PrintContentDensity.comfortable,
    this.showLogo = false,
    this.showStoreName = true,
    this.showStoreAddress = true,
    this.showStorePhone = true,
    this.showNotes = true,
    this.showDiscountDetails = true,
    this.showCustomerInformation = true,
    this.showSupplierInformation = true,
    this.showSignature = false,
    this.emphasizeFinalTotal = true,
    this.emphasizePaidAmount = true,
    this.emphasizeRemainingBalance = true,
  });

  /// Sensible shared defaults for existing A4 documents.
  static const PrintSettings defaults = PrintSettings();

  final PrintPaperSize paperSize;
  final PrintPageOrientation orientation;
  final PrintFontSize fontSize;
  final PrintMarginSize margins;
  final PrintContentDensity contentDensity;
  final bool showLogo;
  final bool showStoreName;
  final bool showStoreAddress;
  final bool showStorePhone;
  final bool showNotes;
  final bool showDiscountDetails;
  final bool showCustomerInformation;
  final bool showSupplierInformation;
  final bool showSignature;
  final bool emphasizeFinalTotal;
  final bool emphasizePaidAmount;
  final bool emphasizeRemainingBalance;

  PrintSettings copyWith({
    PrintPaperSize? paperSize,
    PrintPageOrientation? orientation,
    PrintFontSize? fontSize,
    PrintMarginSize? margins,
    PrintContentDensity? contentDensity,
    bool? showLogo,
    bool? showStoreName,
    bool? showStoreAddress,
    bool? showStorePhone,
    bool? showNotes,
    bool? showDiscountDetails,
    bool? showCustomerInformation,
    bool? showSupplierInformation,
    bool? showSignature,
    bool? emphasizeFinalTotal,
    bool? emphasizePaidAmount,
    bool? emphasizeRemainingBalance,
  }) => PrintSettings(
    paperSize: paperSize ?? this.paperSize,
    orientation: orientation ?? this.orientation,
    fontSize: fontSize ?? this.fontSize,
    margins: margins ?? this.margins,
    contentDensity: contentDensity ?? this.contentDensity,
    showLogo: showLogo ?? this.showLogo,
    showStoreName: showStoreName ?? this.showStoreName,
    showStoreAddress: showStoreAddress ?? this.showStoreAddress,
    showStorePhone: showStorePhone ?? this.showStorePhone,
    showNotes: showNotes ?? this.showNotes,
    showDiscountDetails: showDiscountDetails ?? this.showDiscountDetails,
    showCustomerInformation:
        showCustomerInformation ?? this.showCustomerInformation,
    showSupplierInformation:
        showSupplierInformation ?? this.showSupplierInformation,
    showSignature: showSignature ?? this.showSignature,
    emphasizeFinalTotal: emphasizeFinalTotal ?? this.emphasizeFinalTotal,
    emphasizePaidAmount: emphasizePaidAmount ?? this.emphasizePaidAmount,
    emphasizeRemainingBalance:
        emphasizeRemainingBalance ?? this.emphasizeRemainingBalance,
  );

  /// Converts to a stable, adapter-free Hive value.
  Map<String, Object?> toJson() => <String, Object?>{
    'paperSize': paperSize.name,
    'orientation': orientation.name,
    'fontSize': fontSize.name,
    'margins': margins.name,
    'contentDensity': contentDensity.name,
    'showLogo': showLogo,
    'showStoreName': showStoreName,
    'showStoreAddress': showStoreAddress,
    'showStorePhone': showStorePhone,
    'showNotes': showNotes,
    'showDiscountDetails': showDiscountDetails,
    'showCustomerInformation': showCustomerInformation,
    'showSupplierInformation': showSupplierInformation,
    'showSignature': showSignature,
    'emphasizeFinalTotal': emphasizeFinalTotal,
    'emphasizePaidAmount': emphasizePaidAmount,
    'emphasizeRemainingBalance': emphasizeRemainingBalance,
  };

  /// Reads known values and safely falls back for missing or invalid entries.
  static PrintSettings fromJson(Object? raw) {
    final values = raw is Map ? raw : const <Object?, Object?>{};
    return PrintSettings(
      paperSize: _enumFromName(
        PrintPaperSize.values,
        values['paperSize'],
        defaults.paperSize,
      ),
      orientation: _enumFromName(
        PrintPageOrientation.values,
        values['orientation'],
        defaults.orientation,
      ),
      fontSize: _enumFromName(
        PrintFontSize.values,
        values['fontSize'],
        defaults.fontSize,
      ),
      margins: _enumFromName(
        PrintMarginSize.values,
        values['margins'],
        defaults.margins,
      ),
      contentDensity: _enumFromName(
        PrintContentDensity.values,
        values['contentDensity'],
        defaults.contentDensity,
      ),
      showLogo: _bool(values['showLogo'], defaults.showLogo),
      showStoreName: _bool(values['showStoreName'], defaults.showStoreName),
      showStoreAddress: _bool(
        values['showStoreAddress'],
        defaults.showStoreAddress,
      ),
      showStorePhone: _bool(values['showStorePhone'], defaults.showStorePhone),
      showNotes: _bool(values['showNotes'], defaults.showNotes),
      showDiscountDetails: _bool(
        values['showDiscountDetails'],
        defaults.showDiscountDetails,
      ),
      showCustomerInformation: _bool(
        values['showCustomerInformation'],
        defaults.showCustomerInformation,
      ),
      showSupplierInformation: _bool(
        values['showSupplierInformation'],
        defaults.showSupplierInformation,
      ),
      showSignature: _bool(values['showSignature'], defaults.showSignature),
      emphasizeFinalTotal: _bool(
        values['emphasizeFinalTotal'],
        defaults.emphasizeFinalTotal,
      ),
      emphasizePaidAmount: _bool(
        values['emphasizePaidAmount'],
        defaults.emphasizePaidAmount,
      ),
      emphasizeRemainingBalance: _bool(
        values['emphasizeRemainingBalance'],
        defaults.emphasizeRemainingBalance,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrintSettings &&
          jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// Shared defaults plus sparse document-specific overrides.
///
/// Only values that differ from [generalSettings] are stored for reports and either
/// invoice type, so a change to shared defaults naturally flows through unless
/// that document explicitly overrides the option.
class PrintSettingsConfig {
  const PrintSettingsConfig({
    this.generalSettings = PrintSettings.defaults,
    this.overrides = const <PrintSettingsScope, Map<String, Object?>>{},
  });

  static const PrintSettingsConfig defaults = PrintSettingsConfig();

  final PrintSettings generalSettings;
  final Map<PrintSettingsScope, Map<String, Object?>> overrides;

  /// Resolves shared defaults and the selected document's sparse overrides.
  PrintSettings settingsFor(PrintSettingsScope scope) {
    if (scope == PrintSettingsScope.defaults) return generalSettings;
    return PrintSettings.fromJson(<String, Object?>{
      ...generalSettings.toJson(),
      ...?overrides[scope],
    });
  }

  /// Returns a config with the selected scope set to [settings].
  PrintSettingsConfig withSettingsFor(
    PrintSettingsScope scope,
    PrintSettings settings,
  ) {
    if (scope == PrintSettingsScope.defaults) {
      return PrintSettingsConfig(
        generalSettings: settings,
        overrides: overrides,
      );
    }
    final base = generalSettings.toJson();
    final selected = settings.toJson();
    final difference = <String, Object?>{
      for (final entry in selected.entries)
        if (entry.value != base[entry.key]) entry.key: entry.value,
    };
    final next = <PrintSettingsScope, Map<String, Object?>>{...overrides};
    if (difference.isEmpty) {
      next.remove(scope);
    } else {
      next[scope] = Map<String, Object?>.unmodifiable(difference);
    }
    return PrintSettingsConfig(
      generalSettings: generalSettings,
      overrides: Map<PrintSettingsScope, Map<String, Object?>>.unmodifiable(
        next,
      ),
    );
  }

  /// Removes one document's overrides, restoring inheritance from defaults.
  PrintSettingsConfig clearOverride(PrintSettingsScope scope) {
    if (scope == PrintSettingsScope.defaults || !overrides.containsKey(scope)) {
      return this;
    }
    final next = <PrintSettingsScope, Map<String, Object?>>{...overrides}
      ..remove(scope);
    return PrintSettingsConfig(
      generalSettings: generalSettings,
      overrides: Map<PrintSettingsScope, Map<String, Object?>>.unmodifiable(
        next,
      ),
    );
  }

  /// JSON-safe representation stored under a separate Hive key.
  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'defaults': generalSettings.toJson(),
    'overrides': <String, Object?>{
      for (final entry in overrides.entries)
        if (entry.value.isNotEmpty)
          entry.key.storageKey: Map<String, Object?>.from(entry.value),
    },
  };

  /// Loads current, partial, missing, or malformed values without throwing.
  static PrintSettingsConfig fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    // Early prototype values were stored as a single flat options map.
    final base = PrintSettings.fromJson(
      raw.containsKey('defaults') ? raw['defaults'] : raw,
    );
    var config = PrintSettingsConfig(generalSettings: base);
    final storedOverrides = raw['overrides'];
    if (storedOverrides is! Map) return config;

    for (final scope in PrintSettingsScope.values) {
      if (scope == PrintSettingsScope.defaults) continue;
      final values = storedOverrides[scope.storageKey];
      if (values is! Map) continue;
      final merged = <String, Object?>{...base.toJson()};
      for (final entry in values.entries) {
        final key = entry.key;
        if (key is String && _isValidSettingValue(key, entry.value)) {
          merged[key] = entry.value;
        }
      }
      config = config.withSettingsFor(scope, PrintSettings.fromJson(merged));
    }
    return config;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrintSettingsConfig &&
          jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

T _enumFromName<T extends Enum>(List<T> values, Object? raw, T fallback) {
  if (raw is String) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
  }
  return fallback;
}

bool _bool(Object? raw, bool fallback) => raw is bool ? raw : fallback;

bool _isValidSettingValue(String key, Object? value) {
  if (key == 'showLogo' ||
      key == 'showStoreName' ||
      key == 'showStoreAddress' ||
      key == 'showStorePhone' ||
      key == 'showNotes' ||
      key == 'showDiscountDetails' ||
      key == 'showCustomerInformation' ||
      key == 'showSupplierInformation' ||
      key == 'showSignature' ||
      key == 'emphasizeFinalTotal' ||
      key == 'emphasizePaidAmount' ||
      key == 'emphasizeRemainingBalance') {
    return value is bool;
  }

  return switch (key) {
    'paperSize' => PrintPaperSize.values.any((option) => option.name == value),
    'orientation' => PrintPageOrientation.values.any(
      (option) => option.name == value,
    ),
    'fontSize' => PrintFontSize.values.any((option) => option.name == value),
    'margins' => PrintMarginSize.values.any((option) => option.name == value),
    'contentDensity' => PrintContentDensity.values.any(
      (option) => option.name == value,
    ),
    _ => false,
  };
}
