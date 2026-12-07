import '../../../core/finance/money.dart';
import '../../expenses/domain/expense.dart';
import '../../payments/domain/payment.dart';
import '../../purchases/domain/purchase.dart';
import '../../sales/domain/sale.dart';
import '../../sales/domain/sale_return_report_entry.dart';
import 'report_summary.dart';

/// A single point in a time series, e.g. one day's revenue.
class TimePoint {
  const TimePoint({required this.date, required this.amount});

  final DateTime date;
  final Money amount;
}

/// A labelled total, e.g. revenue for one payment method or product.
class CategoryTotal {
  const CategoryTotal({
    required this.label,
    required this.amount,
    this.count = 0,
  });

  final String label;
  final Money amount;

  /// Supporting count (units sold, invoices, etc.).
  final int count;
}

/// Groups and series helpers for report charts and breakdown tables.
///
/// All values are integer YER and derived from the same filtered datasets the
/// summary cards use, so a chart can never contradict the totals beside it.
class ReportSeries {
  const ReportSeries._();

  /// Buckets [sales] revenue by calendar day, oldest first.
  static List<TimePoint> salesByDay(List<Sale> sales) {
    final byDay = <DateTime, Money>{};
    for (final sale in sales) {
      if (!sale.status.isEffective) continue;
      final day = DateTime(
        sale.createdAt.year,
        sale.createdAt.month,
        sale.createdAt.day,
      );
      byDay[day] = (byDay[day] ?? Money.zero) + sale.total;
    }
    final keys = byDay.keys.toList()..sort();
    return keys.map((d) => TimePoint(date: d, amount: byDay[d]!)).toList();
  }

  /// Daily sales after confirmed refunds on their transaction dates.
  /// Pending offline return estimates are excluded from confirmed net sales.
  static List<TimePoint> netSalesByDay(
    List<Sale> sales,
    List<SaleReturnReportEntry> returns,
  ) {
    final byDay = <DateTime, Money>{};
    for (final sale in sales.where((sale) => sale.status.isEffective)) {
      final day = DateTime(
        sale.createdAt.year,
        sale.createdAt.month,
        sale.createdAt.day,
      );
      byDay[day] = (byDay[day] ?? Money.zero) + sale.total;
    }
    for (final entry in returns.where((entry) => !entry.isPending)) {
      final day = DateTime(
        entry.createdAt.year,
        entry.createdAt.month,
        entry.createdAt.day,
      );
      byDay[day] = (byDay[day] ?? Money.zero) - entry.refundAmount;
    }
    final keys = byDay.keys.toList()..sort();
    return keys
        .map((day) => TimePoint(date: day, amount: byDay[day]!))
        .toList();
  }

  /// Buckets [purchases] spend by calendar day, oldest first.
  static List<TimePoint> purchasesByDay(List<Purchase> purchases) {
    final byDay = <DateTime, Money>{};
    for (final purchase in purchases) {
      final day = DateTime(
        purchase.createdAt.year,
        purchase.createdAt.month,
        purchase.createdAt.day,
      );
      byDay[day] = (byDay[day] ?? Money.zero) + purchase.netTotal;
    }
    final keys = byDay.keys.toList()..sort();
    return keys.map((d) => TimePoint(date: d, amount: byDay[d]!)).toList();
  }

  /// Buckets operating expenses by calendar day, oldest first.
  static List<TimePoint> expensesByDay(List<Expense> expenses) {
    final byDay = <DateTime, Money>{};
    for (final expense in expenses) {
      final day = DateTime(
        expense.createdAt.year,
        expense.createdAt.month,
        expense.createdAt.day,
      );
      byDay[day] = (byDay[day] ?? Money.zero) + expense.amount;
    }
    final keys = byDay.keys.toList()..sort();
    return keys.map((d) => TimePoint(date: d, amount: byDay[d]!)).toList();
  }

  /// Fills gaps so charts preserve calendar spacing and show zero-activity days.
  ///
  /// For ranges over 92 days, values are grouped by month to keep the chart
  /// readable and avoid allocating thousands of daily bars.
  static List<TimePoint> completeRange(
    List<TimePoint> points, {
    required DateTime start,
    required DateTime end,
  }) {
    final first = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    if (last.isBefore(first)) return const <TimePoint>[];
    final days = last.difference(first).inDays + 1;
    final byDate = <DateTime, Money>{
      for (final point in points)
        DateTime(point.date.year, point.date.month, point.date.day):
            point.amount,
    };
    if (days > 92) {
      final byMonth = <DateTime, Money>{};
      for (
        var month = DateTime(first.year, first.month);
        !month.isAfter(DateTime(last.year, last.month));
        month = DateTime(month.year, month.month + 1)
      ) {
        var total = Money.zero;
        byDate.forEach((date, amount) {
          if (date.year == month.year && date.month == month.month) {
            total += amount;
          }
        });
        byMonth[month] = total;
      }
      return byMonth.entries
          .map((entry) => TimePoint(date: entry.key, amount: entry.value))
          .toList();
    }
    return List<TimePoint>.generate(days, (index) {
      final date = first.add(Duration(days: index));
      return TimePoint(date: date, amount: byDate[date] ?? Money.zero);
    });
  }

