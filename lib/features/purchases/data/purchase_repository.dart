import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/money.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/utils/local_id.dart';
import '../domain/purchase.dart';

/// Read and write access to purchase invoices.
class PurchaseRepository {
  PurchaseRepository()
    : _source = HiveDataSource<Purchase>(
        boxName: 'purchases',
        collection: 'purchases',
        decode: _decode,
      );

  final HiveDataSource<Purchase> _source;

  static Purchase? _decode(Object? raw) => raw is Purchase ? raw : null;

  /// All cached purchases, newest first.
  Future<List<Purchase>> getAll() async {
    final purchases = await _source.getAll();
    purchases.sort(
      (Purchase a, Purchase b) => b.createdAt.compareTo(a.createdAt),
    );
    return purchases;
  }

  /// The purchase with [id], or `null`.
  Future<Purchase?> getById(String id, {TenantBinding? scope}) =>
      _source.getById(id, scope: scope);

  /// Generates a unique offline-safe display reference, not a database ID.
  Future<String> nextPurchaseNumber() async {
    return newLocalReference('PUR');
  }

  /// Records [purchase] and queues it for sync.
  Future<void> save(Purchase purchase, {TenantBinding? scope}) async {
    await _source.putAndEnqueue(
      id: purchase.id,
      value: purchase,
      scope: scope,
      operations: <PendingWrite>[
        PendingWrite(
          entity: 'purchases',
          entityId: purchase.id,
          type: PendingOperationType.update,
          payload: purchase.toJson(),
        ),
      ],
    );
  }

  /// Purchases received on the same calendar day as [when].
  Future<List<Purchase>> purchasesOnDay(DateTime when) async {
    final purchases = await getAll();
    return purchases
        .where(
          (Purchase p) =>
              p.createdAt.year == when.year &&
              p.createdAt.month == when.month &&
              p.createdAt.day == when.day,
        )
        .toList();
  }

  /// Total spend across [purchases].
  static Money totalSpend(List<Purchase> purchases) {
    return purchases.fold(
      Money.zero,
      (Money sum, Purchase p) =>
          sum + (p.status.isEffective ? p.netTotal : Money.zero),
    );
  }

  /// Total still owed on [purchases].
  static Money totalPayable(List<Purchase> purchases) {
    return purchases.fold(
      Money.zero,
      (Money sum, Purchase p) =>
          sum + (p.status.isEffective ? p.remaining : Money.zero),
    );
  }
}
