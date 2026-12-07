import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/money.dart';
import '../../../core/offline/pending_operation.dart';
import '../domain/supplier.dart';

/// Read and write access to supplier accounts.
class SupplierRepository {
  SupplierRepository()
    : _source = HiveDataSource<Supplier>(
        boxName: 'suppliers',
        collection: 'suppliers',
        decode: _decode,
      );

  final HiveDataSource<Supplier> _source;

  static Supplier? _decode(Object? raw) => raw is Supplier ? raw : null;

  /// All cached suppliers, name order.
  Future<List<Supplier>> getAll() async {
    final suppliers = await _source.getAll();
    suppliers.sort((Supplier a, Supplier b) => a.name.compareTo(b.name));
    return suppliers;
  }

  /// The supplier with [id], or `null`.
  Future<Supplier?> getById(String id) => _source.getById(id);

  /// Creates or updates [supplier] and queues the write for sync.
  Future<Supplier> save(Supplier supplier, {TenantBinding? scope}) async {
    await _source.putAndEnqueue(
      id: supplier.id,
      value: supplier,
      scope: scope,
      operations: <PendingWrite>[
        PendingWrite(
          entity: 'suppliers',
          entityId: supplier.id,
          type: PendingOperationType.update,
          payload: supplier.toJson(),
        ),
      ],
    );
    return supplier;
  }

  /// Archives [id].
  Future<bool> archive(String id) async {
    final scope = HiveDataSource.requireActiveTenant();
    final existing = await _source.getById(id, scope: scope);
    if (existing == null) return false;
    await save(existing.copyWith(isActive: false), scope: scope);
    return true;
  }

  /// Permanently removes [id].
  Future<void> delete(String id) async {
    await _source.deleteAndEnqueue(
      id: id,
      operation: PendingWrite(
        entity: 'suppliers',
        entityId: id,
        type: PendingOperationType.delete,
        payload: <String, dynamic>{'id': id},
      ),
    );
  }

  /// Filters by a free-text term over name, phone and address.
  static List<Supplier> search(List<Supplier> suppliers, String term) {
    final query = term.trim().toLowerCase();
    if (query.isEmpty) return suppliers;
    return suppliers.where((Supplier s) {
      return s.name.toLowerCase().contains(query) ||
          (s.phone?.contains(query) ?? false) ||
          (s.address?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  /// Total still owed across [suppliers].
  static Money totalPayable(List<Supplier> suppliers) {
    return suppliers.fold(
      Money.zero,
      (Money sum, Supplier s) =>
          sum + (s.hasOutstandingBalance ? s.balance : Money.zero),
    );
  }
}
