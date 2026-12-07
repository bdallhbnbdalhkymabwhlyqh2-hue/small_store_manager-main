import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/inventory_calculator.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/utils/local_id.dart';
import '../domain/product.dart';

/// Filter applied to a product query.
enum ProductFilter {
  /// Every product, active or archived.
  all,

  /// Only active products.
  active,

  /// Only archived products.
  archived,

  /// Only products at or below their reorder level.
  lowStock,

  /// Only products with no stock left.
  outOfStock,
}

/// Ordering applied to a product query.
enum ProductSort {
  /// Alphabetical by name.
  name,

  /// Highest stock first.
  stockDescending,

  /// Lowest stock first — the order a restock list needs.
  stockAscending,

  /// Highest selling price first.
  priceDescending,

  /// Lowest selling price first.
  priceAscending,

  /// Most recently updated first.
  newest,
}

/// Read and write access to the product catalogue.
///
/// Backed by Hive so the catalogue stays available offline; every mutation is
/// also queued for later server synchronisation.
class ProductRepository {
  ProductRepository()
    : _source = HiveDataSource<Product>(
        boxName: 'products',
        collection: 'products',
        decode: _decode,
      );

  final HiveDataSource<Product> _source;

  static Product? _decode(Object? raw) => raw is Product ? raw : null;

  /// All products currently cached.
  Future<List<Product>> getAll() => _source.getAll();

  /// The product with [id], or `null`.
  Future<Product?> getById(String id, {TenantBinding? scope}) =>
      _source.getById(id, scope: scope);

  /// Creates or updates [product] and queues the write for sync.
  Future<Product> save(Product product, {TenantBinding? scope}) async {
    final binding = scope ?? HiveDataSource.requireActiveTenant();
    final existing = await _source.getById(product.id, scope: binding);
    final stamped = product.copyWith(updatedAt: DateTime.now());

    // Stock is initialized or changed through an idempotent delta operation.
    // The product upsert itself never overwrites stock on an existing row.
    final stockChange = existing == null
        ? stamped.stockQuantity
        : stamped.stockQuantity - existing.stockQuantity;
    final operations = <PendingWrite>[
      PendingWrite(
        entity: 'products',
        entityId: stamped.id,
        type: PendingOperationType.update,
        payload: stamped.toJson(),
      ),
    ];
    if (stockChange != 0) {
      final operationId = newLocalId('stock');
      operations.add(
        PendingWrite(
          entity: 'stock_adjustments',
          entityId: operationId,
          type: PendingOperationType.create,
          payload: <String, dynamic>{
            'operationId': operationId,
            'productId': stamped.id,
            'quantityChange': stockChange,
          },
        ),
      );
    }
    await _source.putAndEnqueue(
      id: stamped.id,
      value: stamped,
      scope: binding,
      operations: operations,
    );
    return stamped;
  }

  /// Archives [id] by clearing its active flag, preserving history.
  Future<bool> archive(String id) async {
    final scope = HiveDataSource.requireActiveTenant();
    final existing = await _source.getById(id, scope: scope);
    if (existing == null) return false;
    await save(existing.copyWith(isActive: false), scope: scope);
    return true;
  }

  /// Permanently removes [id] from the local catalogue.
  Future<void> delete(String id) async {
    await _source.deleteAndEnqueue(
      id: id,
      operation: PendingWrite(
        entity: 'products',
        entityId: id,
        type: PendingOperationType.delete,
        payload: <String, dynamic>{'id': id},
      ),
    );
  }

  /// Finds a product by exact barcode or SKU, used by the scanner.
  Future<Product?> findByBarcodeOrSku(String code) async {
    final normalised = code.trim();
    if (normalised.isEmpty) return null;
    for (final product in await getAll()) {
      if (product.barcode == normalised || product.sku == normalised) {
        return product;
      }
    }
    return null;
  }

  /// Applies a text query, [filter] and [sort] to the catalogue.
  ///
  /// Kept in the repository so every screen searches identically rather than
  /// each re-implementing its own matching rules.
  Future<List<Product>> query({
    String search = '',
    ProductFilter filter = ProductFilter.active,
    ProductSort sort = ProductSort.name,
    String? categoryId,
  }) async {
    return applyQuery(
      await getAll(),
      search: search,
      filter: filter,
      sort: sort,
      categoryId: categoryId,
    );
  }

  /// Pure filtering and sorting, exposed for unit testing without Hive.
  static List<Product> applyQuery(
    List<Product> products, {
    String search = '',
    ProductFilter filter = ProductFilter.active,
    ProductSort sort = ProductSort.name,
    String? categoryId,
  }) {
    final term = search.trim().toLowerCase();

    final filtered = products.where((Product product) {
      switch (filter) {
        case ProductFilter.all:
          break;
        case ProductFilter.active:
          if (!product.isActive) return false;
        case ProductFilter.archived:
          if (product.isActive) return false;
        case ProductFilter.lowStock:
          if (!product.isActive || !product.isLowStock) return false;
        case ProductFilter.outOfStock:
          if (!product.isActive || product.stockQuantity != 0) return false;
      }
      if (categoryId != null && product.categoryId != categoryId) return false;
      if (term.isEmpty) return true;
      return product.name.toLowerCase().contains(term) ||
          (product.barcode?.toLowerCase().contains(term) ?? false) ||
          (product.sku?.toLowerCase().contains(term) ?? false);
    }).toList();

    filtered.sort((Product a, Product b) {
      switch (sort) {
        case ProductSort.name:
          return a.name.compareTo(b.name);
        case ProductSort.stockDescending:
          return b.stockQuantity.compareTo(a.stockQuantity);
        case ProductSort.stockAscending:
          return a.stockQuantity.compareTo(b.stockQuantity);
        case ProductSort.priceDescending:
          return b.salePrice.compareTo(a.salePrice);
        case ProductSort.priceAscending:
          return a.salePrice.compareTo(b.salePrice);
        case ProductSort.newest:
          return b.updatedAt.compareTo(a.updatedAt);
      }
    });
    return filtered;
  }

  /// Adjusts stock by a signed [change], rejecting an invalid result.
  ///
  /// All inventory movement funnels through here so stock can never silently
  /// drift or go negative.
  Future<Product?> adjustStock(
    String id,
    int change, {
    bool enqueueForSync = true,
    TenantBinding? scope,
    bool allowInactiveScope = false,
  }) async {
    final binding = scope ?? HiveDataSource.requireActiveTenant();
    final existing = await _source.getById(
      id,
      scope: binding,
      allowInactiveScope: allowInactiveScope,
    );
    if (existing == null) return null;
    final updated = existing.copyWith(
      stockQuantity: InventoryCalculator.resultingStock(
        currentStock: existing.stockQuantity,
        quantityChange: change,
      ),
      updatedAt: DateTime.now(),
    );
    if (enqueueForSync && change != 0) {
      final operationId = newLocalId('stock');
      await _source.putAndEnqueue(
        id: id,
        value: updated,
        scope: binding,
        operations: <PendingWrite>[
          PendingWrite(
            entity: 'stock_adjustments',
            entityId: operationId,
            type: PendingOperationType.create,
            payload: <String, dynamic>{
              'operationId': operationId,
              'productId': id,
              'quantityChange': change,
            },
          ),
        ],
      );
    } else {
      await _source.put(
        id,
        updated,
        scope: binding,
        allowInactiveScope: allowInactiveScope,
      );
    }
    return updated;
  }
}
