import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/inventory_calculator.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/inventory/data/product_repository.dart';
import 'package:small_store_manager/features/inventory/domain/product.dart';

/// Builds a product for query tests.
Product _product({
  required String id,
  required String name,
  String? barcode,
  String? sku,
  int stock = 10,
  int reorder = 5,
  int price = 1000,
  bool active = true,
  String? categoryId,
}) {
  final now = DateTime(2026, 1, 1);
  return Product(
    id: id,
    name: name,
    barcode: barcode,
    sku: sku,
    categoryId: categoryId,
    unitCost: const Money(600),
    salePrice: Money(price),
    stockQuantity: stock,
    reorderLevel: reorder,
    isActive: active,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('ProductRepository.applyQuery', () {
    test('matches by name, ignoring case', () {
      final result = ProductRepository.applyQuery([
        _product(id: '1', name: 'شاي'),
      ], search: 'شا');
      expect(result.length, 1);
    });

    test('matches by barcode and by SKU', () {
      final products = [
        _product(id: '1', name: 'أ', barcode: '6221000', sku: 'SKU-A'),
        _product(id: '2', name: 'ب'),
      ];
      expect(ProductRepository.applyQuery(products, search: '6221').length, 1);
      expect(ProductRepository.applyQuery(products, search: 'sku-a').length, 1);
    });

    test('returns nothing for a term that matches no product', () {
      final result = ProductRepository.applyQuery([
        _product(id: '1', name: 'شاي'),
      ], search: 'zzzz');
      expect(result, isEmpty);
    });

    test('active filter excludes archived products', () {
      final products = [
        _product(id: '1', name: 'نشط'),
        _product(id: '2', name: 'مؤرشف', active: false),
      ];
      final result = ProductRepository.applyQuery(
        products,
        filter: ProductFilter.active,
      );
      expect(result.length, 1);
      expect(result.first.id, '1');
    });

    test('low-stock filter keeps products at or below the reorder level', () {
      final products = [
        _product(id: '1', name: 'منخفض', stock: 5, reorder: 5),
        _product(id: '2', name: 'متوفر', stock: 50, reorder: 5),
      ];
      final result = ProductRepository.applyQuery(
        products,
        filter: ProductFilter.lowStock,
      );
      expect(result.length, 1);
      expect(result.first.id, '1');
    });

    test('out-of-stock filter keeps only zero-stock products', () {
      final products = [
        _product(id: '1', name: 'صفر', stock: 0),
        _product(id: '2', name: 'موجود', stock: 3),
      ];
      final result = ProductRepository.applyQuery(
        products,
        filter: ProductFilter.outOfStock,
      );
      expect(result.length, 1);
      expect(result.first.id, '1');
    });

    test('filters by category', () {
      final products = [
        _product(id: '1', name: 'أ', categoryId: 'c1'),
        _product(id: '2', name: 'ب', categoryId: 'c2'),
      ];
      final result = ProductRepository.applyQuery(products, categoryId: 'c2');
      expect(result.length, 1);
      expect(result.first.id, '2');
    });

    test('sorts by name alphabetically', () {
      final products = [
        _product(id: '1', name: 'ي'),
        _product(id: '2', name: 'أ'),
        _product(id: '3', name: 'م'),
      ];
      final result = ProductRepository.applyQuery(
        products,
        sort: ProductSort.name,
      );
      expect(result.map((Product p) => p.name), <String>['أ', 'م', 'ي']);
    });

    test('sorts by stock ascending for a restock list', () {
      final products = [
        _product(id: '1', name: 'أ', stock: 30),
        _product(id: '2', name: 'ب', stock: 2),
        _product(id: '3', name: 'ج', stock: 10),
      ];
      final result = ProductRepository.applyQuery(
        products,
        sort: ProductSort.stockAscending,
      );
      expect(result.map((Product p) => p.stockQuantity), <int>[2, 10, 30]);
    });

    test('sorts by price descending', () {
      final products = [
        _product(id: '1', name: 'أ', price: 100),
        _product(id: '2', name: 'ب', price: 900),
      ];
      final result = ProductRepository.applyQuery(
        products,
        sort: ProductSort.priceDescending,
      );
      expect(result.first.id, '2');
    });

    test('an empty query with no filters returns everything', () {
      final products = [
        _product(id: '1', name: 'أ'),
        _product(id: '2', name: 'ب', active: false),
      ];
      final result = ProductRepository.applyQuery(
        products,
        filter: ProductFilter.all,
      );
      expect(result.length, 2);
    });
  });

  group('Product derived values', () {
    test('flags low stock at or below the reorder level', () {
      expect(
        _product(id: '1', name: 'x', stock: 5, reorder: 5).isLowStock,
        isTrue,
      );
      expect(
        _product(id: '1', name: 'x', stock: 6, reorder: 5).isLowStock,
        isFalse,
      );
    });

    test('computes stock value from cost and quantity', () {
      final product = _product(id: '1', name: 'x', stock: 10);
      expect(product.stockValue, const Money(6000));
    });

    test('computes potential profit exactly', () {
      final product = _product(id: '1', name: 'x', stock: 3, price: 1000);
      expect(product.potentialProfit, const Money(1200));
    });
  });

  group('InventoryCalculator regression', () {
    test('a sale reduces stock by the sold quantity', () {
      expect(
        InventoryCalculator.stockAfterSale(currentStock: 50, quantity: 12),
        38,
      );
    });

    test('selling the exact remaining stock is allowed', () {
      expect(
        InventoryCalculator.stockAfterSale(currentStock: 10, quantity: 10),
        0,
      );
    });

    test('selling more than available is rejected', () {
      expect(
        () => InventoryCalculator.stockAfterSale(currentStock: 5, quantity: 10),
        throwsA(isA<CalculationException>()),
      );
    });
  });
}
