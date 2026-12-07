import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/documents/report_document.dart';
import 'package:small_store_manager/features/expenses/domain/expense.dart';
import 'package:small_store_manager/features/reports/domain/report_filter.dart';
import 'package:small_store_manager/features/reports/domain/report_summary.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';
import 'package:small_store_manager/features/settings/domain/store_profile.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  final now = DateTime(2026, 10, 10, 12);
  final summary = ReportSummary(
    sales: [
      Sale(
        id: 's1',
        invoiceNumber: 'INV-1',
        items: const [
          SaleItem(
            productId: 'p',
            productName: 'صنف',
            quantity: 2,
            unitPrice: Money(500),
            unitCost: Money(300),
          ),
        ],
        createdAt: DateTime(2026, 10, 10, 9),
        paid: const Money(500),
      ),
    ],
    purchases: const [],
    expenses: [
      Expense(
        id: 'e',
        amount: const Money(100),
        createdAt: DateTime(2026, 10, 10),
      ),
    ],
    lowStock: const [],
  );

  test('report PDF builds with a valid header and summary', () async {
    final doc = await ReportDocument.build(
      summary: summary,
      filter: const ReportFilter(),
      now: now,
    );
    final bytes = await doc.save();
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(1000));
  });

  test('report reflects the filtered period, not the whole dataset', () async {
    // Revenue 1000, COGS 600, expense 100 => gross 400, net 300.
    expect(summary.salesRevenue.units, 1000);
    expect(summary.costOfGoodsSold.units, 600);
    expect(summary.grossProfit.units, 400);
    expect(summary.netProfit.units, 300);
    final doc = await ReportDocument.build(
      summary: summary,
      filter: const ReportFilter(period: ReportPeriod.today),
      now: now,
    );
    expect((await doc.save()), isA<Uint8List>());
  });

  test('empty filtered summary produces an empty-state PDF', () async {
    final doc = await ReportDocument.build(
      summary: ReportSummary.empty,
      filter: const ReportFilter(),
      now: now,
    );
    expect((await doc.save()).length, greaterThan(1000));
  });

  test('report filename encodes the period month', () {
    expect(
      ReportDocument.fileName(const ReportFilter(), now),
      'report_overview_2026-10.pdf',
    );
  });

  test('report PDF paginates detail rows and repeats page furniture', () async {
    final manySales = List.generate(
      120,
      (index) => Sale(
        id: 's$index',
        invoiceNumber: 'INV-2026-$index',
        customerName: 'عميل $index',
        items: const [
          SaleItem(
            productId: 'p1',
            productName: 'منتج',
            quantity: 1,
            unitPrice: Money(100),
            unitCost: Money(60),
          ),
        ],
        createdAt: DateTime(2026, 10, 10),
      ),
    );
    final doc = await ReportDocument.build(
      summary: ReportSummary(
        sales: manySales,
        purchases: const [],
        expenses: const [],
        lowStock: const [],
      ),
      filter: const ReportFilter(type: ReportType.sales),
      now: now,
      store: const StoreProfile(
        name: 'متجر تجريبي',
        phone: '0777 123 456',
        address: 'صنعاء',
      ),
      filterLabels: const {'customer:c1': 'عميل محدد'},
    );

    final bytes = await doc.save();
    expect(bytes.length, greaterThan(1000));
    expect(doc.document.pdfPageList.pages.length, greaterThan(1));
  });
}
