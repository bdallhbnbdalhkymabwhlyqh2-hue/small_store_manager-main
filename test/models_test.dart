import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/core/storage/hive_type_ids.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/core/utils/local_id.dart';
import 'package:small_store_manager/features/customers/domain/customer.dart';
import 'package:small_store_manager/features/expenses/domain/expense.dart';
import 'package:small_store_manager/features/inventory/domain/product.dart';
import 'package:small_store_manager/features/payments/domain/payment.dart';
import 'package:small_store_manager/features/purchases/domain/purchase.dart';
import 'package:small_store_manager/features/purchases/domain/purchase_item.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';
import 'package:small_store_manager/features/settings/domain/app_settings.dart';
import 'package:small_store_manager/features/suppliers/domain/supplier.dart';

void main() {
  final now = DateTime(2026, 1, 15, 10, 30);

  group('Domain derivation and parsing', () {
    test('offline local IDs remain unique across rapid creation', () {
      final ids = List<String>.generate(100, (_) => newLocalId('customer'));
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids.every((String id) => id.startsWith('customer-')), isTrue);
    });

    test('offline purchase references are compact and collision resistant', () {
      final references = List<String>.generate(
        100,
        (_) => newLocalReference('PUR'),
      );

      expect(references.toSet(), hasLength(references.length));
      expect(
        references.every(
          (String reference) => RegExp(
            r'^PUR-[0-9ABCDEFGHJKMNPQRSTVWXYZ]{26}$',
          ).hasMatch(reference),
        ),
        isTrue,
      );
    });

    test('Customer normalises its phone when parsing JSON', () {
      final customer = Customer.fromJson(<String, dynamic>{
        'id': 'c1',
        'name': 'أحمد',
        'phone': '+967 77 123 4567',
        'balance': 5000,
      });

      expect(customer, isNotNull);
      expect(customer!.phone, '771234567');
      expect(customer.balance, const Money(5000));
      expect(customer.hasDebt, isTrue);
    });

    test('Customer rejects a record without an id or name', () {
      expect(Customer.fromJson(<String, dynamic>{'name': 'x'}), isNull);
      expect(Customer.fromJson(<String, dynamic>{'id': 'x'}), isNull);
    });

    test('Sale derives subtotal, total, cost, profit and remaining', () {
      final sale = Sale(
        id: 's1',
        invoiceNumber: 'INV-001',
        customerId: 'c1',
        createdAt: now,
        items: [
          SaleItem(
            productId: 'p1',
            productName: 'شاي',
            quantity: 3,
            unitPrice: const Money(1200),
            unitCost: const Money(800),
          ),
          SaleItem(
            productId: 'p2',
            productName: 'سكر',
            quantity: 2,
            unitPrice: const Money(500),
            unitCost: const Money(300),
          ),
        ],
        paid: const Money(2000),
      );

      expect(sale.subtotal, const Money(4600)); // 3600 + 1000
      expect(sale.total, const Money(4600));
      expect(sale.remaining, const Money(2600));
      expect(sale.costOfGoods, const Money(3000)); // 2400 + 600
      expect(sale.profit, const Money(1600));
      expect(sale.totalQuantity, 5);
      expect(sale.isSettled, isFalse);
    });

    test('Sale applies an invoice-level percentage discount', () {
      final sale = Sale(
        id: 's3',
        invoiceNumber: 'INV-003',
        createdAt: now,
        items: [
          SaleItem(
            productId: 'p1',
            productName: 'شاي',
            quantity: 1,
            unitPrice: const Money(10000),
          ),
        ],
        discount: const Money(10),
        discountIsPercentage: true,
      );

      expect(sale.appliedDiscount, const Money(1000));
      expect(sale.total, const Money(9000));
    });

    test('Sale compacts a legacy UUID invoice number for display only', () {
      final sale = Sale(
        id: 'sale-11111111-2222-4333-8444-555555555555',
        invoiceNumber: 'INV-11111111-2222-4333-8444-555555555555',
        createdAt: now,
        items: const [],
      );

      expect(
        sale.displayInvoiceNumber,
        compactUuidReference('INV', '11111111-2222-4333-8444-555555555555'),
      );
      expect(sale.displayInvoiceNumber, hasLength(30));
      expect(
        sale.invoiceNumber,
        'INV-11111111-2222-4333-8444-555555555555',
        reason: 'the persisted value must not change',
      );
      expect(
        sale.toJson()['invoiceNumber'],
        'INV-11111111-2222-4333-8444-555555555555',
        reason: 'display formatting must not rewrite the sync payload',
      );
    });

    test('Sale keeps a readable invoice number unchanged', () {
      final sale = Sale(
        id: 's4',
        invoiceNumber: 'INV-000012',
        createdAt: now,
        items: const [],
      );

      expect(sale.displayInvoiceNumber, 'INV-000012');
    });

    test('SaleItem clamps a discount larger than its own subtotal', () {
      final item = SaleItem(
        productId: 'p1',
        productName: 'شاي',
        quantity: 1,
        unitPrice: const Money(1000),
        discount: const Money(9999),
      );

      expect(item.total, Money.zero);
      expect(item.appliedDiscount, const Money(1000));
    });

    test('Purchase derives cost and remaining', () {
      final purchase = Purchase(
        id: 'pu1',
        invoiceNumber: 'PUR-001',
        createdAt: now,
        items: [
          PurchaseItem(
            productId: 'p1',
            productName: 'شاي',
            quantity: 10,
            unitCost: const Money(800),
          ),
        ],
        paid: const Money(3000),
      );

      expect(purchase.subtotal, const Money(8000));
      expect(purchase.purchaseCost, const Money(8000));
      expect(purchase.remaining, const Money(5000));
      expect(purchase.id, 'pu1');
      expect(purchase.displayInvoiceNumber, 'PUR-001');
    });

    test('Purchase invoice discount applies after line discounts', () {
      final purchase = Purchase(
        id: 'pu-discount',
        invoiceNumber: 'PUR-DISCOUNT',
        createdAt: now,
        items: [
          PurchaseItem(
            productId: 'p1',
            productName: 'شاي',
            quantity: 1,
            unitCost: const Money(10000),
            discount: const Money(10),
            discountIsPercentage: true,
          ),
        ],
        discount: const Money(10),
        discountIsPercentage: true,
        paid: const Money(3000),
      );

      expect(purchase.subtotal, const Money(10000));
      expect(purchase.subtotalAfterLineDiscounts, const Money(9000));
      expect(purchase.appliedDiscount, const Money(900));
      expect(purchase.total, const Money(8100));
      expect(purchase.remaining, const Money(5100));
      expect(purchase.isSettled, isFalse);
    });

    test('PurchaseItem marks missing legacy money inputs unavailable', () {
      final item = PurchaseItem.fromJson(<String, dynamic>{
        'productId': 'p1',
        'productName': 'شاي',
      });

      expect(item, isNotNull);
      expect(item!.hasUsableFinancialData, isFalse);
      expect(item.toJson().containsKey('financialDataAvailable'), isFalse);
    });

    test('legacy UUID invoice references have a compact display fallback', () {
      final purchase = Purchase(
        id: 'purchase-11111111-2222-4333-8444-555555555555',
        invoiceNumber: 'PUR-11111111-2222-4333-8444-555555555555',
        createdAt: now,
        items: const [],
      );

      expect(
        purchase.displayInvoiceNumber,
        compactUuidReference('PUR', '11111111-2222-4333-8444-555555555555'),
      );
      expect(purchase.displayInvoiceNumber, hasLength(30));
      expect(purchase.id, 'purchase-11111111-2222-4333-8444-555555555555');
      expect(
        purchase.toJson()['invoiceNumber'],
        'PUR-11111111-2222-4333-8444-555555555555',
        reason: 'display formatting must not rewrite the sync payload',
      );
    });

    test(
      'missing invoice reference falls back without changing purchase id',
      () {
        final purchase = Purchase(
          id: 'purchase-11111111-2222-4333-8444-555555555555',
          invoiceNumber: '',
          createdAt: now,
          items: const [],
        );

        expect(
          purchase.displayInvoiceNumber,
          compactUuidReference('PUR', '11111111-2222-4333-8444-555555555555'),
        );
        expect(purchase.id, 'purchase-11111111-2222-4333-8444-555555555555');
      },
    );

    test('Expense clamps a negative server amount to zero', () {
      final expense = Expense.fromJson(<String, dynamic>{
        'id': 'e1',
        'amount': -500,
        'category': ExpenseCategory.rent.storageValue,
      });

      expect(expense, isNotNull);
      expect(expense!.amount, Money.zero);
      expect(expense.category, ExpenseCategory.rent);
    });

    test('Payment stores a positive amount; direction is a separate field', () {
      final payment = Payment.fromJson(<String, dynamic>{
        'id': 'pay1',
        'amount': -2000,
        'partyId': 'c1',
        'partyType': PaymentPartyType.supplier.storageValue,
      });

      expect(payment, isNotNull);
      expect(
        payment!.amount,
        const Money(2000),
        reason: 'the sign is stripped',
      );
      expect(payment.partyType, PaymentPartyType.supplier);
      expect(payment.isFromCustomer, isFalse);
    });

    test('unknown enum indexes fall back to a safe default', () {
      expect(SaleStatus.fromStorage(99), SaleStatus.draft);
      expect(PurchaseStatus.fromStorage('nonsense'), PurchaseStatus.draft);
      expect(ExpenseCategory.fromStorage(null), ExpenseCategory.other);
      expect(PaymentMethod.fromStorage(-5), PaymentMethod.cash);
    });

    test('JSON round-trips a Product without losing money precision', () {
      final original = Product(
        id: 'p9',
        sku: 'SKU-9',
        unit: ProductUnit.box,
        name: 'منتج',
        unitCost: const Money(1234),
        salePrice: const Money(2345),
        stockQuantity: 7,
        createdAt: now,
        updatedAt: now,
      );

      final restored = Product.fromJson(original.toJson());

      expect(restored, isNotNull);
      expect(restored!.unitCost, const Money(1234));
      expect(restored.salePrice, const Money(2345));
      expect(restored.stockQuantity, 7);
      expect(restored.sku, 'SKU-9');
      expect(restored.unit, ProductUnit.box);
      expect(restored.toJson()['stockQuantity'], 7);
    });

    test('Product.fromJson clamps a negative stock quantity to zero', () {
      final product = Product.fromJson(<String, dynamic>{
        'id': 'p1',
        'name': 'x',
        'stockQuantity': -5,
      });

      expect(product!.stockQuantity, 0);
    });
  });

  group('Hive type ID compatibility', () {
    test('AppSettings keeps its original frozen ID 0', () {
      expect(
        AppSettingsAdapter.hiveTypeId,
        0,
        reason: 'ID 0 shipped in the first release and must never change',
      );
      expect(HiveTypeIds.appSettings, 0);
    });

    test('every model has a unique ID', () {
      final ids = <int>{
        HiveTypeIds.appSettings,
        HiveTypeIds.product,
        HiveTypeIds.customer,
        HiveTypeIds.supplier,
        HiveTypeIds.sale,
        HiveTypeIds.saleItem,
        HiveTypeIds.purchase,
        HiveTypeIds.purchaseItem,
        HiveTypeIds.expense,
        HiveTypeIds.payment,
      };
      expect(ids.length, 10, reason: 'IDs must not collide');
    });

    test('adapters report the IDs declared in the registry', () {
      expect(ProductAdapter().typeId, HiveTypeIds.product);
      expect(CustomerAdapter().typeId, HiveTypeIds.customer);
      expect(SupplierAdapter().typeId, HiveTypeIds.supplier);
      expect(SaleAdapter().typeId, HiveTypeIds.sale);
      expect(SaleItemAdapter().typeId, HiveTypeIds.saleItem);
      expect(PurchaseAdapter().typeId, HiveTypeIds.purchase);
      expect(PurchaseItemAdapter().typeId, HiveTypeIds.purchaseItem);
      expect(ExpenseAdapter().typeId, HiveTypeIds.expense);
      expect(PaymentAdapter().typeId, HiveTypeIds.payment);
    });
  });

  group('Hive round-trips', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('store_models_test');
      Hive.init(tempDir.path);
      LocalStorage.registerAdapters();
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('Product survives a write and read cycle', () async {
      final box = await Hive.openBox<dynamic>('products');
      final product = Product(
        id: 'p1',
        name: 'شاي',
        barcode: '6221000',
        unitCost: const Money(800),
        salePrice: const Money(1200),
        stockQuantity: 40,
        reorderLevel: 10,
        createdAt: now,
        updatedAt: now,
      );

      await box.put('p1', product);
      final restored = box.get('p1') as Product;

      expect(restored, product);
      expect(restored.name, 'شاي');
      expect(restored.unitCost, const Money(800));
      expect(restored.stockQuantity, 40);
      expect(restored.createdAt, now);
    });

    test('Sale survives a round trip with nested line items', () async {
      final box = await Hive.openBox<dynamic>('sales');
      final sale = Sale(
        id: 's2',
        invoiceNumber: 'INV-002',
        createdAt: now,
        items: [
          SaleItem(
            productId: 'p1',
            productName: 'شاي',
            quantity: 2,
            serverItemId: 345,
            unitPrice: const Money(1200),
            unitCost: const Money(800),
            discount: const Money(10),
            discountIsPercentage: true,
          ),
        ],
        discount: const Money(5),
        discountIsPercentage: true,
      );

      await box.put('s2', sale);
      final restored = box.get('s2') as Sale;

      expect(restored.items.length, 1);
      expect(restored.items.first.productName, 'شاي');
      expect(restored.items.first.quantity, 2);
      expect(restored.items.first.serverItemId, 345);
      expect(restored.items.first.unitPrice, const Money(1200));
      expect(restored.items.first.discountIsPercentage, isTrue);
      expect(
        restored.total,
        sale.total,
        reason: 'derived totals must survive unchanged',
      );
    });

    test('Purchase survives a round trip', () async {
      final box = await Hive.openBox<dynamic>('purchases');
      final purchase = Purchase(
        id: 'pu1',
        invoiceNumber: 'PUR-001',
        createdAt: now,
        items: [
          PurchaseItem(
            productId: 'p1',
            productName: 'شاي',
            quantity: 10,
            unitCost: const Money(800),
            serverItemId: 73,
          ),
        ],
        paid: const Money(3000),
        returnedAmount: const Money(500),
      );

      await box.put('pu1', purchase);
      final restored = box.get('pu1') as Purchase;

      expect(restored.items.first.quantity, 10);
      expect(restored.purchaseCost, const Money(8000));
      expect(restored.returnedAmount, const Money(500));
      expect(restored.netTotal, const Money(7500));
      expect(restored.remaining, const Money(4500));
      expect(restored.items.first.serverItemId, 73);
      expect(restored.id, purchase.id);
      expect(restored.invoiceNumber, purchase.invoiceNumber);
      expect(
        restored.displayInvoiceNumber,
        purchase.displayInvoiceNumber,
        reason: 'the invoice reference remains stable across Hive restarts',
      );
    });

    test(
      'incomplete legacy purchase line remains marked after a Hive round trip',
      () async {
        final box = await Hive.openBox<dynamic>('purchases');
        final purchase = Purchase(
          id: 'legacy-purchase',
          invoiceNumber: 'PUR-LEGACY',
          createdAt: now,
          items: [
            PurchaseItem.fromJson(<String, dynamic>{
              'productId': 'p1',
              'productName': 'قديم',
            })!,
          ],
        );

        await box.put(purchase.id, purchase);
        final restored = box.get(purchase.id) as Purchase;

        expect(restored.items.single.hasUsableFinancialData, isFalse);
        expect(restored.hasCompleteFinancialData, isFalse);
      },
    );

    test('Payment survives a round trip', () async {
      final box = await Hive.openBox<dynamic>('payments');
      final payment = Payment(
        id: 'pay2',
        amount: const Money(3000),
        partyId: 'c1',
        createdAt: now,
        method: PaymentMethod.bankTransfer,
      );

      await box.put('pay2', payment);
      final restored = box.get('pay2') as Payment;

      expect(restored.amount, const Money(3000));
      expect(restored.method, PaymentMethod.bankTransfer);
      expect(restored.createdAt, now);
    });

    test('a legacy record missing later fields loads with defaults', () {
      // Simulates a record written before fields 2..10 existed: only the
      // original two fields are present in the payload.
      final reader = _ScriptedBinaryReader(<int, dynamic>{
        0: 'legacy-1',
        1: 'منتج قديم',
      });

      final restored = ProductAdapter().read(reader);

      expect(restored.id, 'legacy-1');
      expect(restored.name, 'منتج قديم');
      expect(restored.barcode, isNull);
      expect(
        restored.unitCost,
        Money.zero,
        reason: 'a field absent from the record falls back to zero',
      );
      expect(restored.stockQuantity, 0);
      expect(
        restored.isActive,
        true,
        reason: 'a missing bool falls back to its documented default',
      );
    });

    test('arabicLabel returns correct Arabic names for domain enums', () {
      expect(ExpenseCategory.rent.arabicLabel, 'إيجار');
      expect(ExpenseCategory.utilities.arabicLabel, 'فواتير ومرافق');
      expect(ExpenseCategory.salaries.arabicLabel, 'رواتب');
      expect(ExpenseCategory.transport.arabicLabel, 'نقل ومواصلات');
      expect(ExpenseCategory.maintenance.arabicLabel, 'صيانة');
      expect(ExpenseCategory.marketing.arabicLabel, 'تسويق');
      expect(ExpenseCategory.other.arabicLabel, 'أخرى');

      expect(PaymentPartyType.customer.arabicLabel, 'عميل');
      expect(PaymentPartyType.supplier.arabicLabel, 'مورد');

      expect(PaymentMethod.cash.arabicLabel, 'نقداً');
      expect(PaymentMethod.bankTransfer.arabicLabel, 'تحويل بنكي');
      expect(PaymentMethod.mobileWallet.arabicLabel, 'محفظة إلكترونية');
      expect(PaymentMethod.other.arabicLabel, 'أخرى');
    });
  });
}

/// A [BinaryReader] backed by a scripted field map.
///
/// Lets a test hand an adapter an arbitrary on-disk payload — in particular a
/// legacy one missing later fields — without needing a real box file. Only the
/// two primitives the codec actually uses are implemented.
class _ScriptedBinaryReader implements BinaryReader {
  _ScriptedBinaryReader(Map<int, dynamic> fields)
    : _entries = (fields.keys.toList()..sort())
          .map((int key) => MapEntry<int, dynamic>(key, fields[key]))
          .toList();

  /// Field id to value pairs, in the ascending order the codec expects.
  final List<MapEntry<int, dynamic>> _entries;

  bool _countRead = false;
  int _index = 0;

  /// The codec reads the field count once, then alternates key and value.
  @override
  int readByte() {
    if (!_countRead) {
      _countRead = true;
      return _entries.length;
    }
    return _entries[_index].key;
  }

  @override
  dynamic read([int? byteSize]) => _entries[_index++].value;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    '${invocation.memberName} is not used by the codec',
  );
}
