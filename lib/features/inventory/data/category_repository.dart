import '../../../core/data/hive_data_source.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/utils/local_id.dart';
import '../domain/product.dart';

/// Reads and writes categories through the existing category sync mapping.
class CategoryRepository {
  CategoryRepository()
    : _source = HiveDataSource<Category>(
        boxName: 'categories',
        collection: 'categories',
        decode: (raw) => raw is Category ? raw : null,
      );

  final HiveDataSource<Category> _source;

  Future<List<Category>> getAll() async {
    final categories = await _source.getAll();
    categories.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return categories;
  }

  Future<void> save(Category category) => _source.putAndEnqueue(
    id: category.id,
    value: category,
    operations: [
      PendingWrite(
        entity: 'categories',
        entityId: category.id,
        type: PendingOperationType.update,
        payload: category.toJson(),
      ),
    ],
  );

  Future<Category> create(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError.value(name, 'name', 'Required');
    final category = Category(id: newLocalId('category'), name: normalized);
    await save(category);
    return category;
  }

  Future<void> archive(Category category) =>
      save(category.copyWith(isActive: false));

  Future<void> rename(Category category, String name) {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError.value(name, 'name', 'Required');
    return save(category.copyWith(name: normalized, isActive: true));
  }
}
