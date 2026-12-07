import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/features/inventory/data/category_repository.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('category_repository');
    Hive.init(tempDir.path);
    LocalStorage.registerAdapters();
    HiveDataSource.resetTenantScopeForTesting();
    HiveDataSource.setActiveTenant(
      userId: 'user-a',
      storeId: 'store-a',
      branchId: 'branch-a',
    );
  });

  tearDown(() async {
    await Hive.close();
    HiveDataSource.resetTenantScopeForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('create, rename, and archive reuse the categories sync queue', () async {
    final repository = CategoryRepository();
    final created = await repository.create('  Drinks  ');
    await repository.rename(created, 'Cold drinks');
    await repository.archive(created.copyWith(name: 'Cold drinks'));

    final stored = await repository.getAll();
    expect(stored, hasLength(1));
    expect(stored.single.name, 'Cold drinks');
    expect(stored.single.isActive, isFalse);

    final queued = await HiveDataSource.pendingOperations();
    expect(queued, hasLength(3));
    expect(
      queued.map((operation) => operation.entity),
      everyElement('categories'),
    );
    expect(
      queued.map((operation) => operation.entityId),
      everyElement(created.id),
    );
    expect(queued.last.payload['isActive'], isFalse);
    expect(queued.first.storeId, 'store-a');
    expect(queued.first.branchId, 'branch-a');
  });

  test('failed queue write rolls back the category cache entry', () async {
    final repository = CategoryRepository();
    HiveDataSource.failQueueWritesForTesting = true;

    await expectLater(
      repository.create('Unsynced'),
      throwsA(isA<SyncQueueWriteException>()),
    );
    HiveDataSource.failQueueWritesForTesting = false;

    expect(await repository.getAll(), isEmpty);
    expect(await HiveDataSource.pendingOperations(), isEmpty);
  });
}
