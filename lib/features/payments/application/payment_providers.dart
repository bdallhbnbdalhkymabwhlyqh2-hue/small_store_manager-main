import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/offline/pending_operation.dart';
import '../data/payment_repository.dart';
import '../domain/payment.dart';

/// Payment repository provider.
final paymentRepositoryProvider = Provider<PaymentRepository>((ref) {
  ref.watch(syncDataRevisionProvider);
  return PaymentRepository();
});

/// Cached payments for the register and account statements.
final allPaymentsProvider = FutureProvider<List<Payment>>((ref) async {
  return ref.watch(paymentRepositoryProvider).getAll();
});

/// Payment IDs that are still waiting for server acknowledgement.
final pendingPaymentIdsProvider = FutureProvider<Set<String>>((ref) async {
  ref.watch(syncDataRevisionProvider);
  ref.watch(syncControllerProvider);
  final operations = await HiveDataSource.pendingOperations();
  return <String>{
    for (final operation in operations)
      if (operation.entity == 'payments' &&
          operation.type != PendingOperationType.delete)
        operation.entityId,
  };
});
