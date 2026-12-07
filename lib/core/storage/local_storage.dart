import 'package:hive_flutter/hive_flutter.dart';

import '../data/hive_data_source.dart';
import '../../core/offline/pending_operation.dart';
import '../../features/customers/domain/customer.dart';
import '../../features/expenses/domain/expense.dart';
import '../../features/inventory/domain/product.dart';
import '../../features/payments/domain/payment.dart';
import '../../features/purchases/domain/purchase.dart';
import '../../features/purchases/domain/purchase_item.dart';
import '../../features/sales/domain/sale.dart';
import '../../features/sales/domain/sale_item.dart';
import '../../features/settings/domain/app_settings.dart';
import '../../features/settings/domain/print_settings.dart';
import '../../features/suppliers/domain/supplier.dart';
import 'hive_type_ids.dart';

/// Thin wrapper around Hive that owns initialisation and box access.
///
/// Feature code depends on this service rather than touching [Hive] directly,
/// so box names and adapter registration stay in one place.
class LocalStorage {
  LocalStorage._();

  /// Name of the box holding user preferences.
  static const String settingsBoxName = 'settings';

  /// Key inside [settingsBoxName] that stores [AppSettings].
  static const String settingsKey = 'app_settings';

  /// Key inside [settingsBoxName] that stores plain-map print preferences.
  static const String printSettingsKey = 'print_settings';

  /// Partitions per-store preferences while leaving language and theme shared
  /// at the user/device level. Legacy unscoped preferences keep their old key.
  static String tenantScopedKey(String key) {
    final userId = HiveDataSource.activeUserId;
    final storeId = HiveDataSource.activeStoreId;
    if (userId == null || storeId == null) return key;
    return '$key-$userId-$storeId';
  }

  /// Key for data that belongs to a store rather than to general app settings.
  ///
  /// Returns `null` without a complete user/store scope so store identity data
  /// cannot fall back to a shared legacy settings key.
  static String? storeScopedKey(String key, {TenantBinding? scope}) {
    final binding = scope ?? HiveDataSource.activeTenantBinding;
    if (binding == null) return null;
    return '$key-${binding.userId}-${binding.storeId}';
  }

  /// Relative path used only when the real app directory is unavailable,
  /// for example in widget tests that build the widget tree directly.
  static const String fallbackPath = '.dart_tool/hive';

  static bool _initialized = false;

  /// Ensures Hive has been initialised before a box is opened.
  ///
  /// Guards against [initialize] never having run, which would otherwise make
  /// every box open throw `HiveError`. Failures here are swallowed so that
  /// [loadSettings] can still fall back to defaults.
  static void _ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    try {
      Hive.init(fallbackPath);
    } on Object {
      // No usable path; loadSettings falls back to defaults.
    }
  }

  /// Prepares Hive for use on the current platform.
  ///
  /// On mobile and desktop this resolves a path via `path_provider`; on the web
  /// `hive_flutter` handles IndexedDB automatically.
  static Future<void> initialize() async {
    await Hive.initFlutter('small_store_manager');
    _initialized = true;
  }

  /// Registers every [TypeAdapter] used by the app.
  ///
  /// Guarded by [isRegistered] so repeated calls (for example in tests followed
  /// by a real launch) are safe. Registration order does not matter; each ID
  /// is bound to exactly one type by `HiveTypeIds`.
  static void registerAdapters() {
    _register<AppSettings>(AppSettingsAdapter.hiveTypeId, AppSettingsAdapter());
    _register<Product>(HiveTypeIds.product, ProductAdapter());
    _register<Customer>(HiveTypeIds.customer, CustomerAdapter());
    _register<Supplier>(HiveTypeIds.supplier, SupplierAdapter());
    _register<Sale>(HiveTypeIds.sale, SaleAdapter());
    _register<SaleItem>(HiveTypeIds.saleItem, SaleItemAdapter());
    _register<Purchase>(HiveTypeIds.purchase, PurchaseAdapter());
    _register<PurchaseItem>(HiveTypeIds.purchaseItem, PurchaseItemAdapter());
    _register<Expense>(HiveTypeIds.expense, ExpenseAdapter());
    _register<Payment>(HiveTypeIds.payment, PaymentAdapter());
    _register<Category>(HiveTypeIds.category, CategoryAdapter());
    _register<PendingOperation>(
      HiveTypeIds.pendingOperation,
      PendingOperationAdapter(),
    );
  }

  /// Registers [adapter] for [typeId] and type [T] unless that ID is taken.
  ///
  /// The type argument matters: Hive resolves an adapter by the concrete type
  /// when writing a frame, so registering every adapter as
  /// `TypeAdapter<dynamic>` would collapse them into one shared adapter.
  static void _register<T>(int typeId, TypeAdapter<T> adapter) {
    if (!Hive.isAdapterRegistered(typeId)) {
      Hive.registerAdapter<T>(adapter);
    }
  }

  /// Opens the settings box, creating it if needed.
  static Future<Box<dynamic>> openSettingsBox() async {
    _ensureInitialized();
    registerAdapters();
    return Hive.openBox<dynamic>(settingsBoxName);
  }

  /// Loads persisted settings, falling back to defaults when unavailable.
  ///
  /// A corrupt or unreadable value falls back to defaults rather than throwing,
  /// so a bad write can never block app start-up.
  static Future<AppSettings> loadSettings() async {
    try {
      final box = await openSettingsBox();
      final stored = box.get(settingsKey);
      if (stored is AppSettings) return stored;
      return AppSettings.defaults;
    } on Object {
      return AppSettings.defaults;
    }
  }

  /// Persists [settings], returning `false` if the write failed.
  static Future<bool> saveSettings(AppSettings settings) async {
    try {
      final box = await openSettingsBox();
      await box.put(settingsKey, settings);
      return true;
    } on Object {
      return false;
    }
  }

  /// Loads print preferences, tolerating absent, legacy, or malformed values.
  static Future<PrintSettingsConfig> loadPrintSettings() async {
    try {
      final box = await openSettingsBox();
      return PrintSettingsConfig.fromJson(
        box.get(tenantScopedKey(printSettingsKey)),
      );
    } on Object {
      return PrintSettingsConfig.defaults;
    }
  }

  /// Saves print preferences without touching other settings-box entries.
  static Future<bool> savePrintSettings(PrintSettingsConfig settings) async {
    try {
      final box = await openSettingsBox();
      await box.put(tenantScopedKey(printSettingsKey), settings.toJson());
      return true;
    } on Object {
      return false;
    }
  }

  /// Closes all open boxes. Used by tests to isolate state between cases.
  static Future<void> closeAll() async {
    await Hive.close();
  }

  /// Deletes everything Hive has written for this app.
  static Future<void> clearAll() async {
    try {
      await Hive.deleteBoxFromDisk(settingsBoxName);
    } on Object {
      // Nothing to clear; ignore.
    }
  }
}
