import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/finance/inventory_calculator.dart';
import '../../../core/finance/money.dart';
import '../../inventory/domain/product.dart';
import '../domain/cart.dart';

/// The POS basket.
///
/// State lives entirely in Riverpod, so the cart survives rebuilds and can be
/// inspected or driven from a test without a widget tree.
class CartNotifier extends Notifier<CartState> {
  @override
  CartState build() => const CartState();

  /// Adds [product], merging into an existing line for the same product.
  ///
  /// Throws [CalculationException] if the resulting quantity would exceed the
  /// stock on hand, so an oversell cannot reach the cart.
  void addProduct(Product product, {int quantity = 1}) {
    QuantityGuard.requireQuantity(quantity);

    final lines = List<CartLine>.from(state.lines);
    final index = lines.indexWhere((CartLine l) => l.productId == product.id);

    if (index == -1) {
      InventoryCalculator.stockAfterSale(
        currentStock: product.stockQuantity,
        quantity: quantity,
      );
      lines.add(CartLine.fromProduct(product, quantity: quantity));
    } else {
      final existing = lines[index];
      final newQuantity = existing.quantity + quantity;
      InventoryCalculator.stockAfterSale(
        currentStock: product.stockQuantity,
        quantity: newQuantity,
      );
      lines[index] = existing.copyWith(quantity: newQuantity);
    }
    state = state.copyWith(lines: lines);
  }

  /// Sets an absolute quantity for a line; zero removes it.
  void setQuantity(String productId, int quantity) {
    QuantityGuard.requireQuantity(quantity);
    final lines = List<CartLine>.from(state.lines);
    final index = lines.indexWhere((CartLine l) => l.productId == productId);
    if (index == -1) return;

    if (quantity == 0) {
      lines.removeAt(index);
    } else {
      lines[index] = lines[index].copyWith(quantity: quantity);
    }
    state = state.copyWith(lines: lines);
  }

  /// Increases a line's quantity by one.
  void increment(String productId) {
    final line = state.lineFor(productId);
    if (line == null) return;
    setQuantity(productId, line.quantity + 1);
  }

  /// Decreases a line's quantity by one, removing it at zero.
  void decrement(String productId) {
    final line = state.lineFor(productId);
    if (line == null) return;
    setQuantity(productId, line.quantity - 1);
  }

  /// Removes a line entirely.
  void removeLine(String productId) {
    state = state.copyWith(
      lines: state.lines
          .where((CartLine l) => l.productId != productId)
          .toList(),
    );
  }

  /// Empties the basket and resets its money fields.
  void clear() => state = const CartState();

  /// Applies an invoice-level discount.
  void setInvoiceDiscount(Money discount, {bool isPercentage = false}) {
    state = state.copyWith(
      invoiceDiscount: discount.isNegative ? Money.zero : discount,
      invoiceDiscountIsPercentage: isPercentage,
    );
  }

  /// Records how much has been tendered.
  void setPaid(Money amount) {
    state = state.copyWith(paid: amount.isNegative ? Money.zero : amount);
  }

  /// Pays the whole total in one step.
  void payInFull() => setPaid(state.total);

  /// Attributes the sale to a customer.
  void setCustomer({String? id, String? name}) => state = id == null
      ? state.copyWith(clearCustomer: true)
      : state.copyWith(customerId: id, customerName: name);

  /// Attaches a note to the invoice.
  void setNotes(String? notes) => state = state.copyWith(notes: notes);
}

/// The POS basket provider.
final cartProvider = NotifierProvider<CartNotifier, CartState>(
  CartNotifier.new,
);