  /// Customer payments by actual tender method, not invoice paid snapshots.
  static List<CategoryTotal> customerPaymentsByMethod(List<Payment> payments) {
    final amounts = <PaymentMethod, Money>{};
    final counts = <PaymentMethod, int>{};
    for (final payment in payments) {
      if (payment.partyType != PaymentPartyType.customer) continue;
      amounts[payment.method] =
          (amounts[payment.method] ?? Money.zero) + payment.amount;
      counts[payment.method] = (counts[payment.method] ?? 0) + 1;
    }
    return PaymentMethod.values
        .where((method) => amounts.containsKey(method))
        .map(
          (method) => CategoryTotal(
            label: method.arabicLabel,
            amount: amounts[method]!,
            count: counts[method]!,
          ),
        )
        .toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));
  }

  /// Best-selling products by revenue, highest first.
  ///
  /// Quantity is also returned as [CategoryTotal.count] for reports that rank
  /// by units instead.
  static List<CategoryTotal> bestSellingProducts(
    List<Sale> sales, {
    int limit = 10,
    String? productId,
    String? categoryId,
    Map<String, String?> categoryByProductId = const <String, String?>{},
  }) {
    final revenue = <String, Money>{};
    final quantity = <String, int>{};
    final name = <String, String>{};
    for (final sale in sales) {
      final lineRevenue = _lineRevenueAfterInvoiceDiscount(sale);
      for (var index = 0; index < sale.items.length; index++) {
        final item = sale.items[index];
        if (productId != null && item.productId != productId) continue;
        if (categoryId != null &&
            categoryByProductId[item.productId] != categoryId) {
          continue;
        }
        revenue[item.productId] =
            (revenue[item.productId] ?? Money.zero) + lineRevenue[index];
        quantity[item.productId] =
            (quantity[item.productId] ?? 0) + item.quantity;
        name[item.productId] = item.productName;
      }
    }
    final entries = revenue.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries
        .take(limit)
        .map(
          (e) => CategoryTotal(
            label: name[e.key] ?? e.key,
            amount: e.value,
            count: quantity[e.key] ?? 0,
          ),
        )
        .toList();
  }

  /// Allocates invoice-level discounts to lines proportionally using integer
  /// Rial arithmetic. The allocated values add up exactly to [Sale.total].
  static List<Money> _lineRevenueAfterInvoiceDiscount(Sale sale) {
    final lineTotals = sale.items.map((item) => item.total.units).toList();
    final subtotal = lineTotals.fold<int>(0, (sum, value) => sum + value);
    final discount = sale.appliedDiscount.units;
    if (lineTotals.isEmpty || subtotal <= 0 || discount <= 0) {
      return lineTotals.map(Money.new).toList();
    }

    final allocated = <int>[];
    final remainders = <(int index, int value)>[];
    var allocatedTotal = 0;
    for (var index = 0; index < lineTotals.length; index++) {
      final numerator = lineTotals[index] * discount;
      final share = numerator ~/ subtotal;
      allocated.add(share);
      allocatedTotal += share;
      remainders.add((index, numerator % subtotal));
    }
    remainders.sort((a, b) => b.$2.compareTo(a.$2));
    var leftover = discount - allocatedTotal;
    for (var index = 0; leftover > 0 && index < remainders.length; index++) {
      allocated[remainders[index].$1]++;
      leftover--;
    }
    return List<Money>.generate(
      lineTotals.length,
      (index) => Money(lineTotals[index] - allocated[index]),
    );
  }

  /// Expense totals grouped by category label, highest first.
  static List<CategoryTotal> expensesByCategory(ReportSummary summary) {
    final byCategory = <String, Money>{};
    for (final expense in summary.expenses) {
      final label = expense.category.arabicLabel;
      byCategory[label] = (byCategory[label] ?? Money.zero) + expense.amount;
    }
    final entries = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries
        .map((e) => CategoryTotal(label: e.key, amount: e.value))
        .toList();
  }
}
