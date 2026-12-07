import '../../../core/finance/finance_calculator.dart';
import '../../../core/finance/money.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/utils/json_parsing.dart';
import '../../sales/domain/sale.dart';
import '../../sales/domain/sale_item.dart';
import '../../sales/domain/sale_return_report_entry.dart';

/// Converts the return-item cache and still-pending return requests into report
/// records. Server rows carry exact refunds; queued rows are estimates only.
List<SaleReturnReportEntry> buildSaleReturnReportEntries({
  required List<Map<String, dynamic>> persistedItems,
  required List<PendingOperation> pendingOperations,
  required List<Sale> sales,
}) {
  final salesById = {for (final sale in sales) sale.id: sale};
  final itemsById = <int, (Sale, SaleItem)>{};
  for (final sale in sales) {
    for (final item in sale.items) {
      final id = item.serverItemId;
      if (id != null) itemsById[id] = (sale, item);
    }
  }

  final persistedEntries = <String, _ReturnAggregate>{};
  final returnedQuantities = <int, int>{};
  final persistedReturnIds = <String>{};
  for (final row in persistedItems) {
    final returnId = row['sale_return_id']?.toString();
    final saleId = row['sale_id']?.toString();
    final itemId = _asInt(row['sale_item_id']);
    final quantity = _asInt(row['quantity']);
    final refund = _asInt(row['refund_amount']);
    final createdAt = asDateTimeOrNull(row['created_at']);
    if (returnId == null ||
        saleId == null ||
        itemId == null ||
        quantity == null ||
        refund == null ||
        createdAt == null) {
      continue;
    }
    final sale = salesById[saleId];
    if (sale == null) continue;
    persistedReturnIds.add(returnId);
    final aggregate = persistedEntries.putIfAbsent(
      returnId,
      () => _ReturnAggregate(id: returnId, sale: sale, createdAt: createdAt),
    );
    aggregate.refund += refund;
    final item = itemsById[itemId]?.$2;
    if (item != null) {
      aggregate.cost += item.unitCost.units * quantity;
      aggregate.productIds.add(item.productId);
    } else if (row['product_id'] != null) {
      aggregate.productIds.add(row['product_id'].toString());
    }
    returnedQuantities.update(
      itemId,
      (current) => current + quantity,
      ifAbsent: () => quantity,
    );
  }

  final pendingEntries = <SaleReturnReportEntry>[];
  final queuedReturns =
      pendingOperations
          .where((operation) => operation.entity == 'sale_returns')
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  for (final operation in queuedReturns) {
    final payload = operation.payload;
    final id = payload['id']?.toString() ?? operation.entityId;
    if (persistedReturnIds.contains(id)) continue;
    final saleId = payload['saleId']?.toString();
    final sale = saleId == null ? null : salesById[saleId];
    final rawItems = payload['items'];
    final createdAt =
        asDateTimeOrNull(payload['createdAt']) ?? operation.createdAt;
    if (sale == null || rawItems is! List) continue;
    var refund = 0;
    var cost = 0;
    final productIds = <String>{};
    for (final raw in rawItems.whereType<Map>()) {
      final itemId = _asInt(raw['saleItemId']);
      final quantity = _asInt(raw['quantity']);
      if (itemId == null || quantity == null || quantity <= 0) continue;
      final entry = itemsById[itemId];
      if (entry == null || entry.$1.id != sale.id) continue;
      final item = entry.$2;
      final prior = returnedQuantities[itemId] ?? 0;
      refund += estimateSaleReturnRefund(
        sale: sale,
        item: item,
        priorQuantity: prior,
        quantity: quantity,
      );
      cost += item.unitCost.units * quantity;
      productIds.add(item.productId);
      returnedQuantities[itemId] = prior + quantity;
    }
    pendingEntries.add(
      SaleReturnReportEntry(
        id: id,
        saleId: sale.id,
        invoiceNumber: sale.displayInvoiceNumber,
        createdAt: createdAt,
        refundAmount: Money(refund),
        costReturned: Money(cost),
        isPending: true,
        productIds: productIds,
      ),
    );
  }

  return [
    for (final value in persistedEntries.values)
      SaleReturnReportEntry(
        id: value.id,
        saleId: value.sale.id,
        invoiceNumber: value.sale.displayInvoiceNumber,
        createdAt: value.createdAt,
        refundAmount: Money(value.refund),
        costReturned: Money(value.cost),
        isPending: false,
        productIds: value.productIds,
      ),
    ...pendingEntries,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}

/// Mirrors the integer allocation used by the existing return RPC.
int estimateSaleReturnRefund({
  required Sale sale,
  required SaleItem item,
  required int priorQuantity,
  required int quantity,
}) {
  if (sale.items.isEmpty ||
      item.quantity <= 0 ||
      item.serverItemId == null ||
      quantity <= 0) {
    return 0;
  }
  final invoiceSubtotal = sale.items.fold(
    0,
    (sum, line) => sum + line.total.units,
  );
  if (invoiceSubtotal <= 0) return 0;
  final invoiceDiscount = FinanceCalculator.discountAmount(
    subtotal: Money(invoiceSubtotal),
    discount: sale.discount,
    isPercentage: sale.discountIsPercentage,
  ).units;
  final lastId = sale.items
      .map((line) => line.serverItemId ?? -1)
      .reduce((left, right) => left > right ? left : right);
  final floorTotal = sale.items
      .where((line) => line.serverItemId != lastId)
      .fold<int>(
        0,
        (sum, line) =>
            sum + invoiceDiscount * line.total.units ~/ invoiceSubtotal,
      );
  final lineDiscount = item.serverItemId == lastId
      ? invoiceDiscount - floorTotal
      : invoiceDiscount * item.total.units ~/ invoiceSubtotal;
  final lineAfterDiscount = item.total.units - lineDiscount;
  final before = lineAfterDiscount * priorQuantity ~/ item.quantity;
  final after = lineAfterDiscount * (priorQuantity + quantity) ~/ item.quantity;
  return after - before;
}

class _ReturnAggregate {
  _ReturnAggregate({
    required this.id,
    required this.sale,
    required this.createdAt,
  });
  final String id;
  final Sale sale;
  final DateTime createdAt;
  int refund = 0;
  int cost = 0;
  final Set<String> productIds = <String>{};
}

int? _asInt(Object? value) => value is int ? value : int.tryParse('$value');
