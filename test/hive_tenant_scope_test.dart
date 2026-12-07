import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/offline/pending_operation.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/features/inventory/data/product_repository.dart';
import 'package:small_store_manager/features/inventory/domain/product.dart';

void main() {
  late Directory tempDir;

  HiveDataSource<String> makeSource() => HiveDataSource<String>(
    boxName: 'customers',
    collection: 'customers',
    decode: (Object? raw) => raw is String ? raw : null,
  );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tenant_scope_test');
    Hive.init(tempDir.path);
    LocalStorage.registerAdapters();
    HiveDataSource.resetTenantScopeForTesting();
  });

  tearDown(() async {
    await Hive.close();
    HiveDataSource.resetTenantScopeForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test(
    'unscoped repositories cannot read, write, or delete a legacy box',
    () async {
      final legacy = await Hive.openBox<dynamic>('customers');
      await legacy.put('legacy-customer', 'legacy data');
      final source = makeSource();

      await expectLater(source.getAll(), throwsA(isA<StateError>()));
      await expectLater(
        source.put('new-customer', 'new data'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        source.delete('legacy-customer'),
        throwsA(isA<StateError>()),
      );
      expect(legacy.get('legacy-customer'), 'legacy data');
      expect(legacy.get('new-customer'), isNull);
    },
  );

  test('writes stay in the captured store and branch partition', () async {
    final source = makeSource();
    HiveDataSource.setActiveTenant(
      userId: 'user-a',
      storeId: 'store-a',
      branchId: 'branch-a',
    );
    final scopeA = HiveDataSource.requireActiveTenant();
    await source.putAndEnqueue(
      id: 'customer-a',
      value: 'A data',
      scope: scopeA,
      operations: <PendingWrite>[
        PendingWrite(
          entity: 'customers',
          entityId: 'customer-a',
          type: PendingOperationType.create,
          payload: <String, dynamic>{'id': 'customer-a'},
        ),
      ],
    );

    HiveDataSource.setActiveTenant(
      userId: 'user-b',
      storeId: 'store-b',
      branchId: 'branch-b',
    );
    expect(await source.getAll(), isEmpty);
    expect(await HiveDataSource.pendingOperations(), isEmpty);

    HiveDataSource.setActiveTenant(
      userId: 'user-a',
      storeId: 'store-a',
      branchId: 'branch-a',
    );
    expect(await source.getById('customer-a'), 'A data');
    final pending = await HiveDataSource.pendingOperations();
    expect(pending.single.storeId, 'store-a');
    expect(pending.single.branchId, 'branch-a');
  });

  test(
    'queue failure restores the prior value and reports the failed save',
    () async {
      final source = makeSource();
      HiveDataSource.setActiveTenant(
        userId: 'user-a',
        storeId: 'store-a',
        branchId: 'branch-a',
      );
      await source.put('customer-a', 'old value');
      HiveDataSource.failQueueWritesForTesting = true;

      await expectLater(
        source.putAndEnqueue(
          id: 'customer-a',
          value: 'new value',
          operations: <PendingWrite>[
            PendingWrite(
              entity: 'customers',
              entityId: 'customer-a',
              type: PendingOperationType.update,
              payload: <String, dynamic>{'id': 'customer-a'},
            ),
          ],
        ),
        throwsA(
          isA<SyncQueueWriteException>()
              .having((error) => error.rollbackSucceeded, 'rollback', isTrue)
              .having(
                (error) => error.queueMayContainOperation,
                'queue',
                isFalse,
              ),
        ),
      );

      HiveDataSource.failQueueWritesForTesting = false;
      expect(await source.getById('customer-a'), 'old value');
      expect(await HiveDataSource.pendingOperations(), isEmpty);
    },
  );

  test('delete queue failure restores the deleted record', () async {
    final source = makeSource();
    HiveDataSource.setActiveTenant(
      userId: 'user-a',
      storeId: 'store-a',
      branchId: 'branch-a',
    );
    await source.put('customer-a', 'existing value');
    HiveDataSource.failQueueWritesForTesting = true;

    await expectLater(
      source.deleteAndEnqueue(
        id: 'customer-a',
        operation: PendingWrite(
          entity: 'customers',
          entityId: 'customer-a',
          type: PendingOperationType.delete,
          payload: <String, dynamic>{'id': 'customer-a'},
        ),
      ),
      throwsA(isA<SyncQueueWriteException>()),
    );

    HiveDataSource.failQueueWritesForTesting = false;
    expect(await source.getById('customer-a'), 'existing value');
    expect(await HiveDataSource.pendingOperations(), isEmpty);
  });

  test(
    'product and stock events are saved together or restored together',
    () async {
      HiveDataSource.setActiveTenant(
        userId: 'user-a',
        storeId: 'store-a',
        branchId: 'branch-a',
      );
      final repository = ProductRepository();
      final product = Product(
        id: 'product-a',
        name: 'Rice',
        stockQuantity: 4,
        unitCost: const Money(5),
        salePrice: const Money(8),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      HiveDataSource.failQueueWritesForTesting = true;

      await expectLater(
        repository.save(product),
        throwsA(isA<SyncQueueWriteException>()),
      );
      expect(await repository.getById(product.id), isNull);
      expect(await HiveDataSource.pendingOperations(), isEmpty);

      HiveDataSource.failQueueWritesForTesting = false;
      await repository.save(product);
      final pending = await HiveDataSource.pendingOperations();
      expect(pending.map((PendingOperation operation) => operation.entity), [
        'products',
        'stock_adjustments',
      ]);
      expect(await repository.getById(product.id), isNotNull);
    },
  );

  test('enqueue refuses to create unbound work', () async {
    expect(
      await HiveDataSource.enqueue(
        entity: 'customers',
        entityId: 'legacy-customer',
        type: PendingOperationType.create,
        payload: <String, dynamic>{'id': 'legacy-customer'},
      ),
      isFalse,
    );
    final queue = await Hive.openBox<dynamic>(HiveDataSource.pendingBoxName);
    expect(queue.values, isEmpty);
  });
}
