import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/expenses/domain/expense.dart';
import 'package:small_store_manager/features/reports/domain/report_series.dart';
import 'package:small_store_manager/features/reports/domain/report_summary.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';

Sale _sale({
  required String id,
  required DateTime createdAt,
  required int quantity,
  required int unitPrice,
  required int unitCost,
  Money paid = Money.zero,
}) {
  return Sale(
    id: id,
    invoiceNumber: 'INV-$id',
    items: [
      SaleItem(
        productId: 'p1',
        productName: 'صنف',
        quantity: quantity,
        unitPrice: Money(unitPrice),
        unitCost: Money(unitCost),
      ),
    ],
    createdAt: createdAt,
    paid: paid,
  );
}

void main() {
  final sales = [
    _sale(
      id: 'a',
      createdAt: DateTime(2026, 10, 10),
      quantity: 2,
      unitPrice: 250,
      unitCost: 150,
      paid: const Money(500),
    ),
    _sale(
      id: 'b',
      createdAt: DateTime(2026, 10, 9),
      quantity: 1,
      unitPrice: 300,
      unitCost: 100,
    ),
  ];
  final expenses = [
    Expense(
      id: 'e1',
      amount: const Money(200),
      createdAt: DateTime(2026, 10, 10),
    ),
  ];

  final summary = ReportSummary(
    sales: sales,
    purchases: const [],
    expenses: expenses,
    lowStock: const [],
  );

  test('sales revenue sums each invoice total as integer YER', () {
    expect(summary.salesRevenue, const Money(800));
    expect(summary.salesCount, 2);
  });

  test('cost of goods sold uses the per-line snapshot cost', () {
    // 2*150 + 1*100 = 400.
    expect(summary.costOfGoodsSold, const Money(400));
  });

  test(
    'gross profit is revenue minus cost of goods, not sales minus purchases',
    () {
      expect(summary.grossProfit, const Money(400));
    },
  );

  test('net profit subtracts expenses from gross profit', () {
    expect(summary.expensesTotal, const Money(200));
    expect(summary.netProfit, const Money(200));
  });

  test('collected and remaining track paid and owed amounts', () {
    expect(summary.collected, const Money(500));
    expect(summary.customerRemaining, const Money(300));
  });

  test('gross margin percent is a whole number', () {
    // 400/800 = 50%.
    expect(summary.grossMarginPercent, 50);
  });

  test('best-selling products rank by revenue with quantity count', () {
    final best = ReportSeries.bestSellingProducts(sales);
    expect(best.length, 1);
    expect(best.first.label, 'صنف');
    expect(best.first.amount, const Money(800));
    expect(best.first.count, 3);
  });

  test('sales-by-day buckets revenue into sorted daily points', () {
    final series = ReportSeries.salesByDay(sales);
    expect(series.length, 2);
    expect(series.first.date.day, 9);
    expect(series.first.amount, const Money(300));
    expect(series.last.amount, const Money(500));
  });

  test('empty summary yields zeroed metrics without throwing', () {
    expect(ReportSummary.empty.salesRevenue, Money.zero);
    expect(ReportSummary.empty.grossProfit, Money.zero);
    expect(ReportSummary.empty.netProfit, Money.zero);
    expect(ReportSummary.empty.grossMarginPercent, 0);
  });
}
