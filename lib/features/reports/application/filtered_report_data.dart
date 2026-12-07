import '../../expenses/domain/expense.dart';
import '../../payments/domain/payment.dart';
import '../../purchases/domain/purchase.dart';
import '../../sales/domain/sale.dart';
import '../../sales/domain/sale_return_report_entry.dart';
import '../domain/report_filter.dart';

/// The exact records a report, its totals, and its export should use after a
/// [ReportFilter] is applied.
///
/// Pure and side-effect free, so date boundaries, combined (AND) filters, and
/// reset behave identically between screen and document.
class FilteredReportData {
  const FilteredReportData({
    required this.sales,
    required this.purchases,
    required this.expenses,
    this.payments = const <Payment>[],
    this.saleReturns = const <SaleReturnReportEntry>[],
  });

  const FilteredReportData.empty()
    : sales = const <Sale>[],
      purchases = const <Purchase>[],
      expenses = const <Expense>[],
      payments = const <Payment>[],
      saleReturns = const <SaleReturnReportEntry>[];

  /// Sales matching every active filter.
  final List<Sale> sales;

  /// Purchases matching every active filter.
  final List<Purchase> purchases;

  /// Expenses matching every active filter.
  final List<Expense> expenses;

  /// Payments whose party, linked invoice, and date match this report.
  final List<Payment> payments;

  /// Sales returns dated in the selected period.
  final List<SaleReturnReportEntry> saleReturns;

  /// Whether nothing matched at all.
  bool get isEmpty =>
      sales.isEmpty &&
      purchases.isEmpty &&
      expenses.isEmpty &&
      payments.isEmpty &&
      saleReturns.isEmpty;
}

/// Narrows raw datasets by a filter, delegating all matching rules to
/// [ReportFilter] so no filtering or payment-state logic is duplicated here.
class ReportFilterApplier {
  const ReportFilterApplier._();

  /// Applies [filter] relative to [now].
  static FilteredReportData apply({
    required ReportFilter filter,
    required List<Sale> sales,
    required List<Purchase> purchases,
    required List<Expense> expenses,
    List<Payment> payments = const <Payment>[],
    List<SaleReturnReportEntry> saleReturns = const <SaleReturnReportEntry>[],
    Map<String, String?> categoryByProductId = const <String, String?>{},
    required DateTime now,
  }) {
    final salesById = <String, Sale>{for (final sale in sales) sale.id: sale};
    final purchasesById = <String, Purchase>{
      for (final purchase in purchases) purchase.id: purchase,
    };
    return FilteredReportData(
      sales: sales
          .where(
            (Sale s) => filter.matchesSale(
              s,
              now,
              categoryByProductId: categoryByProductId,
              payments: payments,
            ),
          )
          .toList(),
      purchases: purchases
          .where(
            (Purchase p) => filter.matchesPurchase(
              p,
              now,
              categoryByProductId: categoryByProductId,
              payments: payments,
            ),
          )
          .toList(),
      expenses: expenses
          .where(
            (Expense e) =>
                filter.includesDate(e.createdAt, now) &&
                (filter.supplierId == null ||
                    e.supplierId == filter.supplierId),
          )
          .toList(),
      payments: payments
          .where(
            (Payment p) => filter.matchesPayment(
              p,
              now,
              categoryByProductId: categoryByProductId,
              salesById: salesById,
              purchasesById: purchasesById,
              payments: payments,
            ),
          )
          .toList(),
      saleReturns: saleReturns.where((entry) {
        final sale = salesById[entry.saleId];
        return sale != null &&
            filter.matchesSaleReturn(
              sale,
              entry.productIds,
              entry.createdAt,
              now,
              categoryByProductId: categoryByProductId,
              payments: payments,
            );
      }).toList(),
    );
  }
}
