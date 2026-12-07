import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/core/offline/network_monitor.dart';
import 'package:small_store_manager/core/offline/sync_providers.dart';
import 'package:small_store_manager/features/inventory/application/product_providers.dart';
import 'package:small_store_manager/features/inventory/data/product_repository.dart';
import 'package:small_store_manager/features/inventory/domain/product.dart';
import 'package:small_store_manager/features/payments/application/payment_providers.dart';
import 'package:small_store_manager/features/payments/data/payment_repository.dart';
import 'package:small_store_manager/features/payments/domain/payment.dart';
import 'package:small_store_manager/features/purchases/application/purchase_providers.dart';
import 'package:small_store_manager/features/purchases/application/purchase_service.dart';
import 'package:small_store_manager/features/purchases/data/purchase_repository.dart';
import 'package:small_store_manager/features/purchases/domain/purchase.dart';
import 'package:small_store_manager/features/purchases/domain/purchase_item.dart';
import 'package:small_store_manager/features/purchases/presentation/purchase_detail_screen.dart';
import 'package:small_store_manager/features/purchases/presentation/purchase_form_screen.dart';
import 'package:small_store_manager/features/purchases/presentation/purchase_list_screen.dart';
import 'package:small_store_manager/features/suppliers/application/supplier_providers.dart';
import 'package:small_store_manager/features/suppliers/domain/supplier.dart';
import 'package:small_store_manager/features/settings/application/print_settings_providers.dart';
import 'package:small_store_manager/features/settings/application/store_profile_providers.dart';
import 'package:small_store_manager/features/settings/domain/print_settings.dart';
import 'package:small_store_manager/features/settings/domain/store_profile.dart';

