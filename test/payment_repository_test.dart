import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/offline/pending_operation.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/features/payments/data/payment_repository.dart';
import 'package:small_store_manager/features/payments/domain/payment.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('payment_repository');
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

  test(
    'payment is stored locally and queued with stable ID and full payload',
    () async {
      final repository = PaymentRepository();
      final payment = Payment(
        id: 'payment-stable-id',
        amount: const Money(250),
        partyId: 'customer-a',
        partyType: PaymentPartyType.customer,
        method: PaymentMethod.mobileWallet,
        saleId: 'sale-a',
        createdAt: DateTime(2026, 10, 13, 9),
        notes: 'collection',
      );

      await repository.save(payment);

      expect(await repository.getById(payment.id), payment);
      final pending = await HiveDataSource.pendingOperations();
      expect(pending, hasLength(1));
      expect(pending.single.entity, 'payments');
      expect(pending.single.entityId, payment.id);
      expect(pending.single.type, PendingOperationType.update);
      expect(pending.single.payload, payment.toJson());
      expect(pending.single.storeId, 'store-a');
      expect(pending.single.branchId, 'branch-a');
    },
  );

  test('failed payment queue write restores local data', () async {
    final repository = PaymentRepository();
    final payment = Payment(
      id: 'payment-failed',
      amount: const Money(100),
      partyId: 'customer-a',
      createdAt: DateTime(2026, 10, 13),
    );
    HiveDataSource.failQueueWritesForTesting = true;

    await expectLater(
      repository.save(payment),
      throwsA(isA<SyncQueueWriteException>()),
    );
    HiveDataSource.failQueueWritesForTesting = false;

    expect(await repository.getAll(), isEmpty);
    expect(await HiveDataSource.pendingOperations(), isEmpty);
  });
}
