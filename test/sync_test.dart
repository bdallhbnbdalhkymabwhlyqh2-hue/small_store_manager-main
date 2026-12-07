import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/core/offline/network_monitor.dart';
import 'package:small_store_manager/core/offline/pending_operation.dart';
import 'package:small_store_manager/core/offline/sync_service.dart';
import 'package:small_store_manager/core/offline/supabase_sync_adapter.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/features/inventory/data/product_repository.dart';
import 'package:small_store_manager/features/inventory/domain/product.dart';

class _AlwaysOnline extends NetworkMonitor {
  @override
  Future<bool> isOnline() async => true;
}

class _RetryingFakeServer implements SyncAdapter {
  final Map<String, String> _financialPayloads = <String, String>{};
  final Map<String, String> _stockPayloads = <String, String>{};
  final Map<String, String> cashAdjustments = <String, String>{};
  final Map<String, int> productStock = <String, int>{'p1': 10};
  final Map<String, String> payments = <String, String>{};
  bool failAfterNextCommit = false;
  Product? productToPull;

  @override
  Future<void> push(PendingOperation operation) async {
    final key = '${operation.entity}/${operation.entityId}';
    final encoded = jsonEncode(operation.payload);
    switch (operation.entity) {
      case 'sales':
      case 'purchases':
      case 'payments':
        final existing = _financialPayloads[key];
        if (existing == null) {
          if (operation.entity == 'sales' || operation.entity == 'purchases') {
            final status = (operation.payload['status'] as num?)?.toInt() ?? 1;
            if (status == 1) {
              final multiplier = operation.entity == 'sales' ? -1 : 1;
              for (final item in operation.payload['items'] as List) {
                final itemMap = item as Map;
                final id = itemMap['productId'].toString();
                final quantity = (itemMap['quantity'] as num).toInt();
                final next = (productStock[id] ?? 0) + multiplier * quantity;
                if (next < 0 || next > 100000000) {
                  throw StateError('Invalid resulting stock');
                }
                productStock[id] = next;
              }
            }
          } else {
            payments[operation.entityId] = encoded;
          }
          _financialPayloads[key] = encoded;
        } else if (existing != encoded) {
          throw StateError('Financial ID reused with different data');
        }
      case 'cash_adjustments':
        final existing = cashAdjustments[operation.id];
        if (existing == null) {
          cashAdjustments[operation.id] = encoded;
        } else if (existing != encoded) {
          throw StateError('Cash operation ID reused with different data');
        }
      case 'stock_adjustments':
        final operationId =
            operation.payload['operationId']?.toString() ?? operation.entityId;
        final productId = operation.payload['productId']?.toString() ?? '';
        final change = (operation.payload['quantityChange'] as num?)?.toInt();
        final existing = _stockPayloads[operationId];
        if (existing == null) {
          if (productId.isEmpty || change == null || change == 0) {
            throw StateError('Invalid stock adjustment');
          }
          final next = (productStock[productId] ?? 0) + change;
          if (next < 0 || next > 100000000) {
            throw StateError('Invalid resulting stock');
          }
          productStock[productId] = next;
          _stockPayloads[operationId] = encoded;
        } else if (existing != encoded) {
          throw StateError('Stock operation ID reused with different data');
        }
      default:
        break;
    }

    if (failAfterNextCommit) {
      failAfterNextCommit = false;
      throw StateError('Simulated lost response after server commit');
    }
  }

  @override
  Future<void> pull(List<PendingOperation> pending) async {
    final product = productToPull;
    if (product == null ||
        pending.any(
          (PendingOperation op) =>
              op.entity == 'products' && op.entityId == product.id,
        )) {
      return;
    }
    final source = HiveDataSource<Product>(
      boxName: 'products',
      collection: 'products',
      decode: (Object? value) => value is Product ? value : null,
    );
    await source.put(product.id, product);
  }
}

