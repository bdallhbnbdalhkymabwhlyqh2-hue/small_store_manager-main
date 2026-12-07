import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/offline/sync_providers.dart';
import '../domain/sale.dart';
import 'sale_providers.dart';

/// Every sale, newest first, for list screens and reports.
final allSalesProvider = FutureProvider<List<Sale>>((ref) async {
  return ref.watch(saleRepositoryProvider).getAll();
});

/// One locally cached invoice for the detail route.
final saleByIdProvider = FutureProvider.family<Sale?, String>((ref, id) async {
  return ref.watch(saleRepositoryProvider).getById(id);
});

/// Sale IDs with an outstanding write in the offline queue.
final pendingSaleIdsProvider = FutureProvider<Set<String>>((ref) async {
  ref.watch(syncDataRevisionProvider);
  ref.watch(syncControllerProvider);
  final operations = await HiveDataSource.pendingOperations();
  return <String>{
    for (final operation in operations)
      if (operation.entity == 'sales' &&
          operation.type != PendingOperationType.delete)
        operation.entityId,
  };
});
