import 'package:flutter/foundation.dart';

import '../../../core/finance/finance_calculator.dart';
import '../../../core/finance/inventory_calculator.dart';
import '../../../core/finance/money.dart';
import '../../inventory/domain/product.dart';
import '../../sales/domain/sale.dart';
import '../../sales/domain/sale_item.dart';

/// One line currently in the POS cart.
///
/// Price and cost are snapshotted from the product when the line is added, so
/// later catalogue edits cannot change an in-progress sale.
@immutable
class CartLine {
  const CartLine({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    required this.unitCost,
    this.discount = Money.zero,
    this.discountIsPercentage = false,
  });

  /// Builds a line from [product], defaulting to one unit.
  factory CartLine.fromProduct(Product product, {int quantity = 1}) {
    QuantityGuard.requireQuantity(quantity);
    return CartLine(
      productId: product.id,
      productName: product.name,
      quantity: quantity,
      unitPrice: product.salePrice,
      unitCost: product.unitCost,
    );
  }

  /// Identifier of the product being sold.
  final String productId;

  /// Product name at the time the line was added.
  final String productName;

  /// Units in this line; always positive.
  final int quantity;

  /// Selling price per unit, snapshotted.
  final Money unitPrice;

  /// Cost per unit, snapshotted for profit reporting.
  final Money unitCost;

  /// Line discount.
  final Money discount;

  /// Whether [discount] is a percentage.
  final bool discountIsPercentage;

  /// Line total before discount.
  Money get subtotal =>
      FinanceCalculator.lineSubtotal(unitPrice: unitPrice, quantity: quantity);

  /// Discount actually applied, clamped to the subtotal.
  Money get appliedDiscount => FinanceCalculator.discountAmount(
    subtotal: subtotal,
    discount: discount,
    isPercentage: discountIsPercentage,
  );

  /// Line total after discount.
  Money get total => subtotal - appliedDiscount;

  /// Cost of goods for this line.
  Money get cost =>
      FinanceCalculator.lineSubtotal(unitPrice: unitCost, quantity: quantity);

  /// Profit for this line.
  Money get profit => total - cost;

  /// Returns a copy with the given fields replaced.
  CartLine copyWith({
    int? quantity,
    Money? unitPrice,
    Money? discount,
    bool? discountIsPercentage,
  }) {
    return CartLine(
      productId: productId,
      productName: productName,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      unitCost: unitCost,
      discount: discount ?? this.discount,
      discountIsPercentage: discountIsPercentage ?? this.discountIsPercentage,
    );
  }

  /// Converts to a persisted invoice line.
  SaleItem toSaleItem() => SaleItem(
    productId: productId,
    productName: productName,
    quantity: quantity,
    unitPrice: unitPrice,
    unitCost: unitCost,
    discount: discount,
    discountIsPercentage: discountIsPercentage,
  );
}

/// The in-progress POS basket.
@immutable
class CartState {
  const CartState({
    this.lines = const <CartLine>[],
    this.invoiceDiscount = Money.zero,
    this.invoiceDiscountIsPercentage = false,
    this.customerId,
    this.customerName,
    this.paid = Money.zero,
    this.notes,
  });

  /// Lines currently in the basket.
  final List<CartLine> lines;

  /// Discount applied to the whole invoice.
  final Money invoiceDiscount;

  /// Whether [invoiceDiscount] is a percentage.
  final bool invoiceDiscountIsPercentage;

  /// Customer the sale is attributed to, or `null` for a walk-in.
  final String? customerId;

  /// Customer name at the time of sale.
  final String? customerName;

  /// Amount tendered so far.
  final Money paid;

  /// Optional note saved with the invoice.
  final String? notes;

  /// Whether the basket holds no lines.
  bool get isEmpty => lines.isEmpty;

  /// Whether there is anything to sell.
  bool get isNotEmpty => lines.isNotEmpty;

  /// Total before any discount.
  Money get subtotal =>
      lines.fold(Money.zero, (Money sum, CartLine l) => sum + l.subtotal);

  /// Invoice discount actually applied, clamped to the subtotal.
  Money get appliedDiscount => FinanceCalculator.discountAmount(
    subtotal: subtotal,
    discount: invoiceDiscount,
    isPercentage: invoiceDiscountIsPercentage,
  );

  /// Invoice total after line and invoice discounts.
  Money get total {
    final afterLineDiscounts = lines.fold(
      Money.zero,
      (Money sum, CartLine l) => sum + l.total,
    );
    return FinanceCalculator.total(
      subtotal: afterLineDiscounts,
      discount: invoiceDiscount,
      isPercentage: invoiceDiscountIsPercentage,
    );
  }

  /// Amount still owed.
  Money get remaining => FinanceCalculator.remaining(total: total, paid: paid);

  /// Whether the sale is fully paid.
  bool get isSettled => remaining.isZero;

  /// Whether any part of the sale is unpaid.
  bool get isCredit => remaining.isPositive;

  /// Cost of goods across all lines.
  Money get costOfGoods =>
      lines.fold(Money.zero, (Money sum, CartLine l) => sum + l.cost);

  /// Gross profit for the cart.
  Money get profit => total - costOfGoods;

  /// Total units across all lines.
  int get totalQuantity =>
      lines.fold(0, (int sum, CartLine l) => sum + l.quantity);

  /// The line for [productId], or `null`.
  CartLine? lineFor(String productId) {
    for (final line in lines) {
      if (line.productId == productId) return line;
    }
    return null;
  }

  /// Returns a copy with the given fields replaced.
  CartState copyWith({
    List<CartLine>? lines,
    Money? invoiceDiscount,
    bool? invoiceDiscountIsPercentage,
    String? customerId,
    String? customerName,
    Money? paid,
    String? notes,
    bool clearCustomer = false,
  }) {
    return CartState(
      lines: lines ?? this.lines,
      invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount,
      invoiceDiscountIsPercentage:
          invoiceDiscountIsPercentage ?? this.invoiceDiscountIsPercentage,
      customerId: clearCustomer ? null : (customerId ?? this.customerId),
      customerName: clearCustomer ? null : (customerName ?? this.customerName),
      paid: paid ?? this.paid,
      notes: notes ?? this.notes,
    );
  }

  /// Builds the persisted invoice for this cart.
  ///
  /// Throws [CalculationException] if the basket is empty, so an empty sale can
  /// never be recorded.
  Sale toSale({required String id, required String invoiceNumber}) {
    if (lines.isEmpty) {
      throw const CalculationException('السلة فارغة');
    }
    return Sale(
      id: id,
      invoiceNumber: invoiceNumber,
      customerId: customerId,
      customerName: customerName,
      items: lines.map((CartLine l) => l.toSaleItem()).toList(),
      discount: invoiceDiscount,
      discountIsPercentage: invoiceDiscountIsPercentage,
      paid: paid,
      createdAt: DateTime.now(),
      notes: notes,
    );
  }
}
