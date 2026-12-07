import 'package:flutter/foundation.dart';

import '../../../core/finance/inventory_calculator.dart' show QuantityGuard;
import '../../../core/finance/money.dart';
import '../../inventory/domain/product.dart';
import '../domain/purchase_item.dart';

/// Purchase line being assembled on screen.
@immutable
class PurchaseLine {
  const PurchaseLine({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitCost,
    this.discount = Money.zero,
    this.discountIsPercentage = false,
  });

  /// Builds a line from a catalogue product.
  factory PurchaseLine.fromProduct(
    Product product, {
    required int quantity,
    required Money unitCost,
  }) {
    QuantityGuard.requireQuantity(quantity);
    return PurchaseLine(
      productId: product.id,
      productName: product.name,
      quantity: quantity,
      unitCost: unitCost,
    );
  }

  /// Product being purchased.
  final String productId;

  /// Product name at the time of purchase.
  final String productName;

  /// Units received; never negative.
  final int quantity;

  /// Cost per unit.
  final Money unitCost;

  /// Line discount.
  final Money discount;

  /// Whether [discount] is a percentage.
  final bool discountIsPercentage;

  /// Line total after discount.
  Money get total => toItem().total;

  /// Converts to a persisted invoice line.
  PurchaseItem toItem() => PurchaseItem(
    productId: productId,
    productName: productName,
    quantity: quantity,
    unitCost: unitCost,
    discount: discount,
    discountIsPercentage: discountIsPercentage,
  );

  /// Returns a copy with the given fields replaced.
  PurchaseLine copyWith({int? quantity, Money? unitCost}) => PurchaseLine(
    productId: productId,
    productName: productName,
    quantity: quantity ?? this.quantity,
    unitCost: unitCost ?? this.unitCost,
    discount: discount,
    discountIsPercentage: discountIsPercentage,
  );
}
