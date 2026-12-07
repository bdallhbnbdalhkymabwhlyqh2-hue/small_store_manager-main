import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/features/settings/application/print_settings_providers.dart';
import 'package:small_store_manager/features/settings/domain/app_settings.dart';
import 'package:small_store_manager/features/settings/domain/print_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'missing print settings use defaults and preserve app settings',
    () async {
      final box = await LocalStorage.openSettingsBox();
      final previousPrint = box.get(LocalStorage.printSettingsKey);
      final previousApp = box.get(LocalStorage.settingsKey);
      addTearDown(() async {
        if (previousPrint == null) {
          await box.delete(LocalStorage.printSettingsKey);
        } else {
          await box.put(LocalStorage.printSettingsKey, previousPrint);
        }
        if (previousApp == null) {
          await box.delete(LocalStorage.settingsKey);
        } else {
          await box.put(LocalStorage.settingsKey, previousApp);
        }
        await LocalStorage.closeAll();
      });

      await box.delete(LocalStorage.printSettingsKey);
      const appSettings = AppSettings(
        localeCode: 'en',
        themeMode: ThemeMode.dark,
      );
      await LocalStorage.saveSettings(appSettings);

      expect(
        await LocalStorage.loadPrintSettings(),
        PrintSettingsConfig.defaults,
      );
      expect(await LocalStorage.loadSettings(), appSettings);
    },
  );

  test('saves shared preferences and independent sparse overrides', () async {
    final box = await LocalStorage.openSettingsBox();
    final previousPrint = box.get(LocalStorage.printSettingsKey);
    final previousApp = box.get(LocalStorage.settingsKey);
    addTearDown(() async {
      if (previousPrint == null) {
        await box.delete(LocalStorage.printSettingsKey);
      } else {
        await box.put(LocalStorage.printSettingsKey, previousPrint);
      }
      if (previousApp == null) {
        await box.delete(LocalStorage.settingsKey);
      } else {
        await box.put(LocalStorage.settingsKey, previousApp);
      }
      await LocalStorage.closeAll();
    });

    const appSettings = AppSettings(
      localeCode: 'en',
      themeMode: ThemeMode.dark,
    );
    await LocalStorage.saveSettings(appSettings);
    var config = PrintSettingsConfig.defaults.withSettingsFor(
      PrintSettingsScope.defaults,
      PrintSettings.defaults.copyWith(
        paperSize: PrintPaperSize.a5,
        showNotes: false,
      ),
    );
    config = config.withSettingsFor(
      PrintSettingsScope.reports,
      config
          .settingsFor(PrintSettingsScope.reports)
          .copyWith(fontSize: PrintFontSize.large),
    );
    config = config.withSettingsFor(
      PrintSettingsScope.salesInvoices,
      config
          .settingsFor(PrintSettingsScope.salesInvoices)
          .copyWith(paperSize: PrintPaperSize.thermal80),
    );

    expect(await LocalStorage.savePrintSettings(config), isTrue);
    final restored = await LocalStorage.loadPrintSettings();
    expect(restored, config);
    expect(
      restored.settingsFor(PrintSettingsScope.defaults).paperSize,
      PrintPaperSize.a5,
    );
    expect(
      restored.settingsFor(PrintSettingsScope.reports).fontSize,
      PrintFontSize.large,
    );
    expect(
      restored.settingsFor(PrintSettingsScope.reports).paperSize,
      PrintPaperSize.a5,
    );
    expect(
      restored.settingsFor(PrintSettingsScope.salesInvoices).paperSize,
      PrintPaperSize.thermal80,
    );
    expect(
      restored.settingsFor(PrintSettingsScope.purchaseInvoices).paperSize,
      PrintPaperSize.a5,
    );
    expect(
      restored.settingsFor(PrintSettingsScope.purchaseInvoices).showNotes,
      isFalse,
    );
    expect(await LocalStorage.loadSettings(), appSettings);

    final resetReports = restored.clearOverride(PrintSettingsScope.reports);
    expect(
      resetReports.overrides.containsKey(PrintSettingsScope.reports),
      isFalse,
    );
    expect(
      resetReports.settingsFor(PrintSettingsScope.reports),
      resetReports.generalSettings,
    );
    expect(
      resetReports.overrides.containsKey(PrintSettingsScope.salesInvoices),
      isTrue,
    );
  });

  test('Riverpod print settings changes persist locally', () async {
    final box = await LocalStorage.openSettingsBox();
    final previous = box.get(LocalStorage.printSettingsKey);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    addTearDown(() async {
      if (previous == null) {
        await box.delete(LocalStorage.printSettingsKey);
      } else {
        await box.put(LocalStorage.printSettingsKey, previous);
      }
      await LocalStorage.closeAll();
    });

    final saved = await container
        .read(printSettingsProvider.notifier)
        .setForScope(
          PrintSettingsScope.purchaseInvoices,
          PrintSettings.defaults.copyWith(
            paperSize: PrintPaperSize.a5,
            emphasizeRemainingBalance: false,
          ),
        );

    expect(saved, isTrue);
    final restored = await LocalStorage.loadPrintSettings();
    expect(
      restored.settingsFor(PrintSettingsScope.purchaseInvoices).paperSize,
      PrintPaperSize.a5,
    );
    expect(
      restored
          .settingsFor(PrintSettingsScope.purchaseInvoices)
          .emphasizeRemainingBalance,
      isFalse,
    );
    expect(
      restored.settingsFor(PrintSettingsScope.reports),
      PrintSettings.defaults,
    );
  });

  test('invalid and flat legacy values safely fall back or migrate', () {
    expect(
      PrintSettingsConfig.fromJson('bad value'),
      PrintSettingsConfig.defaults,
    );

    final migrated = PrintSettingsConfig.fromJson(<String, Object?>{
      'paperSize': 'a5',
      'fontSize': 'not-a-size',
      'showNotes': 'false',
      'orientation': 'landscape',
    });
    expect(migrated.generalSettings.paperSize, PrintPaperSize.a5);
    expect(
      migrated.generalSettings.orientation,
      PrintPageOrientation.landscape,
    );
    expect(migrated.generalSettings.fontSize, PrintFontSize.medium);
    expect(migrated.generalSettings.showNotes, isTrue);

    final malformed = PrintSettingsConfig.fromJson(<String, Object?>{
      'version': 1,
      'defaults': <String, Object?>{
        'paperSize': 'unknown',
        'fontSize': 40,
        'showNotes': false,
      },
      'overrides': <String, Object?>{
        'reports': <String, Object?>{
          'paperSize': 'thermal58',
          'showNotes': 'invalid',
        },
        'sales_invoices': 'invalid',
      },
    });
    expect(malformed.generalSettings.paperSize, PrintPaperSize.a4);
    expect(malformed.generalSettings.fontSize, PrintFontSize.medium);
    expect(malformed.generalSettings.showNotes, isFalse);
    expect(
      malformed.settingsFor(PrintSettingsScope.reports).paperSize,
      PrintPaperSize.thermal58,
    );
    expect(
      malformed.settingsFor(PrintSettingsScope.reports).showNotes,
      isFalse,
    );
    expect(
      malformed.settingsFor(PrintSettingsScope.salesInvoices).paperSize,
      PrintPaperSize.a4,
    );
  });
}
