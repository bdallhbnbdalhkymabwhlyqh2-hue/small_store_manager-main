import '../../../core/finance/money.dart';

/// Confirmed return value, or a clearly marked client-side estimate still in
/// the sync queue.
class SaleReturnReportEntry {
  const SaleReturnReportEntry({
    required this.id,
    required this.saleId,
    required this.invoiceNumber,
    required this.createdAt,
    required this.refundAmount,
    required this.costReturned,
    required this.isPending,
    required this.productIds,
  });

  final String id;
  final String saleId;
  final String invoiceNumber;
  final DateTime createdAt;
  final Money refundAmount;
  final Money costReturned;
  final bool isPending;
  final Set<String> productIds;
}
