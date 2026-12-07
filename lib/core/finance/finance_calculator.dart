import 'inventory_calculator.dart';
import 'money.dart';

/// Every monetary calculation in the app, in one place.
///
/// Centralising this prevents two screens from rounding a discount
/// differently, and keeps the guards applied uniformly.
///
/// All arithmetic runs on [Money] integer units, so results are exact and can
/// never drift through accumulated floating-point error.
class FinanceCalculator {
  const FinanceCalculator._();

  /// Line total before any discount: `unitPrice * quantity`.
  static Money lineSubtotal({required Money unitPrice, required int quantity}) {
    QuantityGuard.requireQuantity(quantity);
    QuantityGuard.requirePrice(unitPrice, label: 'سعر الوحدة');
    return unitPrice * quantity;
  }

  /// Applies a discount to [subtotal], clamped so it can never exceed it.
  ///
  /// A negative discount is treated as zero rather than inflating the total.
  static Money discountAmount({
    required Money subtotal,
    required Money discount,
    bool isPercentage = false,
  }) {
    if (discount.isNegative || discount.isZero) return Money.zero;
    if (subtotal.isNegative) return Money.zero;

    final effective = isPercentage
        ? percentageOf(subtotal, discount)
        : discount;

    // Never discount below zero: the customer owes at most the subtotal.
    return effective > subtotal ? subtotal : effective;
  }

  /// Line total after discount.
  static Money lineTotal({
    required Money unitPrice,
    required int quantity,
    Money discount = Money.zero,
    bool discountIsPercentage = false,
  }) {
    final sub = lineSubtotal(unitPrice: unitPrice, quantity: quantity);
    final applied = discountAmount(
      subtotal: sub,
      discount: discount,
      isPercentage: discountIsPercentage,
    );
    return sub - applied;
  }

  /// Sum of every line's subtotal.
  static Money subtotalOf(Iterable<({Money unitPrice, int quantity})> lines) {
    var total = Money.zero;
    for (final line in lines) {
      total += lineSubtotal(unitPrice: line.unitPrice, quantity: line.quantity);
    }
    return total;
  }

  /// Total after discount, guaranteed non-negative.
  ///
  /// [discount] may be an absolute amount or, when [isPercentage] is true, a
  /// whole-number percentage of [subtotal]. It is clamped so the total can
  /// never go below zero.
  static Money total({
    required Money subtotal,
    required Money discount,
    bool isPercentage = false,
  }) {
    final applied = discountAmount(
      subtotal: subtotal,
      discount: discount,
      isPercentage: isPercentage,
    );
    final result = subtotal - applied;
    return result.isNegative ? Money.zero : result;
  }

  /// What the business still owes a supplier: purchases minus payments.
  ///
  /// Returns zero when payments exceed purchases, so a credit balance is never
  /// reported as an amount owed.
  static Money supplierBalance({
    required Money purchaseTotal,
    required Money paidAmount,
  }) {
    final balance = purchaseTotal - paidAmount;
    return balance.isNegative ? Money.zero : balance;
  }

  /// Total cost of purchased goods across all purchase lines.
  static Money purchaseCost(Iterable<({Money unitCost, int quantity})> lines) {
    var total = Money.zero;
    for (final line in lines) {
      QuantityGuard.requireQuantity(line.quantity);
      QuantityGuard.requirePrice(line.unitCost, label: 'سعر التكلفة');
      total += line.unitCost * line.quantity;
    }
    return total;
  }

  /// Gross profit: revenue minus cost of goods sold.
  static Money profit({required Money revenue, required Money costOfGoods}) {
    if (revenue.isNegative || costOfGoods.isNegative) {
      throw const CalculationException('لا يمكن حساب الربح من قيم سالبة');
    }
    return revenue - costOfGoods;
  }

  /// Net profit after subtracting operating [expenses].
  static Money netProfit({
    required Money revenue,
    required Money costOfGoods,
    required Money expenses,
  }) {
    if (expenses.isNegative) {
      throw const CalculationException('المصروفات لا يمكن أن تكون سالبة');
    }
    return profit(revenue: revenue, costOfGoods: costOfGoods) - expenses;
  }

  /// Sum of expense amounts, rejecting any negative entry.
  static Money totalExpenses(Iterable<Money> amounts) {
    var total = Money.zero;
    for (final amount in amounts) {
      if (amount.isNegative) {
        throw const CalculationException('المصروف لا يمكن أن يكون سالباً');
      }
      total += amount;
    }
    return total;
  }

  /// Profit as a percentage of revenue, or zero when revenue is zero.
  ///
  /// Returns a percentage rather than a [Money] because a margin is a ratio.
  static double profitMargin({
    required Money revenue,
    required Money costOfGoods,
  }) {
    if (revenue.isZero) return 0;
    return (profit(revenue: revenue, costOfGoods: costOfGoods).units /
            revenue.units) *
        100;
  }

  /// What percentage [part] is of [whole], rounded to a whole percent.
  ///
  /// Returns zero when [whole] is zero, so the ratio is never NaN or infinite.
  static Money percentOf(Money whole, Money part) {
    if (whole.isZero) return Money.zero;
    return Money(roundHalfAwayFromZero(part.units * 100, whole.units));
  }

  /// Applies a whole-number percentage to [base], rounding half away from zero.
  static Money percentageOf(Money base, Money percent) {
    if (percent.isZero || base.isZero) return Money.zero;
    // Integer math keeps this exact; the added half rounds the quotient.
    return Money(roundHalfAwayFromZero(base.units * percent.units, 100));
  }

  /// Divides [numerator] by [denominator], rounding half away from zero.
  ///
  /// Pure integer arithmetic, so no floating-point rounding can creep in.
  static int roundHalfAwayFromZero(int numerator, int denominator) {
    if (denominator == 0) return 0;
    final negative = (numerator < 0) != (denominator < 0);
    final absNumerator = numerator.abs();
    final absDenominator = denominator.abs();
    final quotient =
        (absNumerator * 2 + absDenominator) ~/ (absDenominator * 2);
    return negative ? -quotient : quotient;
  }

  /// Amount still owed on an invoice: `total - paid`, floored at zero.
  ///
  /// An overpayment yields zero rather than a negative remainder, because debt
  /// is a debt and not a credit.
  static Money remaining({required Money total, required Money paid}) {
    if (paid.isNegative) return total;
    final diff = total - paid;
    return diff.isNegative ? Money.zero : diff;
  }

  /// Debt a customer owes: the unpaid portion of their purchases.
  static Money customerDebt({required Money total, required Money paid}) =>
      remaining(total: total, paid: paid);

  /// Whether an invoice is fully settled.
  static bool isSettled({required Money total, required Money paid}) =>
      remaining(total: total, paid: paid).isZero;
}
