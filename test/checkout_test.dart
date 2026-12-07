import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/features/inventory/data/product_repository.dart';
import 'package:small_store_manager/features/inventory/domain/product.dart';
import 'package:small_store_manager/features/pos/application/checkout_service.dart';
import 'package:small_store_manager/features/pos/domain/cart.dart';
import 'package:small_store_manager/features/sales/data/sale_repository.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';

/// Guards the inventory guarantee: a sale either completes fully (stock down
/// once, invoice saved) or leaves stock exactly as it was.
void main() {
  late Directory tempDir;
  late ProductRepository products;
  late SaleRepository sales;
  late CheckoutService checkout;

  Product makeProduct(String id, int stock) => Product(
    id: id,
    name: 'منتج $id',
    unitCost: const Money(600),
    salePrice: const Money(1000),
    stockQuantity: stock,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  CartState cartOf(List<CartLine> lines, {Money paid = Money.zero}) =>
      CartState(lines: lines, paid: paid);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('checkout_test');
    Hive.init(tempDir.path);
    LocalStorage.registerAdapters();
    HiveDataSource.setActiveTenant(
      userId: 'checkout-user',
      storeId: 'checkout-store',
      branchId: 'checkout-branch',
    );
    products = ProductRepository();
    sales = SaleRepository();
    checkout = CheckoutService(
      saleRepository: sales,
      productRepository: products,
    );
  });

  tearDown(() async {
    await Hive.close();
    HiveDataSource.resetTenantScopeForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test(
    'a completed sale decrements stock exactly once and records the sale',
    () async {
      await products.save(makeProduct('p1', 10));
      await products.save(makeProduct('p2', 5));

      final sale = await checkout.complete(
        cartOf([
          CartLine.fromProduct(makeProduct('p1', 10), quantity: 3),
          CartLine.fromProduct(makeProduct('p2', 5), quantity: 2),
        ], paid: const Money(4000)),
      );

      expect((await products.getById('p1'))!.stockQuantity, 7);
      expect((await products.getById('p2'))!.stockQuantity, 3);
      expect(await sales.getById(sale.id), isNotNull);
    },
  );

  test('stock is restored when the invoice cannot be written', () async {
    await products.save(makeProduct('p1', 10));

    // Closing Hive makes the sale write fail while the stock update has
    // already been applied, which is exactly the partial-failure case.
    final service = CheckoutService(
      saleRepository: _ExplodingSaleRepository(),
      productRepository: products,
    );

    await expectLater(
      service.complete(
        cartOf([CartLine.fromProduct(makeProduct('p1', 10), quantity: 4)]),
      ),
      throwsA(isA<Object>()),
    );

    expect(
      (await products.getById('p1'))!.stockQuantity,
      10,
      reason: 'a failed sale must not leave stock deducted',
    );
  });

  test('an empty cart is refused', () async {
    await expectLater(
      checkout.complete(const CartState()),
      throwsA(isA<CheckoutException>()),
    );
  });

  test('selling more than is in stock is refused', () async {
    await products.save(makeProduct('p1', 2));

    await expectLater(
      checkout.complete(
        cartOf([CartLine.fromProduct(makeProduct('p1', 2), quantity: 5)]),
      ),
      throwsA(isA<CheckoutException>()),
    );
    expect(
      (await products.getById('p1'))!.stockQuantity,
      2,
      reason: 'stock must be untouched when the sale is refused',
    );
  });

  test('a negative payment is refused', () async {
    await products.save(makeProduct('p1', 10));

    await expectLater(
      checkout.complete(
        cartOf([
          CartLine.fromProduct(makeProduct('p1', 10), quantity: 1),
        ], paid: const Money(-100)),
      ),
      throwsA(isA<Object>()),
    );
    expect((await products.getById('p1'))!.stockQuantity, 10);
  });
}

/// Fails every write, simulating a server/storage outage mid-checkout.
class _ExplodingSaleRepository implements SaleRepository {
  @override
  Future<Sale?> getById(String id, {TenantBinding? scope}) async => null;

  @override
  Future<List<Sale>> getAll() async => const <Sale>[];

  @override
  Future<String> nextInvoiceNumber() async => 'PUR-FAIL';

  @override
  Future<void> save(Sale sale, {TenantBinding? scope}) async =>
      throw StateError('storage unavailable');

  @override
  Future<List<Sale>> salesOnDay(DateTime when) async => const <Sale>[];
}
