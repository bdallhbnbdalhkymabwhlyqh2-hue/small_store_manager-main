import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/offline/sync_providers.dart';
import '../data/product_repository.dart';
import '../domain/product.dart';

/// Product repository.
///
/// A single instance is shared for the app lifetime, so all screens observe the
/// same Hive-backed catalogue.
final productRepositoryProvider = Provider<ProductRepository>((ref) {
  ref.watch(syncDataRevisionProvider);
  return ProductRepository();
});

/// Search, filter and sort criteria for the product list.
@immutable
class ProductQuery {
  const ProductQuery({
    this.search = '',
    this.filter = ProductFilter.active,
    this.sort = ProductSort.name,
    this.categoryId,
  });

  /// Free-text term matched against name, barcode and SKU.
  final String search;

  /// Which products to include.
  final ProductFilter filter;

  /// Ordering to apply.
  final ProductSort sort;

  /// Restrict to one category, or `null` for all.
  final String? categoryId;

  /// Returns a copy with the given fields replaced.
  ProductQuery copyWith({
    String? search,
    ProductFilter? filter,
    ProductSort? sort,
    String? categoryId,
    bool clearCategory = false,
  }) {
    return ProductQuery(
      search: search ?? this.search,
      filter: filter ?? this.filter,
      sort: sort ?? this.sort,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
    );
  }
}

/// The current product list criteria.
///
/// Uses [NotifierProvider] rather than the removed `StateProvider`.
final productQueryProvider =
    NotifierProvider<ProductQueryNotifier, ProductQuery>(
      ProductQueryNotifier.new,
    );

/// Holds the active [ProductQuery].
class ProductQueryNotifier extends Notifier<ProductQuery> {
  @override
  ProductQuery build() => const ProductQuery();

  /// Replaces the whole query.
  void set(ProductQuery query) => state = query;
}

/// Bumped after any catalogue mutation so dependents re-read from Hive.
final productRevisionProvider = NotifierProvider<ProductRevisionNotifier, int>(
  ProductRevisionNotifier.new,
);

/// A counter incremented to signal that cached data has changed.
class ProductRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  /// Signals that products were written.
  void bump() => state++;
}

/// The product list matching [productQueryProvider], sorted and filtered.
///
/// Async because the source of truth is Hive, so the list is available
/// offline and stays correct after every write.
final productsProvider = FutureProvider<List<Product>>((ref) async {
  // Re-run whenever a write bumps the revision.
  ref.watch(productRevisionProvider);
  final query = ref.watch(productQueryProvider);
  return ref
      .watch(productRepositoryProvider)
      .query(
        search: query.search,
        filter: query.filter,
        sort: query.sort,
        categoryId: query.categoryId,
      );
});

/// A single product by id, or `null`.
final productByIdProvider = FutureProvider.family<Product?, String>((ref, id) {
  ref.watch(productRevisionProvider);
  return ref.watch(productRepositoryProvider).getById(id);
});

/// Every product cached locally, unsorted — used by the POS lookup.
final allProductsProvider = FutureProvider<List<Product>>((ref) async {
  ref.watch(productRevisionProvider);
  return ref.watch(productRepositoryProvider).getAll();
});

/// Products at or below their reorder level.
final lowStockProductsProvider = FutureProvider<List<Product>>((ref) async {
  ref.watch(productRevisionProvider);
  final products = await ref.watch(productRepositoryProvider).getAll();
  return products.where((Product p) => p.isActive && p.isLowStock).toList()
    ..sort(
      (Product a, Product b) => a.stockQuantity.compareTo(b.stockQuantity),
    );
});
