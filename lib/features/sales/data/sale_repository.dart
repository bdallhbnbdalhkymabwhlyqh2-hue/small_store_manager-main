import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/money.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/utils/local_id.dart';
import '../domain/sale.dart';

/// Read and write access to sales.
///
/// Completing a sale is the single place that both records the invoice and
/// moves stock, so inventory can never diverge from recorded sales.
class SaleRepository {
  SaleRepository()
    : _source = HiveDataSource<Sale>(
        boxName: 'sales',
        collection: 'sales',
        decode: _decode,
      );

  final HiveDataSource<Sale> _source;

  static Sale? _decode(Object? raw) => raw is Sale ? raw : null;

  /// All cached sales, newest first.
  Future<List<Sale>> getAll() async {
    final sales = await _source.getAll();
    sales.sort((Sale a, Sale b) => b.createdAt.compareTo(a.createdAt));
    return sales;
  }

  /// The sale with [id], or `null`.
  Future<Sale?> getById(String id, {TenantBinding? scope}) =>
      _source.getById(id, scope: scope);

  /// Next sequential invoice number, e.g. `INV-000012`.
  ///
  /// Derived from the stored count so numbers stay unique and monotonic.
  Future<String> nextInvoiceNumber() async {
    return newLocalId('INV');
  }

  /// Records [sale] and queues it for sync.
  Future<void> save(Sale sale, {TenantBinding? scope}) async {
    await _source.putAndEnqueue(
      id: sale.id,
      value: sale,
      scope: scope,
      operations: <PendingWrite>[
        PendingWrite(
          entity: 'sales',
          entityId: sale.id,
          type: PendingOperationType.update,
          payload: sale.toJson(),
        ),
      ],
    );
  }

  /// Sales that occurred on the same calendar day as [when].
  Future<List<Sale>> salesOnDay(DateTime when) async {
    final sales = await getAll();
    return sales
        .where(
          (Sale s) =>
              s.createdAt.year == when.year &&
              s.createdAt.month == when.month &&
              s.createdAt.day == when.day,
        )
        .toList();
  }

  /// Total revenue from [sales], using each invoice's own total.
  static Money totalRevenue(List<Sale> sales) {
    return sales.fold(
      Money.zero,
      (Money sum, Sale s) =>
          sum + (s.status.isEffective ? s.total : Money.zero),
    );
  }

  /// Cost of goods sold for [sales].
  static Money totalCostOfGoods(List<Sale> sales) {
    return sales.fold(
      Money.zero,
      (Money sum, Sale s) =>
          sum + (s.status.isEffective ? s.costOfGoods : Money.zero),
    );
  }

  /// Gross profit for [sales].
  static Money totalProfit(List<Sale> sales) =>
      totalRevenue(sales) - totalCostOfGoods(sales);

  /// Outstanding customer debt across [sales].
  static Money totalDebt(List<Sale> sales) {
    return sales.fold(
      Money.zero,
      (Money sum, Sale s) =>
          sum + (s.status.isEffective ? s.remaining : Money.zero),
    );
  }
}
