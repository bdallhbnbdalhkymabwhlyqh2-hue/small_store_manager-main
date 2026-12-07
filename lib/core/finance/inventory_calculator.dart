import 'money.dart';

/// Raised when an input violates an invariant the domain requires.
///
/// [message] is already written for direct display to the user.
class CalculationException implements Exception {
  const CalculationException(this.message);

  /// Human-readable reason the calculation was rejected.
  final String message;

  @override
  String toString() => 'CalculationException: $message';
}

/// Quantity and price guards shared by every calculation and model.
///
/// Invalid values are rejected rather than clamped, so a bad input surfaces
/// instead of quietly becoming a wrong number.
class QuantityGuard {
  const QuantityGuard._();

  /// Upper bound on any single quantity, guarding against overflow.
  static const int maxQuantity = 100000000;

  /// Validates a quantity, rejecting negative and oversized values.
  static int requireQuantity(int quantity) {
    if (quantity < 0) {
      throw const CalculationException('الكمية لا يمكن أن تكون سالبة');
    }
    if (quantity > maxQuantity) {
      throw CalculationException('الكمية تتجاوز الحد المسموح ($maxQuantity)');
    }
    return quantity;
  }

  /// Validates a non-negative price.
  static Money requirePrice(Money price, {String label = 'السعر'}) {
    if (price.isNegative) {
      throw CalculationException('$label لا يمكن أن يكون سالباً');
    }
    return price;
  }

  /// Validates a stock level, which may not be negative.
  static int requireStock(int stock) {
    if (stock < 0) {
      throw const CalculationException('المخزون لا يمكن أن يكون سالباً');
    }
    if (stock > maxQuantity) {
      throw CalculationException('المخزون يتجاوز الحد المسموح ($maxQuantity)');
    }
    return stock;
  }
}

/// Stock arithmetic, kept separate from money arithmetic.
///
/// Stock can legitimately decrease only as far as zero; overselling must be
/// rejected upstream rather than producing a negative level.
class InventoryCalculator {
  const InventoryCalculator._();

  /// New stock level after a signed [quantityChange].
  ///
  /// [quantityChange] may be negative (a sale) or positive (a purchase); it is
  /// validated as a *magnitude* here so that a sale is not mistaken for an
  /// invalid negative quantity. Only the resulting level must stay
  /// non-negative.
  static int resultingStock({
    required int currentStock,
    required int quantityChange,
  }) {
    QuantityGuard.requireStock(currentStock);
    final magnitude = quantityChange.abs();
    QuantityGuard.requireQuantity(magnitude);
    final result = currentStock + quantityChange;
    if (result < 0) {
      throw const CalculationException(
        'الكمية المطلوبة أكبر من المخزون المتوفر',
      );
    }
    return result;
  }

  /// Stock level after selling [quantity] units.
  static int stockAfterSale({
    required int currentStock,
    required int quantity,
  }) {
    return resultingStock(
      currentStock: currentStock,
      quantityChange: -QuantityGuard.requireQuantity(quantity),
    );
  }

  /// Stock level after receiving [quantity] units.
  static int stockAfterPurchase({
    required int currentStock,
    required int quantity,
  }) {
    return resultingStock(
      currentStock: currentStock,
      quantityChange: QuantityGuard.requireQuantity(quantity),
    );
  }

  /// Whether stock has fallen to or below the reorder threshold.
  static bool needsRestock({required int stock, required int reorderLevel}) {
    QuantityGuard.requireStock(stock);
    QuantityGuard.requireQuantity(reorderLevel);
    return stock <= reorderLevel;
  }

  /// Total value of stock on hand: `unitCost * quantity`.
  static Money stockValue({required int quantity, required Money unitCost}) {
    QuantityGuard.requireQuantity(quantity);
    QuantityGuard.requirePrice(unitCost, label: 'سعر التكلفة');
    return unitCost * quantity;
  }
}
