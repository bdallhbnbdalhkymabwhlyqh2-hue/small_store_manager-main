import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/offline/pending_operation.dart';
import '../data/category_repository.dart';
import '../domain/product.dart';

final categoryRepositoryProvider = Provider<CategoryRepository>((ref) {
  ref.watch(syncDataRevisionProvider);
  return CategoryRepository();
});

final categoryRevisionProvider =
    NotifierProvider<CategoryRevisionNotifier, int>(
      CategoryRevisionNotifier.new,
    );

class CategoryRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

/// All cached categories, including archived categories for existing products.
final categoriesProvider = FutureProvider<List<Category>>((ref) async {
  ref.watch(categoryRevisionProvider);
  return ref.watch(categoryRepositoryProvider).getAll();
});

final pendingCategoryIdsProvider = FutureProvider<Set<String>>((ref) async {
  ref.watch(syncDataRevisionProvider);
  ref.watch(syncControllerProvider);
  final operations = await HiveDataSource.pendingOperations();
  return <String>{
    for (final operation in operations)
      if (operation.entity == 'categories' &&
          operation.type != PendingOperationType.delete)
        operation.entityId,
  };
});