class _BlockingAdapter implements SyncAdapter {
  final Completer<void> entered = Completer<void>();
  final Completer<void> release = Completer<void>();
  var pushes = 0;

  @override
  Future<void> push(PendingOperation operation) async {
    pushes++;
    if (!entered.isCompleted) entered.complete();
    await release.future;
  }

  @override
  Future<void> pull(List<PendingOperation> pending) async {}
}

Future<SyncSummary> _run(_RetryingFakeServer server) =>
    SyncService(adapter: server, monitor: _AlwaysOnline()).syncNow();

PendingOperation _op(
  String id,
  String entityId, {
  String entity = 'products',
  PendingOperationType type = PendingOperationType.update,
  Map<String, dynamic> payload = const <String, dynamic>{'n': 1},
  int minute = 0,
}) {
  return PendingOperation(
    id: id,
    entity: entity,
    entityId: entityId,
    type: type,
    payload: payload,
    createdAt: DateTime(2026, 1, 1, 10, minute),
  );
}

void main() {
  group('event queue order', () {
    test('keeps a single operation untouched', () {
      final result = collapse([_op('a', 'p1')]);
      expect(result.length, 1);
      expect(result.first.id, 'a');
    });

    test('preserves every write to one record in creation order', () {
      final result = collapse([
        _op('a', 'p1', payload: const <String, dynamic>{'n': 1}, minute: 0),
        _op('b', 'p1', payload: const <String, dynamic>{'n': 2}, minute: 1),
      ]);

      expect(result.map((PendingOperation op) => op.id), ['a', 'b']);
      expect(result.map((PendingOperation op) => op.payload['n']), [1, 2]);
    });

    test('preserves create, update, and delete as separate events', () {
      final result = collapse([
        _op('a', 'p1', type: PendingOperationType.create, minute: 0),
        _op('b', 'p1', type: PendingOperationType.update, minute: 1),
        _op('c', 'p1', type: PendingOperationType.delete, minute: 2),
      ]);

      expect(result.map((PendingOperation op) => op.id), ['a', 'b', 'c']);
      expect(result.map((PendingOperation op) => op.type), [
        PendingOperationType.create,
        PendingOperationType.update,
        PendingOperationType.delete,
      ]);
    });

    test('different records are kept separate', () {
      final result = collapse([_op('a', 'p1'), _op('b', 'p2')]);
      expect(result.length, 2);
    });

    test('different entities with the same id stay separate', () {
      final result = collapse([
        _op('a', 'x1', entity: 'products'),
        _op('b', 'x1', entity: 'customers'),
      ]);
      expect(result.length, 2);
    });

    test('result is ordered oldest first', () {
      final result = collapse([
        _op('a', 'p2', minute: 5),
        _op('b', 'p1', minute: 1),
      ]);
      expect(result.first.entityId, 'p1');
      expect(result.last.entityId, 'p2');
    });

    test('an empty queue collapses to nothing', () {
      expect(collapse(const <PendingOperation>[]), isEmpty);
    });
  });

  group('SyncSummary', () {
    test('a fully synced run reports zero remaining', () {
      const summary = SyncSummary(attempted: 3, succeeded: 3, remaining: 0);
      expect(summary.isFullySynced, isTrue);
    });

    test('a skipped run is not reported as synced', () {
      expect(SyncSummary.skipped.isFullySynced, isFalse);
    });

    test('a pull failure is not reported as fully synced', () {
      const summary = SyncSummary(
        attempted: 0,
        succeeded: 0,
        remaining: 0,
        lastError: 'remote pull failed',
      );
      expect(summary.isFullySynced, isFalse);
    });
  });

  group('offline sync retry contract', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('store_sync_test');
      Hive.init(tempDir.path);
      LocalStorage.registerAdapters();
      HiveDataSource.setActiveTenant(
        userId: 'sync-user',
        storeId: 'sync-store',
        branchId: 'sync-branch',
      );
    });

    tearDown(() async {
      await Hive.close();
      HiveDataSource.resetTenantScopeForTesting();
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test(
      'pending operations remain bound to their user, store and branch',
      () async {
        HiveDataSource.setActiveTenant(
          userId: 'user-a',
          storeId: 'store-a',
          branchId: 'branch-a',
        );
        await HiveDataSource.enqueue(
          entity: 'sales',
          entityId: 'sale-a',
          type: PendingOperationType.create,
          payload: <String, dynamic>{'id': 'sale-a'},
        );

        final queued = await HiveDataSource.pendingOperations();
        expect(queued.single.userId, 'user-a');
        expect(queued.single.storeId, 'store-a');
        expect(queued.single.branchId, 'branch-a');

        HiveDataSource.setActiveTenant(
          userId: 'user-b',
          storeId: 'store-b',
          branchId: 'branch-b',
        );
        expect(await HiveDataSource.pendingOperations(), isEmpty);

        HiveDataSource.setActiveTenant(
          userId: 'user-a',
          storeId: 'store-a',
          branchId: 'branch-a',
        );
        expect(
          (await HiveDataSource.pendingOperations()).single.entityId,
          'sale-a',
        );
      },
    );

    test(
      'legacy unbound operations are retained but are not replayable',
      () async {
        HiveDataSource.resetTenantScopeForTesting();
        final queue = await Hive.openBox<dynamic>(
          HiveDataSource.pendingBoxName,
        );
        final legacy = PendingOperation(
          id: 'legacy-operation',
          entity: 'sales',
          entityId: 'legacy-sale',
          type: PendingOperationType.create,
          payload: <String, dynamic>{'id': 'legacy-sale'},
          createdAt: DateTime.utc(2026),
        );
        await queue.put(legacy.id, legacy);

        HiveDataSource.setActiveTenant(
          userId: 'user-a',
          storeId: 'store-a',
          branchId: 'branch-a',
        );
        expect(await HiveDataSource.pendingOperations(), isEmpty);

        HiveDataSource.resetTenantScopeForTesting();
        expect(await HiveDataSource.pendingOperations(), isEmpty);
        expect(
          queue.get(legacy.id),
          legacy,
          reason: 'legacy queue data stays intact',
        );
      },
    );

    test('sale retry after a lost response reduces stock once', () async {
      final server = _RetryingFakeServer()..failAfterNextCommit = true;
      await HiveDataSource.enqueue(
        entity: 'sales',
        entityId: 'sale-a',
        type: PendingOperationType.create,
        payload: <String, dynamic>{
          'id': 'sale-a',
          'status': 1,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'productId': 'p1', 'quantity': 3},
          ],
        },
      );

      final first = await _run(server);
      expect(first.remaining, 1);
      expect(server.productStock['p1'], 7);

      final retry = await _run(server);
      expect(retry.remaining, 0);
      expect(server.productStock['p1'], 7);
    });

    test('concurrent sync requests do not replay the active queue', () async {
      await HiveDataSource.enqueue(
        entity: 'products',
        entityId: 'p1',
        type: PendingOperationType.update,
        payload: <String, dynamic>{'id': 'p1'},
      );
      final adapter = _BlockingAdapter();
      final service = SyncService(adapter: adapter, monitor: _AlwaysOnline());
      final firstRun = service.syncNow();
      await adapter.entered.future;

      final concurrentRun = await service.syncNow();
      expect(concurrentRun.attempted, 0);
      expect(adapter.pushes, 1);

      adapter.release.complete();
      await firstRun;
      expect(adapter.pushes, 1);
      expect(await HiveDataSource.pendingCount(), 0);
    });

    test('scope switch stops the remaining queued operations', () async {
      await HiveDataSource.enqueue(
        entity: 'products',
        entityId: 'first',
        type: PendingOperationType.update,
        payload: <String, dynamic>{'id': 'first'},
      );
      await HiveDataSource.enqueue(
        entity: 'products',
        entityId: 'second',
        type: PendingOperationType.update,
        payload: <String, dynamic>{'id': 'second'},
      );
      final adapter = _BlockingAdapter();
      final service = SyncService(adapter: adapter, monitor: _AlwaysOnline());

      final run = service.syncNow();
      await adapter.entered.future;
      HiveDataSource.setActiveTenant(
        userId: 'other-user',
        storeId: 'other-store',
        branchId: 'other-branch',
      );
      adapter.release.complete();
      final summary = await run;

      expect(adapter.pushes, 1);
      expect(summary.succeeded, 1);
      expect(summary.lastError, contains('changed'));
      expect(await HiveDataSource.pendingOperations(), isEmpty);

      HiveDataSource.setActiveTenant(
        userId: 'sync-user',
        storeId: 'sync-store',
        branchId: 'sync-branch',
      );
      expect(
        (await HiveDataSource.pendingOperations()).single.entityId,
        'second',
      );
    });

    test('purchase retry after a lost response increases stock once', () async {
      final server = _RetryingFakeServer()..failAfterNextCommit = true;
      await HiveDataSource.enqueue(
        entity: 'purchases',
        entityId: 'purchase-a',
        type: PendingOperationType.create,
        payload: <String, dynamic>{
          'id': 'purchase-a',
          'status': 1,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'productId': 'p1', 'quantity': 4},
          ],
        },
      );

      await _run(server);
      expect(server.productStock['p1'], 14);
      final retry = await _run(server);
      expect(retry.remaining, 0);
      expect(server.productStock['p1'], 14);
    });

    test('payment retry keeps one financial record', () async {
      final server = _RetryingFakeServer()..failAfterNextCommit = true;
      await HiveDataSource.enqueue(
        entity: 'payments',
        entityId: 'payment-a',
        type: PendingOperationType.create,
        payload: <String, dynamic>{'id': 'payment-a', 'amount': 1500},
      );

      await _run(server);
      expect(server.payments, hasLength(1));
      final retry = await _run(server);
      expect(retry.remaining, 0);
      expect(server.payments, hasLength(1));
    });

    test('cash adjustment retry after a lost response applies once', () async {
      final server = _RetryingFakeServer()..failAfterNextCommit = true;
      await HiveDataSource.enqueue(
        entity: 'cash_adjustments',
        entityId: 'cash-adjustment-a',
        type: PendingOperationType.create,
        payload: <String, dynamic>{'amountChange': 500, 'notes': 'deposit'},
      );

      final first = await _run(server);
      expect(first.remaining, 1);
      expect(server.cashAdjustments, hasLength(1));

      final retry = await _run(server);
      expect(retry.remaining, 0);
      expect(server.cashAdjustments, hasLength(1));
    });

    test('stock adjustment retry after a lost response applies once', () async {
      final server = _RetryingFakeServer()..failAfterNextCommit = true;
      await HiveDataSource.enqueue(
        entity: 'stock_adjustments',
        entityId: 'stock-a',
        type: PendingOperationType.create,
        payload: <String, dynamic>{
          'operationId': 'stock-a',
          'productId': 'p1',
          'quantityChange': 5,
        },
      );

      final first = await _run(server);
      expect(first.remaining, 1);
      expect(server.productStock['p1'], 15);
      final retry = await _run(server);
      expect(retry.remaining, 0);
      expect(server.productStock['p1'], 15);
    });

    test('changed invoice payload with the same ID stays queued', () async {
      final server = _RetryingFakeServer();
      await HiveDataSource.enqueue(
        entity: 'sales',
        entityId: 'sale-same-id',
        type: PendingOperationType.create,
        payload: <String, dynamic>{
          'id': 'sale-same-id',
          'status': 1,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'productId': 'p1', 'quantity': 2},
          ],
        },
      );
      await HiveDataSource.enqueue(
        entity: 'sales',
        entityId: 'sale-same-id',
        type: PendingOperationType.update,
        payload: <String, dynamic>{
          'id': 'sale-same-id',
          'status': 1,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'productId': 'p1', 'quantity': 4},
          ],
        },
      );
      await HiveDataSource.enqueue(
        entity: 'stock_adjustments',
        entityId: 'stock-after-sale',
        type: PendingOperationType.create,
        payload: <String, dynamic>{
          'operationId': 'stock-after-sale',
          'productId': 'p1',
          'quantityChange': 1,
        },
      );

      final summary = await _run(server);
      expect(server.productStock['p1'], 8);
      expect(summary.succeeded, 1);
      expect(summary.remaining, 2);
      expect(summary.lastError, contains('reused with different data'));
    });

    test('pull applies a remote product to the local Hive cache', () async {
      final server = _RetryingFakeServer()
        ..productToPull = Product(
          id: 'remote-product',
          name: 'Remote item',
          sku: 'R-1',
          unit: ProductUnit.pack,
          stockQuantity: 8,
          unitCost: const Money(20),
          salePrice: const Money(30),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        );

      final summary = await _run(server);
      final pulled = await ProductRepository().getById('remote-product');

      expect(summary.remaining, 0);
      expect(pulled?.stockQuantity, 8);
      expect(pulled?.sku, 'R-1');
      expect(pulled?.unit, ProductUnit.pack);
    });

    test('pull preserves a product with an unconfirmed local write', () async {
      final local = Product(
        id: 'shared-product',
        name: 'Local name',
        stockQuantity: 4,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await ProductRepository().save(local);
      final server = _RetryingFakeServer()
        ..failAfterNextCommit = true
        ..productToPull = Product(
          id: local.id,
          name: 'Remote name',
          stockQuantity: 99,
          createdAt: DateTime(2025),
          updatedAt: DateTime(2025),
        );

      await _run(server);
      final cached = await ProductRepository().getById(local.id);
      expect(cached?.name, 'Local name');
      expect(cached?.stockQuantity, 4);
      expect(await HiveDataSource.pendingCount(), greaterThan(0));
    });

    test('a saved invoice retries once after a lost sync response', () async {
      final source = HiveDataSource<String>(
        boxName: 'sales',
        collection: 'sales',
        decode: (Object? raw) => raw is String ? raw : null,
      );
      final payload = <String, dynamic>{
        'id': 'sale-local',
        'status': 1,
        'items': <Map<String, dynamic>>[
          <String, dynamic>{'productId': 'p1', 'quantity': 3},
        ],
      };
      await source.putAndEnqueue(
        id: 'sale-local',
        value: 'saved offline',
        operations: <PendingWrite>[
          PendingWrite(
            entity: 'sales',
            entityId: 'sale-local',
            type: PendingOperationType.create,
            payload: payload,
          ),
        ],
      );
      final server = _RetryingFakeServer()..failAfterNextCommit = true;

      final first = await _run(server);
      expect(first.remaining, 1);
      expect(await source.getById('sale-local'), 'saved offline');
      expect(server.productStock['p1'], 7);

      final retry = await _run(server);
      expect(retry.remaining, 0);
      expect(server.productStock['p1'], 7);
    });

    test(
      'queue timestamps preserve insertion order for dependent events',
      () async {
        await HiveDataSource.enqueue(
          entity: 'products',
          entityId: 'p1',
          type: PendingOperationType.create,
          payload: <String, dynamic>{'id': 'p1'},
        );
        await HiveDataSource.enqueue(
          entity: 'stock_adjustments',
          entityId: 'stock-a',
          type: PendingOperationType.create,
          payload: <String, dynamic>{'productId': 'p1', 'quantityChange': 4},
        );

        final operations = await HiveDataSource.pendingOperations();
        expect(operations, hasLength(2));
        expect(operations.first.entity, 'products');
        expect(operations.last.entity, 'stock_adjustments');
        expect(
          operations.last.createdAt.isAfter(operations.first.createdAt),
          isTrue,
        );
      },
    );
  });
}
