import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/offline/sync_providers.dart';
import '../../inventory/application/product_providers.dart';
import '../../sales/data/sale_repository.dart';
import '../../pos/application/checkout_service.dart';

/// Sale repository provider.
final saleRepositoryProvider = Provider<SaleRepository>((ref) {
  ref.watch(syncDataRevisionProvider);
  return SaleRepository();
});

/// Service that records a sale and moves stock together.
final checkoutServiceProvider = Provider<CheckoutService>((ref) {
  return CheckoutService(
    saleRepository: ref.watch(saleRepositoryProvider),
    productRepository: ref.watch(productRepositoryProvider),
  );
});
