import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/reports/domain/report_filter.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';

Sale _sale({
  required String id,
  required DateTime createdAt,
  Money paid = Money.zero,
  SaleStatus status = SaleStatus.completed,
  String? customerId,
}) {
  return Sale(
    id: id,
    invoiceNumber: 'INV-$id',
    items: const [
      SaleItem(
        productId: 'p1',
        productName: 'صنف',
        quantity: 2,
        unitPrice: Money(250),
      ),
    ],
    createdAt: createdAt,
    paid: paid,
    status: status,
    customerId: customerId,
  );
}

void main() {
  final now = DateTime(2026, 10, 10, 14, 30);

  group('ReportFilter period boundaries', () {
    test('today includes only same-day records', () {
      final filter = const ReportFilter();
      expect(filter.includesDate(DateTime(2026, 10, 10, 0, 1), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 10, 10, 23, 59), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 10, 9, 23, 59), now), isFalse);
      expect(filter.includesDate(DateTime(2026, 10, 11, 0, 0), now), isFalse);
    });

    test('yesterday is the single day before today', () {
      final filter = const ReportFilter(period: ReportPeriod.yesterday);
      expect(filter.includesDate(DateTime(2026, 10, 9, 12), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 10, 10, 0), now), isFalse);
      expect(filter.includesDate(DateTime(2026, 10, 8, 23), now), isFalse);
    });

    test('last 7 days spans 7 calendar days inclusive', () {
      final filter = const ReportFilter(period: ReportPeriod.last7Days);
      expect(filter.includesDate(DateTime(2026, 10, 10), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 10, 4), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 10, 3), now), isFalse);
    });

    test('this month starts on day one', () {
      final filter = const ReportFilter(period: ReportPeriod.thisMonth);
      expect(filter.includesDate(DateTime(2026, 10, 1, 0), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 9, 30, 23), now), isFalse);
    });

    test('last month covers the previous calendar month', () {
      final filter = const ReportFilter(period: ReportPeriod.lastMonth);
      expect(filter.includesDate(DateTime(2026, 9, 15), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 9, 1), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 9, 30), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 10, 1), now), isFalse);
    });

    test('last month rolls across a year boundary', () {
      final jan = DateTime(2026, 1, 15);
      final filter = const ReportFilter(period: ReportPeriod.lastMonth);
      expect(filter.includesDate(DateTime(2025, 12, 20), jan), isTrue);
      expect(filter.includesDate(DateTime(2025, 11, 30), jan), isFalse);
    });
  });

  group('ReportFilter custom range validation', () {
    test('rejects an end date earlier than the start date', () {
      final filter = ReportFilter(
        period: ReportPeriod.custom,
        startDate: DateTime(2026, 10, 10),
        endDate: DateTime(2026, 10, 1),
      );
      expect(filter.hasInvalidCustomRange, isTrue);
    });

    test('accepts a valid custom range', () {
      final filter = ReportFilter(
        period: ReportPeriod.custom,
        startDate: DateTime(2026, 10, 1),
        endDate: DateTime(2026, 10, 10),
      );
      expect(filter.hasInvalidCustomRange, isFalse);
      expect(filter.includesDate(DateTime(2026, 10, 5), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 10, 11), now), isFalse);
      expect(filter.includesDate(DateTime(2026, 9, 30), now), isFalse);
    });

    test('custom range is inclusive on both ends', () {
      final filter = ReportFilter(
        period: ReportPeriod.custom,
        startDate: DateTime(2026, 10, 1),
        endDate: DateTime(2026, 10, 3),
      );
      expect(filter.includesDate(DateTime(2026, 10, 1), now), isTrue);
      expect(filter.includesDate(DateTime(2026, 10, 3, 22), now), isTrue);
    });
  });

  group('ReportFilter combining filters', () {
    test('applies date, status, payment and customer together (AND)', () {
      final filter = ReportFilter(
        saleStatus: SaleStatus.completed,
        paymentState: PaymentState.unpaid,
        customerId: 'c1',
      );
      final matching = _sale(
        id: 'a',
        createdAt: DateTime(2026, 10, 10),
        customerId: 'c1',
      );
      final wrongCustomer = _sale(
        id: 'b',
        createdAt: DateTime(2026, 10, 10),
        customerId: 'c2',
      );
      final wrongStatus = _sale(
        id: 'c',
        createdAt: DateTime(2026, 10, 10),
        status: SaleStatus.cancelled,
        customerId: 'c1',
      );
      expect(filter.matchesSale(matching, now), isTrue);
      expect(filter.matchesSale(wrongCustomer, now), isFalse);
      expect(filter.matchesSale(wrongStatus, now), isFalse);
    });

    test('payment state partial matches partly paid invoices', () {
      final filter = const ReportFilter(paymentState: PaymentState.partial);
      final partial = _sale(
        id: 'a',
        createdAt: DateTime(2026, 10, 10),
        paid: const Money(100),
      );
      expect(filter.matchesSale(partial, now), isTrue);
    });

    test('filters the full dataset, not just the visible page', () {
      final filter = const ReportFilter(paymentState: PaymentState.paid);
      final sales = [
        _sale(
          id: 'a',
          createdAt: DateTime(2026, 10, 10),
          paid: const Money(500),
        ),
        _sale(id: 'b', createdAt: DateTime(2026, 10, 10)),
        _sale(
          id: 'c',
          createdAt: DateTime(2026, 10, 9),
          paid: const Money(500),
        ),
      ];
      final result = filter.applyToSales(sales, now);
      expect(result.map((s) => s.id), ['a']);
    });
  });

  group('ReportFilter reset semantics', () {
    test('defaults are inactive', () {
      expect(const ReportFilter().isActive, isFalse);
    });

    test('becomes active once a facet is set', () {
      expect(const ReportFilter().copyWith(customerId: 'c1').isActive, isTrue);
      expect(
        const ReportFilter().copyWith(type: ReportType.sales).isActive,
        isTrue,
      );
    });

    test('copyWith clears each facet explicitly', () {
      final filter = const ReportFilter(
        customerId: 'c1',
        supplierId: 's1',
        productId: 'p1',
        categoryId: 'cat1',
        saleStatus: SaleStatus.completed,
      );
      final cleared = filter.copyWith(
        clearCustomer: true,
        clearSupplier: true,
        clearProduct: true,
        clearCategory: true,
        clearSaleStatus: true,
      );
      expect(cleared.customerId, isNull);
      expect(cleared.supplierId, isNull);
      expect(cleared.productId, isNull);
      expect(cleared.categoryId, isNull);
      expect(cleared.saleStatus, isNull);
    });

    test('equality ignores time-of-day in custom dates', () {
      final a = ReportFilter(
        period: ReportPeriod.custom,
        startDate: DateTime(2026, 10, 1, 9),
        endDate: DateTime(2026, 10, 10, 18),
      );
      final b = ReportFilter(
        period: ReportPeriod.custom,
        startDate: DateTime(2026, 10, 1, 0),
        endDate: DateTime(2026, 10, 10, 5),
      );
      expect(a, b);
    });
  });
}
