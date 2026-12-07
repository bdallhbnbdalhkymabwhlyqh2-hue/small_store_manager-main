import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/customers/domain/customer.dart';
import '../../features/expenses/domain/expense.dart';
import '../../features/inventory/domain/product.dart';
import '../../features/payments/domain/payment.dart';
import '../../features/purchases/domain/purchase.dart';
import '../../features/sales/domain/sale.dart';
import '../../features/suppliers/domain/supplier.dart';
import '../data/hive_data_source.dart';
import 'pending_operation.dart';

abstract interface class SyncAdapter {
  Future<void> push(PendingOperation operation);

  Future<void> pull(List<PendingOperation> pending);
}

/// The remote side of offline synchronization.
///
/// The adapter maps model JSON explicitly to the database's snake_case
/// columns. Financial operations go through idempotent RPCs; stock changes
/// have their own receipt ID; mutable master records use upserts. Master-data
/// conflicts use last server write wins: pending local writes are protected
/// from pull, and later accepted writes replace earlier synchronized values.
class SupabaseSyncAdapter implements SyncAdapter {
  SupabaseSyncAdapter({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  @override
  Future<void> push(PendingOperation operation) async {
    _requireSession();
    _requireOperationScope(operation);
    final storeId = operation.storeId!;
    final branchId = operation.branchId!;

    if (operation.type == PendingOperationType.delete) {
      await _client.rpc<bool>(
        'tenant_soft_delete_record',
        params: <String, dynamic>{
          'p_store_id': storeId,
          'p_branch_id': branchId,
          'p_entity': operation.entity,
          'p_record_id': operation.entityId,
        },
      );
      return;
    }

    switch (operation.entity) {
      case 'products':
        await _client.rpc<String>(
          'tenant_sync_product',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_product': _productMetadata(operation.payload, storeId),
          },
        );
      case 'stock_adjustments':
        await _client.rpc<bool>(
          'tenant_stock_adjustment',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_branch_id': branchId,
            'p_operation_id': operation.payload['operationId'],
            'p_product_id': operation.payload['productId'],
            'p_quantity_change': operation.payload['quantityChange'],
          },
        );
      case 'sales':
        await _client.rpc<String>(
          'tenant_sync_sale',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_branch_id': branchId,
            'p_sale': operation.payload,
          },
        );
      case 'sale_returns':
        await _client.rpc<String>(
          'tenant_sync_sale_return',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_branch_id': branchId,
            'p_sale_return': operation.payload,
          },
        );
      case 'purchase_returns':
        await _client.rpc<String>(
          'tenant_sync_purchase_return',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_branch_id': branchId,
            'p_purchase_return': operation.payload,
          },
        );
      case 'purchases':
        await _client.rpc<String>(
          'tenant_sync_purchase',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_branch_id': branchId,
            'p_purchase': operation.payload,
          },
        );
      case 'payments':
        await _client.rpc<String>(
          'tenant_sync_payment',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_branch_id': branchId,
            'p_payment': _paymentToRpc(operation.payload),
          },
        );
      case 'expenses':
        await _client.rpc<String>(
          'tenant_sync_expense',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_branch_id': branchId,
            'p_expense': operation.payload,
          },
        );
      case 'cash_adjustments':
        await _client.rpc<bool>(
          'tenant_cash_adjustment',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_branch_id': branchId,
            'p_operation_id': operation.id,
            'p_amount_change': operation.payload['amountChange'],
            'p_notes': operation.payload['notes'],
          },
        );
      case 'customers':
        await _client
            .from('customers')
            .upsert(
              _customerToRow(operation.payload, storeId),
              onConflict: 'id',
            );
      case 'suppliers':
        await _client
            .from('suppliers')
            .upsert(
              _supplierToRow(operation.payload, storeId),
              onConflict: 'id',
            );
      case 'categories':
        await _client
            .from('categories')
            .upsert(
              _categoryToRow(operation.payload, storeId),
              onConflict: 'id',
            );
      default:
        throw StateError('Unsupported sync entity: ${operation.entity}');
    }
  }

  /// Pulls a complete small-store snapshot, preserving every locally queued
  /// record and every product touched by a pending financial/stock operation.
  /// Pagination avoids PostgREST's response row limit.
  @override
  Future<void> pull(List<PendingOperation> pending) async {
    _requireSession();
    final scope = HiveDataSource.requireActiveTenant();
    final storeId = scope.storeId;
    final branchId = scope.branchId;

    final protectedRecords = <String>{
      for (final operation in pending)
        '${operation.entity}/${operation.entityId}',
    };
    final protectedProducts = <String>{};
    for (final operation in pending) {
      if (operation.entity == 'stock_adjustments') {
        final productId = operation.payload['productId']?.toString();
        if (productId != null && productId.isNotEmpty) {
          protectedProducts.add(productId);
        }
      }
      if (operation.entity == 'sales' || operation.entity == 'purchases') {
        final items = operation.payload['items'];
        if (items is List) {
          for (final item in items.whereType<Map>()) {
            final productId = item['productId']?.toString();
            if (productId != null && productId.isNotEmpty) {
              protectedProducts.add(productId);
            }
          }
        }
      }
    }

    await _pullCategories(protectedRecords, storeId, scope);
    final stockRows = await _readAll(
      'branch_inventory',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    );
    final stockByProduct = <String, int>{
      for (final row in stockRows)
        row['product_id'].toString(): (row['quantity'] as num?)?.toInt() ?? 0,
    };
    await _pullProducts(
      protectedRecords,
      protectedProducts,
      storeId,
      stockByProduct,
      scope,
    );
    await _pullCustomers(protectedRecords, storeId, scope);
    await _pullSuppliers(protectedRecords, storeId, scope);
    await _pullSales(protectedRecords, storeId, branchId, scope);
    await _pullSaleReturns(storeId, branchId, scope);
    final returnedPurchases = await _pullPurchaseReturns(
      storeId,
      branchId,
      scope,
    );
    await _pullPurchases(
      protectedRecords,
      pending,
      storeId,
      branchId,
      returnedPurchases,
      scope,
    );
    await _pullPayments(protectedRecords, storeId, branchId, scope);
    await _pullExpenses(protectedRecords, storeId, branchId, scope);
  }

  Future<List<Map<String, dynamic>>> _readAll(
    String table, {
    required String storeId,
    required TenantBinding scope,
    String? branchId,
  }) async {
    const pageSize = 500;
    Object? lastId;
    final result = <Map<String, dynamic>>[];
    while (true) {
      _requireSession();
      _requireCurrentPullScope(scope);
      var query = _client.from(table).select().eq('store_id', storeId);
      if (branchId != null) query = query.eq('branch_id', branchId);
      if (lastId != null) query = query.gt('id', lastId);
      final response = await query.order('id').limit(pageSize);
      _requireCurrentPullScope(scope);
      final page = (response as List)
          .map((Object? row) => Map<String, dynamic>.from(row! as Map))
          .toList();
      if (page.isEmpty) return result;
      result.addAll(page);
      if (page.length < pageSize) return result;

      // Keyset pagination keeps a stable cursor even if rows are inserted
      // while later pages are fetched. Every table has an immutable primary
      // key named `id` (text for entities, bigint for invoice items).
      final nextId = page.last['id'];
      if (nextId == null || nextId == lastId) {
        throw StateError('Invalid pagination cursor for $table');
      }
      lastId = nextId;
    }
  }

  void _requireSession() {
    if (_client.auth.currentSession == null) {
      throw StateError(
        'A Supabase auth session is required for synchronization.',
      );
    }
  }

  void _requireCurrentPullScope(TenantBinding scope) {
    if (!HiveDataSource.isCurrentTenant(scope) ||
        _client.auth.currentUser?.id != scope.userId) {
      throw StateError('The active user or workspace changed during sync.');
    }
  }

  void _requireOperationScope(PendingOperation operation) {
    final userId = _client.auth.currentUser?.id;
    if (userId == null ||
        operation.userId != userId ||
        operation.storeId == null ||
        operation.branchId == null ||
        !HiveDataSource.isOperationForActiveTenant(operation)) {
      throw StateError(
        'Queued operation has no valid user, store, and branch binding; it was retained for review.',
      );
    }
  }

  Future<void> _pullCategories(
    Set<String> pending,
    String storeId,
    TenantBinding scope,
  ) async {
    final source = HiveDataSource<Category>(
      boxName: 'categories',
      collection: 'categories',
      decode: (Object? raw) => raw is Category ? raw : null,
    );
    for (final row in await _readAll(
      'categories',
      storeId: storeId,
      scope: scope,
    )) {
      final id = row['id'].toString();
      if (pending.contains('categories/$id')) continue;
      if (row['deleted_at'] != null) {
        await source.delete(id, scope: scope);
        continue;
      }
      final category = Category.fromJson(<String, dynamic>{
        'id': id,
        'name': row['name'],
        'isActive': row['is_active'],
      });
      if (category != null) await source.put(id, category, scope: scope);
    }
  }

  Future<void> _pullProducts(
    Set<String> pending,
    Set<String> protectedProducts,
    String storeId,
    Map<String, int> stockByProduct,
    TenantBinding scope,
  ) async {
    final source = HiveDataSource<Product>(
      boxName: 'products',
      collection: 'products',
      decode: (Object? raw) => raw is Product ? raw : null,
    );
    for (final row in await _readAll(
      'products',
      storeId: storeId,
      scope: scope,
    )) {
      final id = row['id'].toString();
      if (pending.contains('products/$id') || protectedProducts.contains(id)) {
        continue;
      }
      if (row['deleted_at'] != null) {
        await source.delete(id, scope: scope);
        continue;
      }
      final product = Product.fromJson(<String, dynamic>{
        'id': id,
        'name': row['name'],
        'barcode': row['barcode'],
        'sku': row['sku'],
        'unit': row['unit'],
        'categoryId': row['category_id'],
        'unitCost': row['unit_cost'],
        'salePrice': row['sale_price'],
        'stockQuantity': stockByProduct[id] ?? 0,
        'reorderLevel': row['reorder_level'],
        'isActive': row['is_active'],
        'createdAt': row['created_at'],
        'updatedAt': row['updated_at'],
      });
      if (product != null) await source.put(id, product, scope: scope);
    }
  }

  Future<void> _pullCustomers(
    Set<String> pending,
    String storeId,
    TenantBinding scope,
  ) async {
    final source = HiveDataSource<Customer>(
      boxName: 'customers',
      collection: 'customers',
      decode: (Object? raw) => raw is Customer ? raw : null,
    );
    for (final row in await _readAll(
      'customers',
      storeId: storeId,
      scope: scope,
    )) {
      final id = row['id'].toString();
      if (pending.contains('customers/$id')) continue;
      if (row['deleted_at'] != null) {
        await source.delete(id, scope: scope);
        continue;
      }
      final customer = Customer.fromJson(<String, dynamic>{
        'id': id,
        'name': row['name'],
        'phone': row['phone'],
        'address': row['address'],
        'notes': row['notes'],
        'isActive': row['is_active'],
        'createdAt': row['created_at'],
        'updatedAt': row['updated_at'],
      });
      if (customer != null) await source.put(id, customer, scope: scope);
    }
  }

  Future<void> _pullSuppliers(
    Set<String> pending,
    String storeId,
    TenantBinding scope,
  ) async {
    final source = HiveDataSource<Supplier>(
      boxName: 'suppliers',
      collection: 'suppliers',
      decode: (Object? raw) => raw is Supplier ? raw : null,
    );
    for (final row in await _readAll(
      'suppliers',
      storeId: storeId,
      scope: scope,
    )) {
      final id = row['id'].toString();
      if (pending.contains('suppliers/$id')) continue;
      if (row['deleted_at'] != null) {
        await source.delete(id, scope: scope);
        continue;
      }
      final supplier = Supplier.fromJson(<String, dynamic>{
        'id': id,
        'name': row['name'],
        'phone': row['phone'],
        'address': row['address'],
        'notes': row['notes'],
        'isActive': row['is_active'],
        'createdAt': row['created_at'],
        'updatedAt': row['updated_at'],
      });
      if (supplier != null) await source.put(id, supplier, scope: scope);
    }
  }

  Future<void> _pullSales(
    Set<String> pending,
    String storeId,
    String branchId,
    TenantBinding scope,
  ) async {
    final headers = await _readAll(
      'sales',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    );
    final itemRows = await _readAll(
      'sale_items',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    );
    final itemsBySale = <String, List<Map<String, dynamic>>>{};
    for (final row in itemRows) {
      itemsBySale.putIfAbsent(row['sale_id'].toString(), () => []).add(row);
    }
    final source = HiveDataSource<Sale>(
      boxName: 'sales',
      collection: 'sales',
      decode: (Object? raw) => raw is Sale ? raw : null,
    );
    for (final row in headers) {
      final id = row['id'].toString();
      if (pending.contains('sales/$id')) continue;
      final items = (itemsBySale[id] ?? <Map<String, dynamic>>[])
          .map(_saleItemFromRow)
          .toList();
      final sale = Sale.fromJson(<String, dynamic>{
        'id': id,
        'invoiceNumber': row['invoice_number'],
        'customerId': row['customer_id'],
        'customerName': row['customer_name'],
        'items': items,
        'discount': row['discount'],
        'discountIsPercentage': row['discount_is_percentage'],
        'paid': row['paid'],
        'status': row['status'],
        'createdAt': row['created_at'],
        'notes': row['notes'],
      });
      if (sale != null) await source.put(id, sale, scope: scope);
    }
  }

  Future<void> _pullSaleReturns(
    String storeId,
    String branchId,
    TenantBinding scope,
  ) async {
    final source = HiveDataSource<Map<String, dynamic>>(
      boxName: 'sale_return_items',
      collection: 'sale_return_items',
      decode: (Object? raw) =>
          raw is Map ? Map<String, dynamic>.from(raw) : null,
    );
    for (final row in await _readAll(
      'sale_return_items',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    )) {
      final id = row['id']?.toString();
      if (id != null) await source.put(id, row, scope: scope);
    }
  }

  Future<void> _pullPurchases(
    Set<String> pendingRecords,
    List<PendingOperation> pendingOperations,
    String storeId,
    String branchId,
    Map<String, int> returnedByPurchase,
    TenantBinding scope,
  ) async {
    final headers = await _readAll(
      'purchases',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    );
    final itemRows = await _readAll(
      'purchase_items',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    );
    for (final operation in pendingOperations) {
      if (operation.entity != 'purchase_returns') continue;
      final purchaseId = operation.payload['purchaseId']?.toString();
      final estimate = operation.payload['estimatedRefundAmount'];
      if (purchaseId == null || estimate is! num) continue;
      returnedByPurchase.update(
        purchaseId,
        (int value) => value + estimate.toInt(),
        ifAbsent: () => estimate.toInt(),
      );
    }
    final itemsByPurchase = <String, List<Map<String, dynamic>>>{};
    for (final row in itemRows) {
      itemsByPurchase
          .putIfAbsent(row['purchase_id'].toString(), () => [])
          .add(row);
    }
    final source = HiveDataSource<Purchase>(
      boxName: 'purchases',
      collection: 'purchases',
      decode: (Object? raw) => raw is Purchase ? raw : null,
    );
    for (final row in headers) {
      final id = row['id'].toString();
      if (pendingRecords.contains('purchases/$id')) continue;
      final items = (itemsByPurchase[id] ?? <Map<String, dynamic>>[])
          .map(_purchaseItemFromRow)
          .toList();
      final purchase = Purchase.fromJson(<String, dynamic>{
        'id': id,
        'invoiceNumber': row['invoice_number'],
        'supplierId': row['supplier_id'],
        'supplierName': row['supplier_name'],
        'items': items,
        'discount': row['discount'],
        'discountIsPercentage': row['discount_is_percentage'],
        'paid': row['paid'],
        'returnedAmount': returnedByPurchase[id] ?? 0,
        'status': row['status'],
        'createdAt': row['created_at'],
        'notes': row['notes'],
      });
      if (purchase != null) await source.put(id, purchase, scope: scope);
    }
  }

  Future<Map<String, int>> _pullPurchaseReturns(
    String storeId,
    String branchId,
    TenantBinding scope,
  ) async {
    final source = HiveDataSource<Map<String, dynamic>>(
      boxName: 'purchase_return_items',
      collection: 'purchase_return_items',
      decode: (Object? raw) =>
          raw is Map ? Map<String, dynamic>.from(raw) : null,
    );
    final returnedByPurchase = <String, int>{};
    for (final row in await _readAll(
      'purchase_return_items',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    )) {
      final id = row['id']?.toString();
      final purchaseId = row['purchase_id']?.toString();
      final refund = row['refund_amount'];
      if (id != null) await source.put(id, row, scope: scope);
      if (purchaseId == null || refund is! num) continue;
      returnedByPurchase.update(
        purchaseId,
        (int value) => value + refund.toInt(),
        ifAbsent: () => refund.toInt(),
      );
    }
    return returnedByPurchase;
  }

  Future<void> _pullPayments(
    Set<String> pending,
    String storeId,
    String branchId,
    TenantBinding scope,
  ) async {
    final source = HiveDataSource<Payment>(
      boxName: 'payments',
      collection: 'payments',
      decode: (Object? raw) => raw is Payment ? raw : null,
    );
    for (final row in await _readAll(
      'payments',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    )) {
      final id = row['id'].toString();
      if (pending.contains('payments/$id')) continue;
      if (row['deleted_at'] != null) {
        await source.delete(id, scope: scope);
        continue;
      }
      final isSupplier = row['party_type'] == 1;
      final payment = Payment.fromJson(<String, dynamic>{
        'id': id,
        'amount': row['amount'],
        'partyId': isSupplier ? row['supplier_id'] : row['customer_id'],
        'partyType': row['party_type'],
        'method': row['method'],
        'saleId': row['sale_id'],
        'purchaseId': row['purchase_id'],
        'notes': row['notes'],
        'createdAt': row['created_at'],
      });
      if (payment != null) await source.put(id, payment, scope: scope);
    }
  }

  Future<void> _pullExpenses(
    Set<String> pending,
    String storeId,
    String branchId,
    TenantBinding scope,
  ) async {
    final source = HiveDataSource<Expense>(
      boxName: 'expenses',
      collection: 'expenses',
      decode: (Object? raw) => raw is Expense ? raw : null,
    );
    for (final row in await _readAll(
      'expenses',
      storeId: storeId,
      branchId: branchId,
      scope: scope,
    )) {
      final id = row['id'].toString();
      if (pending.contains('expenses/$id')) continue;
      if (row['deleted_at'] != null) {
        await source.delete(id, scope: scope);
        continue;
      }
      final expense = Expense.fromJson(<String, dynamic>{
        'id': id,
        'amount': row['amount'],
        'category': row['category'],
        'description': row['description'],
        'supplierId': row['supplier_id'],
        'notes': row['notes'],
        'createdAt': row['created_at'],
      });
      if (expense != null) await source.put(id, expense, scope: scope);
    }
  }

  static Map<String, dynamic> _categoryToRow(
    Map<String, dynamic> payload,
    String storeId,
  ) => <String, dynamic>{
    'id': payload['id'],
    'store_id': storeId,
    'name': payload['name'],
    'is_active': payload['isActive'],
  };

  static Map<String, dynamic> _productMetadata(
    Map<String, dynamic> payload,
    String storeId,
  ) {
    final metadata = Map<String, dynamic>.of(payload)
      ..remove('storeId')
      ..remove('store_id')
      ..remove('stockQuantity')
      ..remove('stock_quantity')
      ..remove('updatedAt')
      ..remove('updated_at')
      ..['store_id'] = storeId;
    return metadata;
  }

  static Map<String, dynamic> _customerToRow(
    Map<String, dynamic> payload,
    String storeId,
  ) => <String, dynamic>{
    'id': payload['id'],
    'store_id': storeId,
    'name': payload['name'],
    'phone': payload['phone'],
    'address': payload['address'],
    'notes': payload['notes'],
    'is_active': payload['isActive'],
    'created_at': payload['createdAt'],
  };

  static Map<String, dynamic> _supplierToRow(
    Map<String, dynamic> payload,
    String storeId,
  ) => _customerToRow(payload, storeId);

  static Map<String, dynamic> _paymentToRpc(Map<String, dynamic> payload) =>
      <String, dynamic>{
        'id': payload['id'],
        'amount': payload['amount'],
        'partyId': payload['partyId'],
        'partyType': payload['partyType'],
        'method': payload['method'],
        'saleId': payload['saleId'],
        'purchaseId': payload['purchaseId'],
        'notes': payload['notes'],
        'createdAt': payload['createdAt'],
      };

  static Map<String, dynamic> _saleItemFromRow(Map<String, dynamic> row) =>
      <String, dynamic>{
        'serverItemId': row['id'],
        'productId': row['product_id'],
        'productName': row['product_name'],
        'quantity': row['quantity'],
        'unitPrice': row['unit_price'],
        'unitCost': row['unit_cost'],
        'discount': row['discount'],
        'discountIsPercentage': row['discount_is_percentage'],
      };

  static Map<String, dynamic> _purchaseItemFromRow(Map<String, dynamic> row) =>
      <String, dynamic>{
        'serverItemId': row['id'],
        'productId': row['product_id'],
        'productName': row['product_name'],
        'quantity': row['quantity'],
        'unitCost': row['unit_cost'],
        'discount': row['discount'],
        'discountIsPercentage': row['discount_is_percentage'],
      };
}
