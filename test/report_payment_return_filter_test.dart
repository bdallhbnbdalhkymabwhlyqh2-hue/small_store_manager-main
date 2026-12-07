import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/payments/domain/payment.dart';
import 'package:small_store_manager/features/reports/application/filtered_report_data.dart';
import 'package:small_store_manager/features/reports/domain/report_filter.dart';
import 'package:small_store_manager/features/reports/domain/report_summary.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';
import 'package:small_store_manager/features/sales/domain/sale_return_report_entry.dart';

void main() {
  final oldSale = Sale(
    id: 'sale-old',
    invoiceNumber: 'INV-old',
    customerId: 'customer-a',
    items: const [
      SaleItem(
        productId: 'product-a',
        productName: 'Item',
        quantity: 2,
        unitPrice: Money(100),
      ),
    ],
    createdAt: DateTime(2026, 10, 1),
  );
  final laterPayment = Payment(
    id: 'payment-later',
    amount: const Money(50),
    partyId: 'customer-a',
    partyType: PaymentPartyType.customer,
    saleId: oldSale.id,
    createdAt: DateTime(2026, 10, 10, 10),
  );
  final returnEntry = SaleReturnReportEntry(
    id: 'return-1',
    saleId: oldSale.id,
    invoiceNumber: oldSale.displayInvoiceNumber,
    createdAt: DateTime(2026, 10, 10, 11),
    refundAmount: const Money(40),
    costReturned: const Money(20),
    isPending: false,
    productIds: const {'product-a'},
  );

  test('collections and returns use their event dates, not invoice dates', () {
    final data = ReportFilterApplier.apply(
      filter: const ReportFilter(period: ReportPeriod.today),
      sales: [oldSale],
      purchases: const [],
      expenses: const [],
      payments: [laterPayment],
      saleReturns: [returnEntry],
      now: DateTime(2026, 10, 10, 18),
    );

    expect(data.sales, isEmpty);
    expect(data.payments, [laterPayment]);
    expect(data.saleReturns, [returnEntry]);
    final summary = ReportSummary(
      sales: data.sales,
      purchases: data.purchases,
      expenses: data.expenses,
      lowStock: const [],
      payments: data.payments,
      allPayments: [laterPayment],
      saleReturns: data.saleReturns,
    );
    expect(summary.collected, const Money(50));
    expect(summary.returnedSalesRevenue, const Money(40));
  });

  test('invoice payment state reflects later payment rows', () {
    final partial = ReportFilterApplier.apply(
      filter: const ReportFilter(
        period: ReportPeriod.today,
        paymentState: PaymentState.partial,
      ),
      sales: [oldSale.copyWith(createdAt: DateTime(2026, 10, 10))],
      purchases: const [],
      expenses: const [],
      payments: [laterPayment],
      now: DateTime(2026, 10, 10, 18),
    );
    final unpaid = ReportFilterApplier.apply(
      filter: const ReportFilter(
        period: ReportPeriod.today,
        paymentState: PaymentState.unpaid,
      ),
      sales: [oldSale.copyWith(createdAt: DateTime(2026, 10, 10))],
      purchases: const [],
      expenses: const [],
      payments: [laterPayment],
      now: DateTime(2026, 10, 10, 18),
    );

    expect(partial.sales, hasLength(1));
    expect(unpaid.sales, isEmpty);
  });
}
