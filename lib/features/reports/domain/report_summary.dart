import '../../../core/finance/finance_calculator.dart';
import '../../../core/finance/money.dart';
import '../../expenses/domain/expense.dart';
import '../../inventory/domain/product.dart';
import '../../payments/application/payment_balance.dart';
import '../../payments/domain/payment.dart';
import '../../purchases/domain/purchase.dart';
import '../../sales/domain/sale.dart';
import '../../sales/domain/sale_return_report_entry.dart';

/// Aggregated figures for one report, computed from the *filtered* datasets.
///
/// Every monetary value is integer YER ([Money]) derived through
/// [FinanceCalculator] and the repositories' own aggregates, so a summary can
/// never disagree with the invoices it summarises. This class performs no
/// persistence and no I/O — it is pure so it is exhaustively unit-testable.
class ReportSummary {
  const ReportSummary({
    required this.sales,
    required this.purchases,
    required this.expenses,
    required this.lowStock,
    this.payments = const <Payment>[],
    this.allPayments = const <Payment>[],
    this.saleReturns = const <SaleReturnReportEntry>[],
  });

  /// The empty summary, used while data is still loading.
  static const ReportSummary empty = ReportSummary(
    sales: <Sale>[],
    purchases: <Purchase>[],
    expenses: <Expense>[],
    lowStock: <Product>[],
    payments: <Payment>[],
    allPayments: <Payment>[],
    saleReturns: <SaleReturnReportEntry>[],
  );

  /// Effective sales in the period (already filtered).
  final List<Sale> sales;

  /// Effective purchases in the period (already filtered).
  final List<Purchase> purchases;

  /// Expenses in the period (already filtered).
  final List<Expense> expenses;

  /// Low-stock products (not date-scoped; a point-in-time inventory fact).
  final List<Product> lowStock;

  /// Payments whose actual transaction dates match the selected report period.
  final List<Payment> payments;

  /// Payments used to calculate the current balance of selected invoices.
  final List<Payment> allPayments;

  /// Sale returns during the period, including explicitly marked estimates.
  final List<SaleReturnReportEntry> saleReturns;

  /// Number of sales invoices.
  int get salesCount => sales.where((s) => s.status.isEffective).length;

  /// Number of purchase invoices.
  int get purchasesCount => purchases.length;

  /// Sales revenue: sum of each effective sale's total.
  Money get salesRevenue => sales.fold(
    Money.zero,
    (sum, sale) => sale.status.isEffective ? sum + sale.total : sum,
  );

  /// Confirmed refunds for returns within this report period.
  Money get returnedSalesRevenue => saleReturns.fold(
    Money.zero,
    (sum, entry) => entry.isPending ? sum : sum + entry.refundAmount,
  );

  /// Unconfirmed local refund estimate, displayed separately from net sales.
  Money get pendingReturnEstimate => saleReturns.fold(
    Money.zero,
    (sum, entry) => entry.isPending ? sum + entry.refundAmount : sum,
  );

  /// Sales after confirmed returns in the period.
  Money get netSalesRevenue => salesRevenue - returnedSalesRevenue;

  /// Cost of goods sold for the period's sales.
  Money get costOfGoodsSold =>
      sales.fold(
        Money.zero,
        (sum, sale) => sale.status.isEffective ? sum + sale.costOfGoods : sum,
      ) -
      saleReturns.fold(
        Money.zero,
        (sum, entry) => entry.isPending ? sum : sum + entry.costReturned,
      );

  /// Total purchase spend in the period.
  Money get purchasesTotal =>
      purchases.fold(Money.zero, (Money sum, Purchase p) => sum + p.netTotal);

  /// Total operating expenses in the period.
  Money get expensesTotal =>
      expenses.fold(Money.zero, (Money sum, Expense e) => sum + e.amount);

  /// Gross profit: sales revenue minus cost of goods sold.
  ///
  /// Deliberately **not** "sales minus purchases": purchases are stock inflows
  /// across possibly different goods and periods, not the cost of what was sold.
  Money get grossProfit => netSalesRevenue - costOfGoodsSold;

  /// Net profit: gross profit minus operating expenses.
  Money get netProfit => grossProfit - expensesTotal;

  /// Total collected from customers in the period.
  Money get collected =>
      sales.fold(
        Money.zero,
        (sum, sale) => sale.status.isEffective ? sum + sale.paid : sum,
      ) +
      payments
          .where((payment) => payment.partyType == PaymentPartyType.customer)
          .fold(Money.zero, (sum, payment) => sum + payment.amount);

  /// Total still owed by customers (remaining on sales).
  Money get customerRemaining => sales.fold(
    Money.zero,
    (sum, sale) => sum + outstandingOnSale(sale, allPayments),
  );

  /// Total still owed to suppliers (remaining on purchases).
  Money get supplierRemaining => purchases.fold(
    Money.zero,
    (sum, purchase) => sum + outstandingOnPurchase(purchase, allPayments),
  );

  /// Total paid to suppliers in the period.
  Money get supplierPaid =>
      purchases.fold(
        Money.zero,
        (sum, purchase) =>
            purchase.status.isEffective ? sum + purchase.paid : sum,
      ) +
      payments
          .where((payment) => payment.partyType == PaymentPartyType.supplier)
          .fold(Money.zero, (sum, payment) => sum + payment.amount);

  /// Gross margin as a whole-number percentage of revenue, or zero.
  int get grossMarginPercent => FinanceCalculator.profitMargin(
    revenue: netSalesRevenue,
    costOfGoods: costOfGoodsSold,
  ).round();
}