void main() {
  final now = DateTime(2026, 10, 10, 9);

  testWidgets('invoice is readable on a narrow screen with complete totals', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final purchase = Purchase(
      id: 'purchase-internal-id',
      invoiceNumber: 'PUR-0123456789ABCDEFGHJKMNPQRS',
      supplierId: 'supplier-1',
      supplierName: 'المورد المحفوظ',
      createdAt: now,
      items: [
        PurchaseItem(
          productId: 'p1',
          productName: 'منتج طويل الاسم للتأكد من التفاف النص بشكل صحيح',
          quantity: 2,
          unitCost: const Money(10000),
          discount: const Money(10),
          discountIsPercentage: true,
        ),
      ],
      discount: const Money(10),
      discountIsPercentage: true,
      paid: const Money(3000),
    );
    final supplier = Supplier(
      id: 'supplier-1',
      name: 'المورد المحفوظ',
      phone: '771234567',
      address: 'صنعاء',
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProfileProvider.overrideWith(_EmptyStoreProfileNotifier.new),
          printSettingsProvider.overrideWith(_DefaultPrintSettingsNotifier.new),
          purchaseByIdProvider(
            purchase.id,
          ).overrideWith((ref) async => purchase),
          supplierByIdProvider(
            supplier.id,
          ).overrideWith((ref) async => supplier),
        ],
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: PurchaseDetailScreen(purchaseId: purchase.id),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(purchase.displayInvoiceNumber), findsOneWidget);
    expect(find.text('771234567'), findsOneWidget);
    expect(find.text('سعر الوحدة'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('مجموع الأصناف قبل الخصومات'), findsOneWidget);
    expect(find.text('الإجمالي النهائي'), findsOneWidget);
    expect(find.text('المدفوع'), findsOneWidget);
    expect(find.text('المتبقي'), findsOneWidget);
    expect(find.textContaining('مسدد جزئياً'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('legacy invoice without lines does not show invented totals', (
    WidgetTester tester,
  ) async {
    final purchase = Purchase(
      id: 'legacy-purchase',
      invoiceNumber: '',
      createdAt: now,
      items: const [],
      paid: const Money(100),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProfileProvider.overrideWith(_EmptyStoreProfileNotifier.new),
          printSettingsProvider.overrideWith(_DefaultPrintSettingsNotifier.new),
          purchaseByIdProvider(
            purchase.id,
          ).overrideWith((ref) async => purchase),
        ],
        child: MaterialApp(home: PurchaseDetailScreen(purchaseId: purchase.id)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(purchase.displayInvoiceNumber), findsOneWidget);
    expect(
      find.textContaining('تعذر عرض الإجمالي وحالة السداد'),
      findsOneWidget,
    );
    expect(find.text('الإجمالي النهائي'), findsNothing);
    expect(find.text('حالة السداد: غير مسدد'), findsNothing);
  });

  testWidgets('incomplete legacy line shows no fabricated financial values', (
    WidgetTester tester,
  ) async {
    final item = PurchaseItem.fromJson(<String, dynamic>{
      'productId': 'p1',
      'productName': 'شاي',
    })!;
    final purchase = Purchase(
      id: 'legacy-incomplete',
      invoiceNumber: 'PUR-LEGACY',
      createdAt: now,
      items: [item],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProfileProvider.overrideWith(_EmptyStoreProfileNotifier.new),
          printSettingsProvider.overrideWith(_DefaultPrintSettingsNotifier.new),
          purchaseByIdProvider(
            purchase.id,
          ).overrideWith((ref) async => purchase),
        ],
        child: MaterialApp(home: PurchaseDetailScreen(purchaseId: purchase.id)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('بيانات الكمية أو تكلفة الوحدة غير مكتملة.'),
      findsOneWidget,
    );
    expect(find.text('الإجمالي النهائي'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a purchase save cannot re-enter and shows progress', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final purchase = Purchase(
      id: 'saved-purchase',
      invoiceNumber: 'PUR-SAVED',
      createdAt: now,
      items: const [],
    );
    final service = _BlockingPurchaseService();
    final product = Product(
      id: 'p1',
      name: 'شاي',
      unitCost: const Money(100),
      salePrice: const Money(150),
      stockQuantity: 2,
      reorderLevel: 0,
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          purchaseServiceProvider.overrideWithValue(service),
          allProductsProvider.overrideWith((ref) async => [product]),
          suppliersProvider('').overrideWith((ref) async => <Supplier>[]),
          purchasesProvider.overrideWith((ref) async => [purchase]),
          supplierBalancesProvider.overrideWith(
            (ref) async => <String, Money>{},
          ),
        ],
        child: const MaterialApp(home: PurchaseFormScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(2), '125');
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pump();

    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'حفظ الفاتورة'),
    );
    final onPressed = saveButton.onPressed!;
    onPressed();
    onPressed();
    await tester.pump();

    expect(service.receiveCalls, 1);
    expect(find.text('جارٍ الحفظ...'), findsOneWidget);

    service.completer.complete(purchase);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'history searches references, supplier and product then opens id',
    (WidgetTester tester) async {
      final purchase = Purchase(
        id: 'internal-purchase-2',
        invoiceNumber: 'PUR-HISTORY-2',
        supplierName: 'مورد الأمانة',
        createdAt: now,
        items: [
          PurchaseItem(
            productId: 'p2',
            productName: 'سكر بني',
            quantity: 1,
            unitCost: const Money(900),
          ),
        ],
      );
      var historyLoads = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeProfileProvider.overrideWith(_EmptyStoreProfileNotifier.new),
            printSettingsProvider.overrideWith(
              _DefaultPrintSettingsNotifier.new,
            ),
            purchasesProvider.overrideWith((ref) async {
              historyLoads++;
              return [purchase];
            }),
            purchaseByIdProvider(
              purchase.id,
            ).overrideWith((ref) async => purchase),
            networkMonitorProvider.overrideWithValue(_OnlineMonitor()),
            syncControllerProvider.overrideWith(_IdleSyncController.new),
          ],
          child: const MaterialApp(home: PurchaseListScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(historyLoads, 2);
      expect(find.text(purchase.displayInvoiceNumber), findsOneWidget);

      final search = find.byType(TextField);
      await tester.enterText(search, 'الأمانة');
      await tester.pumpAndSettle();
      expect(find.text(purchase.displayInvoiceNumber), findsOneWidget);

      await tester.enterText(search, 'سكر بني');
      await tester.pumpAndSettle();
      expect(find.text(purchase.displayInvoiceNumber), findsOneWidget);

      await tester.enterText(search, 'PUR-HISTORY-2');
      await tester.pumpAndSettle();
      await tester.tap(find.text(purchase.displayInvoiceNumber).last);
      await tester.pumpAndSettle();

      expect(find.byType(PurchaseDetailScreen), findsOneWidget);
      expect(find.text(purchase.displayInvoiceNumber), findsOneWidget);
    },
  );

  testWidgets('failed purchase save remains on form and reports Arabic error', (
    WidgetTester tester,
  ) async {
    final purchase = Purchase(
      id: 'unused',
      invoiceNumber: 'PUR-UNUSED',
      createdAt: now,
      items: const [],
    );
    final service = _BlockingPurchaseService();
    final product = Product(
      id: 'p1',
      name: 'شاي',
      unitCost: const Money(100),
      salePrice: const Money(150),
      stockQuantity: 2,
      createdAt: now,
      updatedAt: now,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          purchaseServiceProvider.overrideWithValue(service),
          allProductsProvider.overrideWith((ref) async => [product]),
          suppliersProvider('').overrideWith((ref) async => <Supplier>[]),
          purchasesProvider.overrideWith((ref) async => [purchase]),
          supplierBalancesProvider.overrideWith(
            (ref) async => <String, Money>{},
          ),
        ],
        child: const MaterialApp(home: PurchaseFormScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(2), '125');
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ الفاتورة'));
    await tester.pump();

    service.completer.completeError(Exception('offline'));
    await tester.pumpAndSettle();

    expect(find.byType(PurchaseFormScreen), findsOneWidget);
    expect(
      find.text('تعذر حفظ الفاتورة. بقيت البيانات كما هي؛ حاول مرة أخرى.'),
      findsOneWidget,
    );
    expect(find.text('تم حفظ الفاتورة'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test(
    'supplier outstanding balance includes invoice-paid and later payments',
    () async {
      final purchase = Purchase(
        id: 'pu-balance',
        invoiceNumber: 'PUR-BALANCE',
        supplierId: 'supplier-1',
        createdAt: now,
        items: [
          PurchaseItem(
            productId: 'p1',
            productName: 'شاي',
            quantity: 1,
            unitCost: const Money(1000),
          ),
        ],
        paid: const Money(300),
      );
      final laterPayment = Payment(
        id: 'pay-1',
        amount: const Money(200),
        partyId: 'supplier-1',
        partyType: PaymentPartyType.supplier,
        createdAt: now,
      );
      final container = ProviderContainer(
        overrides: [
          purchaseRepositoryProvider.overrideWithValue(
            _PurchaseRepositoryStub([purchase]),
          ),
          paymentRepositoryProvider.overrideWithValue(
            _PaymentRepositoryStub([laterPayment]),
          ),
        ],
      );
      addTearDown(container.dispose);

      final balances = await container.read(supplierBalancesProvider.future);

      expect(balances['supplier-1'], const Money(500));
    },
  );
}

class _EmptyStoreProfileNotifier extends StoreProfileNotifier {
  @override
  StoreProfile build() => StoreProfile.empty;

  @override
  Future<StoreProfile> whenReady() async => state;
}

class _DefaultPrintSettingsNotifier extends PrintSettingsNotifier {
  @override
  PrintSettingsConfig build() => PrintSettingsConfig.defaults;

  @override
  Future<PrintSettingsConfig> whenReady() async => state;
}

class _BlockingPurchaseService extends PurchaseService {
  _BlockingPurchaseService()
    : super(
        purchaseRepository: PurchaseRepository(),
        productRepository: ProductRepository(),
      );

  final completer = Completer<Purchase>();
  var receiveCalls = 0;

  @override
  Future<Purchase> receive({
    String? supplierId,
    String? supplierName,
    required List<PurchaseLineInput> lines,
    int paidUnits = 0,
    Money discount = Money.zero,
    bool discountIsPercentage = false,
    Money paid = Money.zero,
    String? notes,
  }) {
    receiveCalls++;
    return completer.future;
  }
}

class _OnlineMonitor extends NetworkMonitor {
  @override
  Future<bool> isOnline() async => true;

  @override
  Stream<bool> get onStatusChange => const Stream<bool>.empty();
}

class _IdleSyncController extends SyncController {
  @override
  SyncState build() => const SyncState();
}

class _PurchaseRepositoryStub extends PurchaseRepository {
  _PurchaseRepositoryStub(this.purchases);

  final List<Purchase> purchases;

  @override
  Future<List<Purchase>> getAll() async => purchases;
}

class _PaymentRepositoryStub extends PaymentRepository {
  _PaymentRepositoryStub(this.payments);

  final List<Payment> payments;

  @override
  Future<List<Payment>> getAll() async => payments;
}
