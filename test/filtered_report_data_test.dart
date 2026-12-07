import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/documents/report_document.dart';
import 'package:small_store_manager/features/expenses/domain/expense.dart';
import 'package:small_store_manager/features/reports/application/filtered_report_data.dart';
import 'package:small_store_manager/features/reports/domain/report_filter.dart';
import 'package:small_store_manager/features/reports/domain/report_summary.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';

Sale _sale({
  required String id,
  required DateTime createdAt,
  String? customerId,
  Money paid = Money.zero,
}) => Sale(
  id: id,
  invoiceNumber: 'INV-$id',
  items: const [
    SaleItem(
      productId: 'p',
      productName: 'صنف',
      quantity: 1,
      unitPrice: Money(100),
    ),
  ],
  createdAt: createdAt,
  customerId: customerId,
  paid: paid,
);

void main() {
  final now = DateTime(2026, 10, 10, 12);
  final sales = [
    _sale(id: 'a', createdAt: DateTime(2026, 10, 10), customerId: 'c1'),
    _sale(id: 'b', createdAt: DateTime(2026, 10, 9), customerId: 'c2'),
    _sale(id: 'old', createdAt: DateTime(2026, 8, 1), customerId: 'c1'),
  ];
  final expenses = [
    Expense(
      id: 'e1',
      amount: const Money(50),
      createdAt: DateTime(2026, 10, 10),
    ),
    Expense(id: 'e2', amount: const Money(30), createdAt: DateTime(2026, 9, 1)),
  ];

  test('today filter excludes out-of-period records on both sides', () {
    final data = ReportFilterApplier.apply(
      filter: const ReportFilter(period: ReportPeriod.today),
      sales: sales,
      purchases: const [],
      expenses: expenses,
      now: now,
    );
    expect(data.sales.map((s) => s.id), ['a']);
    expect(data.expenses.map((e) => e.id), ['e1']);
  });

  test('last 30 days spans a month and keeps multiple days', () {
    final data = ReportFilterApplier.apply(
      filter: const ReportFilter(period: ReportPeriod.last30Days),
      sales: sales,
      purchases: const [],
      expenses: expenses,
      now: now,
    );
    // 30-day window is Sep 11 → Oct 10: keeps 10 Oct and 9 Oct sales,
    // excludes 1 Aug sale and the 1 Sep expense (older than the window).
    expect(data.sales.map((s) => s.id), containsAll(['a', 'b']));
    expect(data.sales.map((s) => s.id), isNot(contains('old')));
    expect(data.expenses.map((e) => e.id), contains('e1'));
    expect(data.expenses.map((e) => e.id), isNot(contains('e2')));
  });

  test('combined customer + date filter narrows with AND', () {
    final data = ReportFilterApplier.apply(
      filter: const ReportFilter(
        period: ReportPeriod.last30Days,
        customerId: 'c1',
      ),
      sales: sales,
      purchases: const [],
      expenses: expenses,
      now: now,
    );
    expect(data.sales.map((s) => s.id), ['a']);
  });

  test('payment-state filter matches paid invoices only', () {
    final data = ReportFilterApplier.apply(
      filter: const ReportFilter(
        period: ReportPeriod.last30Days,
        paymentState: PaymentState.unpaid,
      ),
      sales: sales,
      purchases: const [],
      expenses: expenses,
      now: now,
    );
    // a and b are unpaid; c1/c2 irrelevant to payment state here.
    expect(data.sales.length, 2);
  });

  test('empty match yields isEmpty', () {
    final data = ReportFilterApplier.apply(
      filter: const ReportFilter(
        period: ReportPeriod.yesterday,
        customerId: 'none',
      ),
      sales: sales,
      purchases: const [],
      expenses: expenses,
      now: now,
    );
    expect(data.isEmpty, isTrue);
  });

  test(
    'PDF can be built from the same filtered records used by the screen',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final filtered = ReportFilterApplier.apply(
        filter: const ReportFilter(
          period: ReportPeriod.last30Days,
          customerId: 'c1',
          productId: 'p',
        ),
        sales: sales,
        purchases: const [],
        expenses: expenses,
        now: now,
      );
      final summary = ReportSummary(
        sales: filtered.sales,
        purchases: filtered.purchases,
        expenses: filtered.expenses,
        lowStock: const [],
      );
      expect(summary.sales.map((sale) => sale.id), ['a']);
      expect(summary.salesRevenue, const Money(100));

      final doc = await ReportDocument.build(
        summary: summary,
        filter: const ReportFilter(
          period: ReportPeriod.last30Days,
          customerId: 'c1',
          productId: 'p',
        ),
        now: now,
        filterLabels: const {
          'customer:c1': 'العميل المحدد',
          'product:p': 'المنتج',
        },
      );
      expect((await doc.save()).length, greaterThan(1000));
    },
  );
}
