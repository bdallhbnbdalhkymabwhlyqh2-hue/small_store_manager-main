import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/money.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/utils/local_id.dart';
import '../../inventory/application/product_providers.dart';
import '../../inventory/data/product_repository.dart';
import '../data/purchase_repository.dart';
import '../domain/purchase.dart';
import '../domain/purchase_item.dart';

/// Raised when a purchase cannot be recorded.
class PurchaseException implements Exception {
  const PurchaseException(this.message);

  /// Reason the purchase was refused, ready to display.
  final String message;

  @override
  String toString() => 'PurchaseException: $message';
}

/// One line of a purchase being recorded.
class PurchaseLineInput {
  const PurchaseLineInput({
    required this.productId,
    required this.quantity,
    required this.unitCost,
  });

  /// Product being purchased.
  final String productId;

  /// Units received.
  final int quantity;

  /// Cost per unit.
  final int unitCost;
}

/// Records purchases and increases stock.
///
/// Stock is raised **before** the invoice is written and rolled back if
/// anything fails, so inventory can never disagree with recorded purchases.
class PurchaseService {
  PurchaseService({
    required PurchaseRepository purchaseRepository,
    required ProductRepository productRepository,
  }) : _purchases = purchaseRepository,
       _products = productRepository;

  final PurchaseRepository _purchases;
  final ProductRepository _products;

  /// Records a purchase for [supplierId] and increases stock accordingly.
  ///
  /// Throws [PurchaseException] if the purchase has no lines or references a
  /// product that no longer exists.
  Future<Purchase> receive({
    String? supplierId,
    String? supplierName,
    required List<PurchaseLineInput> lines,
    int paidUnits = 0,
    Money discount = Money.zero,
    bool discountIsPercentage = false,
    Money paid = Money.zero,
    String? notes,
  }) async {
    final scope = HiveDataSource.requireActiveTenant();
    if (lines.isEmpty) {
      throw const PurchaseException('لا توجد أصناف في الفاتورة');
    }

    // Validate every product before mutating any stock.
    final names = <String, String>{};
    for (final line in lines) {
      final product = await _products.getById(line.productId, scope: scope);
      if (product == null) {
        throw const PurchaseException('أحد المنتجات غير موجود');
      }
      names[line.productId] = product.name;
    }

    final purchase = Purchase(
      id: newLocalId('purchase'),
      invoiceNumber: await _purchases.nextPurchaseNumber(),
      supplierId: supplierId,
      supplierName: supplierName,
      items: [
        for (final line in lines)
          PurchaseItem(
            productId: line.productId,
            productName: names[line.productId] ?? '',
            quantity: line.quantity,
            unitCost: Money(line.unitCost),
          ),
      ],
      discount: discount,
      discountIsPercentage: discountIsPercentage,
      paid: paid,
      createdAt: DateTime.now(),
      notes: notes,
    );

    final increased = <String, int>{};
    try {
      for (final line in lines) {
        await _products.adjustStock(
          line.productId,
          line.quantity,
          enqueueForSync: false,
          scope: scope,
        );
        increased[line.productId] = line.quantity;
      }
      await _purchases.save(purchase, scope: scope);
      return purchase;
    } on Object {
      // Restore any stock already added so stock stays consistent.
      for (final entry in increased.entries) {
        await _products.adjustStock(
          entry.key,
          -entry.value,
          enqueueForSync: false,
          scope: scope,
          allowInactiveScope: true,
        );
      }
      rethrow;
    }
  }
}

/// Purchase repository provider.
final purchaseRepositoryProvider = Provider<PurchaseRepository>((ref) {
  ref.watch(syncDataRevisionProvider);
  return PurchaseRepository();
});

/// Service that records a purchase and moves stock together.
final purchaseServiceProvider = Provider<PurchaseService>((ref) {
  return PurchaseService(
    purchaseRepository: ref.watch(purchaseRepositoryProvider),
    productRepository: ref.watch(productRepositoryProvider),
  );
});
