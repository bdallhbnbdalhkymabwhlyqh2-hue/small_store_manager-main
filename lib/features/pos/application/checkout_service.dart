import '../../../core/finance/inventory_calculator.dart';
import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/money.dart';
import '../../../core/utils/local_id.dart';
import '../../inventory/data/product_repository.dart';
import '../../sales/data/sale_repository.dart';
import '../../sales/domain/sale.dart';
import '../domain/cart.dart';

/// Raised when a sale cannot be completed.
///
/// [message] is already written for direct display.
class CheckoutException implements Exception {
  const CheckoutException(this.message);

  /// Reason the sale was refused.
  final String message;

  @override
  String toString() => 'CheckoutException: $message';
}

/// Completes a POS sale: records the invoice and reduces stock.
///
/// Stock is decremented **before** the invoice is written, so a failure part
/// way through can never record a sale whose stock was not deducted. Any
/// failure restores the stock it had already taken.
class CheckoutService {
  CheckoutService({
    required SaleRepository saleRepository,
    required ProductRepository productRepository,
  }) : _sales = saleRepository,
       _products = productRepository;

  final SaleRepository _sales;
  final ProductRepository _products;

  /// Completes the sale described by [cart].
  ///
  /// Throws [CheckoutException] for an empty basket or insufficient stock, and
  /// [CalculationException] for an invalid payment amount.
  Future<Sale> complete(CartState cart) async {
    final scope = HiveDataSource.requireActiveTenant();
    if (cart.isEmpty) {
      throw const CheckoutException('السلة فارغة');
    }

    // A negative or non-numeric payment can never be accepted.
    if (cart.paid.isNegative) {
      throw const CalculationException('المبلغ المدفوع غير صحيح');
    }

    // Validate every line's stock up front, before mutating anything.
    for (final line in cart.lines) {
      final product = await _products.getById(line.productId, scope: scope);
      if (product == null) {
        throw CheckoutException('المنتج غير موجود: ${line.productName}');
      }
      if (line.quantity > product.stockQuantity) {
        throw CheckoutException(
          'الكمية المطلوبة من ${product.name} أكبر من المخزون',
        );
      }
    }

    final alreadyTaken = <String, int>{};
    try {
      for (final line in cart.lines) {
        await _products.adjustStock(
          line.productId,
          -line.quantity,
          enqueueForSync: false,
          scope: scope,
        );
        alreadyTaken[line.productId] = line.quantity;
      }

      final sale = cart.toSale(
        id: newLocalId('sale'),
        invoiceNumber: await _sales.nextInvoiceNumber(),
      );
      await _sales.save(sale, scope: scope);
      return sale;
    } on Object {
      // Roll back any stock already deducted so the basket stays consistent.
      for (final entry in alreadyTaken.entries) {
        await _products.adjustStock(
          entry.key,
          entry.value,
          enqueueForSync: false,
          scope: scope,
          allowInactiveScope: true,
        );
      }
      rethrow;
    }
  }

  /// Total value of [cart] at the current prices, used by the receipt preview.
  Money cartTotal(CartState cart) => cart.total;
}
