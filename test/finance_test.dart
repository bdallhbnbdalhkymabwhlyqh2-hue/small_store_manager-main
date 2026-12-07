import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/finance_calculator.dart';
import 'package:small_store_manager/core/finance/inventory_calculator.dart';
import 'package:small_store_manager/core/finance/money.dart';

void main() {
  group('Money', () {
    test('stores an exact integer number of Rials', () {
      expect(const Money(12500).units, 12500);
    });

    test('adds and subtracts exactly, with no floating-point drift', () {
      // The classic float failure: 0.1 + 0.2 != 0.3.
      // In integer units this is exact by construction.
      expect(const Money(1) + const Money(2), const Money(3));
      expect(const Money(10) - const Money(3), const Money(7));
    });

    test('accumulates a thousand additions without drift', () {
      var total = Money.zero;
      for (var i = 0; i < 1000; i++) {
        total += const Money(1);
      }
      expect(total.units, 1000);
    });

    test('multiplies by an integer quantity exactly', () {
      expect(const Money(250) * 3, const Money(750));
    });

    test('can never represent NaN or Infinity', () {
      // A double input of NaN/Infinity is normalised at the boundary.
      expect(Money.from(double.nan).units, 0);
      expect(Money.from(double.infinity).units, 0);
      expect(Money.from(double.negativeInfinity).units, 0);
    });

    test('rounds fractional input away from zero', () {
      expect(Money.from(10.5).units, 11);
      expect(Money.from(-10.5).units, -11);
    });

    test('parses API values including strings', () {
      expect(Money.tryParse(1500), const Money(1500));
      expect(Money.tryParse('1500'), const Money(1500));
      expect(Money.tryParse('1,500'), const Money(1500));
      expect(Money.tryParse('1500.6'), const Money(1501));
      expect(Money.tryParse('abc'), isNull);
      expect(Money.tryParse(null), isNull);
      expect(Money.tryParse(double.nan), isNull);
    });

    test('supports comparison and absolute value', () {
      expect(const Money(10) > const Money(5), isTrue);
      expect(const Money(5) < const Money(10), isTrue);
      expect(const Money(-10).absolute, const Money(10));
      expect(Money.zero.isZero, isTrue);
    });

    test('serialises to an integer, never a double', () {
      expect(const Money(1500).toJson(), 1500);
      expect(const Money(1500).toJson(), isA<int>());
    });
  });

  group('QuantityGuard', () {
    test('rejects negative quantities', () {
      expect(
        () => QuantityGuard.requireQuantity(-1),
        throwsA(isA<CalculationException>()),
      );
    });

    test('rejects absurdly large quantities', () {
      expect(
        () => QuantityGuard.requireQuantity(QuantityGuard.maxQuantity + 1),
        throwsA(isA<CalculationException>()),
      );
    });

    test('accepts zero and normal quantities', () {
      expect(QuantityGuard.requireQuantity(0), 0);
      expect(QuantityGuard.requireQuantity(500), 500);
    });

    test('rejects negative prices', () {
      expect(
        () => QuantityGuard.requirePrice(const Money(-5)),
        throwsA(isA<CalculationException>()),
      );
    });
  });
  group('Subtotal and discount', () {
    test('computes a line subtotal from unit price and quantity', () {
      expect(
        FinanceCalculator.lineSubtotal(
          unitPrice: const Money(250),
          quantity: 4,
        ),
        const Money(1000),
      );
    });

    test('sums subtotals across multiple lines', () {
      final total = FinanceCalculator.subtotalOf([
        (unitPrice: const Money(250), quantity: 2),
        (unitPrice: const Money(100), quantity: 3),
      ]);
      expect(total, const Money(800)); // 500 + 300
    });

    test('rejects a negative quantity when computing a subtotal', () {
      expect(
        () => FinanceCalculator.lineSubtotal(
          unitPrice: const Money(100),
          quantity: -2,
        ),
        throwsA(isA<CalculationException>()),
      );
    });

    test('applies a fixed discount', () {
      expect(
        FinanceCalculator.discountAmount(
          subtotal: const Money(1000),
          discount: const Money(150),
        ),
        const Money(150),
      );
    });

    test('applies a percentage discount exactly', () {
      expect(
        FinanceCalculator.discountAmount(
          subtotal: const Money(1000),
          discount: const Money(10),
          isPercentage: true,
        ),
        const Money(100),
      );
    });

    test('clamps a discount that exceeds the subtotal', () {
      expect(
        FinanceCalculator.discountAmount(
          subtotal: const Money(1000),
          discount: const Money(5000),
        ),
        const Money(1000),
        reason: 'a discount can never exceed the subtotal',
      );
    });

    test('treats a negative discount as zero', () {
      expect(
        FinanceCalculator.discountAmount(
          subtotal: const Money(1000),
          discount: const Money(-100),
        ),
        Money.zero,
      );
    });

    test('rounds a fractional percentage deterministically', () {
      // 10% of 1055 = 105.5, rounded away from zero to 106.
      expect(
        FinanceCalculator.percentageOf(const Money(1055), const Money(10)),
        const Money(106),
      );
    });
  });

  group('Total, paid and remaining', () {
    test('computes total after a discount', () {
      expect(
        FinanceCalculator.total(
          subtotal: const Money(1000),
          discount: const Money(250),
        ),
        const Money(750),
      );
    });

    test('never returns a negative total', () {
      expect(
        FinanceCalculator.total(
          subtotal: const Money(500),
          discount: const Money(900),
        ),
        Money.zero,
      );
    });

    test('computes remaining after a partial payment', () {
      expect(
        FinanceCalculator.remaining(
          total: const Money(1000),
          paid: const Money(400),
        ),
        const Money(600),
      );
    });

    test('floors remaining at zero on overpayment', () {
      expect(
        FinanceCalculator.remaining(
          total: const Money(1000),
          paid: const Money(1500),
        ),
        Money.zero,
        reason: 'overpayment is a credit, not negative debt',
      );
    });

    test('treats a fully paid invoice as settled', () {
      expect(
        FinanceCalculator.isSettled(
          total: const Money(1000),
          paid: const Money(1000),
        ),
        isTrue,
      );
      expect(
        FinanceCalculator.isSettled(
          total: const Money(1000),
          paid: const Money(999),
        ),
        isFalse,
      );
    });
  });
  group('Debt, balances and profit', () {
    test('computes customer debt as the unpaid portion', () {
      expect(
        FinanceCalculator.customerDebt(
          total: const Money(2000),
          paid: const Money(500),
        ),
        const Money(1500),
      );
    });

    test('computes supplier balance as purchases minus payments', () {
      expect(
        FinanceCalculator.supplierBalance(
          purchaseTotal: const Money(3000),
          paidAmount: const Money(1000),
        ),
        const Money(2000),
      );
    });

    test('supplier balance never goes negative', () {
      expect(
        FinanceCalculator.supplierBalance(
          purchaseTotal: const Money(1000),
          paidAmount: const Money(2500),
        ),
        Money.zero,
      );
    });

    test('computes purchase cost across lines', () {
      final cost = FinanceCalculator.purchaseCost([
        (unitCost: const Money(600), quantity: 2),
        (unitCost: const Money(150), quantity: 4),
      ]);
      expect(cost, const Money(1800)); // 1200 + 600
    });

    test('computes gross profit', () {
      expect(
        FinanceCalculator.profit(
          revenue: const Money(5000),
          costOfGoods: const Money(3200),
        ),
        const Money(1800),
      );
    });

    test('reports a loss as a negative profit', () {
      expect(
        FinanceCalculator.profit(
          revenue: const Money(1000),
          costOfGoods: const Money(2500),
        ),
        const Money(-1500),
      );
    });

    test('rejects negative revenue when computing profit', () {
      expect(
        () => FinanceCalculator.profit(
          revenue: const Money(-1),
          costOfGoods: const Money(0),
        ),
        throwsA(isA<CalculationException>()),
      );
    });

    test('computes net profit after expenses', () {
      expect(
        FinanceCalculator.netProfit(
          revenue: const Money(5000),
          costOfGoods: const Money(3000),
          expenses: const Money(500),
        ),
        const Money(1500),
      );
    });

    test('sums expenses and rejects a negative one', () {
      expect(
        FinanceCalculator.totalExpenses([const Money(100), const Money(250)]),
        const Money(350),
      );
      expect(
        () => FinanceCalculator.totalExpenses([const Money(-1)]),
        throwsA(isA<CalculationException>()),
      );
    });

    test('computes a profit margin percentage', () {
      expect(
        FinanceCalculator.profitMargin(
          revenue: const Money(1000),
          costOfGoods: const Money(750),
        ),
        25,
      );
    });

    test('profit margin is zero when revenue is zero', () {
      expect(
        FinanceCalculator.profitMargin(
          revenue: Money.zero,
          costOfGoods: const Money(500),
        ),
        0,
      );
    });
  });

  group('Inventory quantities', () {
    test('reduces stock after a sale', () {
      expect(
        InventoryCalculator.stockAfterSale(currentStock: 50, quantity: 12),
        38,
      );
    });

    test('increases stock after a purchase', () {
      expect(
        InventoryCalculator.stockAfterPurchase(currentStock: 50, quantity: 25),
        75,
      );
    });

    test('refuses to sell more than is in stock', () {
      expect(
        () => InventoryCalculator.stockAfterSale(currentStock: 5, quantity: 10),
        throwsA(isA<CalculationException>()),
        reason: 'stock must never go negative',
      );
    });

    test('allows selling the exact remaining stock', () {
      expect(
        InventoryCalculator.stockAfterSale(currentStock: 10, quantity: 10),
        0,
      );
    });

    test('rejects a negative sale quantity', () {
      expect(
        () =>
            InventoryCalculator.stockAfterSale(currentStock: 10, quantity: -5),
        throwsA(isA<CalculationException>()),
      );
    });

    test('flags stock at or below the reorder level', () {
      expect(
        InventoryCalculator.needsRestock(stock: 5, reorderLevel: 5),
        isTrue,
      );
      expect(
        InventoryCalculator.needsRestock(stock: 6, reorderLevel: 5),
        isFalse,
      );
    });

    test('values stock on hand', () {
      expect(
        InventoryCalculator.stockValue(
          quantity: 10,
          unitCost: const Money(250),
        ),
        const Money(2500),
      );
    });
  });
}
