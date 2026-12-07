import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/inventory_calculator.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/inventory/domain/product.dart';
import 'package:small_store_manager/features/pos/application/cart_providers.dart';
import 'package:small_store_manager/features/pos/domain/cart.dart';

/// Builds a product with the given stock for cart tests.
Product _product({
  String id = 'p1',
  String name = 'شاي',
  int stock = 20,
  int price = 1000,
  int cost = 600,
}) {
  final now = DateTime(2026, 1, 1);
  return Product(
    id: id,
    name: name,
    unitCost: Money(cost),
    salePrice: Money(price),
    stockQuantity: stock,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('CartLine', () {
    test('snapshots price and cost from the product', () {
      final line = CartLine.fromProduct(_product(price: 1500, cost: 900));
      expect(line.unitPrice, const Money(1500));
      expect(line.unitCost, const Money(900));
      expect(line.quantity, 1);
    });

    test('computes subtotal, cost and profit exactly', () {
      final line = CartLine.fromProduct(
        _product(price: 1000, cost: 600),
        quantity: 3,
      );
      expect(line.subtotal, const Money(3000));
      expect(line.cost, const Money(1800));
      expect(line.profit, const Money(1200));
    });

    test('clamps a line discount larger than the subtotal', () {
      final line = CartLine(
        productId: 'p1',
        productName: 'شاي',
        quantity: 1,
        unitPrice: const Money(1000),
        unitCost: const Money(600),
        discount: const Money(5000),
      );
      expect(line.total, Money.zero);
    });

    test('rejects a negative quantity at construction', () {
      expect(
        () => CartLine.fromProduct(_product(), quantity: -1),
        throwsA(isA<CalculationException>()),
      );
    });
  });

  group('CartState totals', () {
    CartState cartWithTwoLines() => CartState(
      lines: [
        CartLine.fromProduct(
          _product(id: 'p1', price: 1000, cost: 600),
          quantity: 2,
        ),
        CartLine.fromProduct(
          _product(id: 'p2', price: 500, cost: 300),
          quantity: 3,
        ),
      ],
    );

    test('sums the subtotal across lines', () {
      expect(cartWithTwoLines().subtotal, const Money(3500)); // 2000+1500
    });

    test('computes total with an absolute invoice discount', () {
      final cart = cartWithTwoLines().copyWith(
        invoiceDiscount: const Money(500),
      );
      expect(cart.appliedDiscount, const Money(500));
      expect(cart.total, const Money(3000));
    });

    test('computes total with a percentage invoice discount', () {
      final cart = cartWithTwoLines().copyWith(
        invoiceDiscount: const Money(10),
        invoiceDiscountIsPercentage: true,
      );
      expect(cart.appliedDiscount, const Money(350));
      expect(cart.total, const Money(3150));
    });

    test('computes profit across lines', () {
      final cart = cartWithTwoLines();
      expect(cart.costOfGoods, const Money(2100)); // 1200+900
      expect(cart.profit, const Money(1400));
    });

    test('a cash sale leaves nothing remaining', () {
      final cart = cartWithTwoLines().copyWith(paid: const Money(3500));
      expect(cart.remaining, Money.zero);
      expect(cart.isSettled, isTrue);
      expect(cart.isCredit, isFalse);
    });

    test('a partial payment leaves a credit', () {
      final cart = cartWithTwoLines().copyWith(paid: const Money(1000));
      expect(cart.remaining, const Money(2500));
      expect(cart.isCredit, isTrue);
    });

    test('an overpayment never produces a negative remainder', () {
      final cart = cartWithTwoLines().copyWith(paid: const Money(9999));
      expect(cart.remaining, Money.zero);
    });

    test('an empty cart cannot produce a sale', () {
      expect(
        () => const CartState().toSale(id: 'x', invoiceNumber: 'INV-1'),
        throwsA(isA<CalculationException>()),
      );
    });

    test('toSale carries lines, discount and paid amount', () {
      final cart = cartWithTwoLines().copyWith(
        paid: const Money(1000),
        customerId: 'c1',
        customerName: 'أحمد',
      );
      final sale = cart.toSale(id: 's1', invoiceNumber: 'INV-000001');

      expect(sale.items.length, 2);
      expect(sale.total, const Money(3500));
      expect(sale.paid, const Money(1000));
      expect(sale.remaining, const Money(2500));
      expect(sale.customerId, 'c1');
    });

    test('lineFor finds a line and returns null otherwise', () {
      final cart = cartWithTwoLines();
      expect(cart.lineFor('p1'), isNotNull);
      expect(cart.lineFor('nope'), isNull);
    });

    test('totalQuantity sums units across lines', () {
      expect(cartWithTwoLines().totalQuantity, 5);
    });
  });

  group('CartNotifier', () {
    test('adds a product and merges a repeat add into the same line', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);

      notifier.addProduct(_product(id: 'p1'));
      notifier.addProduct(_product(id: 'p1'));

      final cart = container.read(cartProvider);
      expect(cart.lines.length, 1);
      expect(cart.lines.first.quantity, 2);
    });

    test('rejects adding more than the stock on hand', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);

      expect(
        () => notifier.addProduct(_product(stock: 3), quantity: 5),
        throwsA(isA<CalculationException>()),
      );
      expect(container.read(cartProvider).isEmpty, isTrue);
    });

    test('decrementing to zero removes the line', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);

      notifier.addProduct(_product(id: 'p1'));
      notifier.decrement('p1');
      expect(container.read(cartProvider).isEmpty, isTrue);
    });

    test('payInFull sets paid to the full total', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);

      notifier.addProduct(_product(id: 'p1', price: 1000), quantity: 3);
      notifier.payInFull();

      final cart = container.read(cartProvider);
      expect(cart.paid, const Money(3000));
      expect(cart.remaining, Money.zero);
    });

    test('a negative paid amount is clamped to zero', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(cartProvider.notifier).setPaid(const Money(-500));
      expect(container.read(cartProvider).paid, Money.zero);
    });

    test('clear empties the basket', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);
      notifier.addProduct(_product());
      notifier.clear();
      expect(container.read(cartProvider).isEmpty, isTrue);
    });
  });
}
