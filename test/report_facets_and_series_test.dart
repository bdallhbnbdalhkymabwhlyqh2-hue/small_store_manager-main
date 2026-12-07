import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/expenses/domain/expense.dart';
import 'package:small_store_manager/features/payments/domain/payment.dart';
import 'package:small_store_manager/features/purchases/domain/purchase.dart';
import 'package:small_store_manager/features/purchases/domain/purchase_item.dart';
import 'package:small_store_manager/features/reports/application/filtered_report_data.dart';
import 'package:small_store_manager/features/reports/domain/report_filter.dart';
import 'package:small_store_manager/features/reports/domain/report_series.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';

Sale _sale({
  required String id,
  required String customerId,
  required List<SaleItem> items,
}) => Sale(
  id: id,
  invoiceNumber: 'INV-$id',
  customerId: customerId,
  items: items,
  createdAt: DateTime(2026, 10, 10, 12),
);

Purchase _purchase({
  required String id,
  required String supplierId,
  required List<PurchaseItem> items,
}) => Purchase(
  id: id,
  invoiceNumber: 'PUR-$id',
  supplierId: supplierId,
  items: items,
  createdAt: DateTime(2026, 10, 10, 12),
);

void main() {
  final now = DateTime(2026, 10, 10, 16);
  final sale = _sale(
    id: 's1',
    customerId: 'c1',
    items: const [
      SaleItem(
        productId: 'p1',
        productName: 'صنف أول',
        quantity: 2,
        unitPrice: Money(100),
      ),
      SaleItem(
        productId: 'p2',
        productName: 'صنف ثان',
        quantity: 1,
        unitPrice: Money(200),
      ),
    ],
  );
  final otherCustomerSale = _sale(
    id: 's2',
    customerId: 'c2',
    items: const [
      SaleItem(
        productId: 'p1',
        productName: 'صنف أول',
        quantity: 1,
        unitPrice: Money(100),
      ),
    ],
  );
  final purchase = _purchase(
    id: 'b1',
    supplierId: 'v1',
    items: const [
      PurchaseItem(
        productId: 'p1',
        productName: 'صنف أول',
        quantity: 2,
        unitCost: Money(60),
      ),
    ],
  );

  test('product and category facets use AND matching on invoice lines', () {
    const filter = ReportFilter(productId: 'p1', categoryId: 'cat1');
    expect(
      filter.matchesSale(
        sale,
        now,
        categoryByProductId: const {'p1': 'cat1', 'p2': 'cat2'},
      ),
      isTrue,
    );
    expect(
      filter.matchesSale(
        sale,
        now,
        categoryByProductId: const {'p1': 'cat2', 'p2': 'cat1'},
      ),
      isFalse,
    );
    expect(
      filter.matchesPurchase(
        purchase,
        now,
        categoryByProductId: const {'p1': 'cat1'},
      ),
      isTrue,
    );
  });

  test(
    'combined customer, supplier, product, category and date filters narrow data',
    () {
      final payment = Payment(
        id: 'pay1',
        amount: const Money(100),
        partyId: 'c1',
        partyType: PaymentPartyType.customer,
        method: PaymentMethod.bankTransfer,
        saleId: sale.id,
        createdAt: DateTime(2026, 10, 10, 13),
      );
      final data = ReportFilterApplier.apply(
        filter: const ReportFilter(
          period: ReportPeriod.last7Days,
          customerId: 'c1',
          supplierId: 'v1',
          productId: 'p1',
          categoryId: 'cat1',
        ),
        sales: [sale, otherCustomerSale],
        purchases: [purchase],
        expenses: [
          Expense(
            id: 'e1',
            amount: const Money(25),
            supplierId: 'v1',
            createdAt: DateTime(2026, 10, 10),
          ),
          Expense(
            id: 'e2',
            amount: const Money(40),
            supplierId: 'v2',
            createdAt: DateTime(2026, 10, 10),
          ),
        ],
        payments: [payment],
        categoryByProductId: const {'p1': 'cat1', 'p2': 'cat2'},
        now: now,
      );
      expect(data.sales.map((item) => item.id), ['s1']);
      expect(data.purchases.map((item) => item.id), ['b1']);
      expect(data.expenses.map((item) => item.id), ['e1']);
      expect(data.payments.map((item) => item.id), ['pay1']);
    },
  );

  test('all facets can be removed and reset returns to defaults', () {
    final selected = ReportFilter(
      period: ReportPeriod.custom,
      startDate: DateTime(2026, 10, 1),
      endDate: DateTime(2026, 10, 10),
      type: ReportType.sales,
      saleStatus: SaleStatus.completed,
      purchaseStatus: PurchaseStatus.received,
      paymentState: PaymentState.partial,
      customerId: 'c1',
      supplierId: 'v1',
      productId: 'p1',
      categoryId: 'cat1',
    );
    final reset = selected.copyWith(
      period: ReportPeriod.today,
      type: ReportType.overview,
      clearStartDate: true,
      clearEndDate: true,
      clearSaleStatus: true,
      clearPurchaseStatus: true,
      clearPaymentState: true,
      clearCustomer: true,
      clearSupplier: true,
      clearProduct: true,
      clearCategory: true,
    );
    expect(reset, ReportFilter.defaults);
  });

  test('daily range fills zero days and groups long ranges by month', () {
    final sparse = ReportSeries.salesByDay([
      sale.copyWith(createdAt: DateTime(2026, 10, 1)),
      sale.copyWith(createdAt: DateTime(2026, 10, 3)),
    ]);
    final filled = ReportSeries.completeRange(
      sparse,
      start: DateTime(2026, 10, 1),
      end: DateTime(2026, 10, 3),
    );
    expect(filled.map((point) => point.date.day), [1, 2, 3]);
    expect(filled[1].amount, Money.zero);

    final year = ReportSeries.completeRange(
      sparse,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 12, 31),
    );
    expect(year, hasLength(12));
    expect(year.first.date, DateTime(2026, 1));
    expect(year.last.date, DateTime(2026, 12));
  });

  test(
    'expense series are date-sorted and customer payments group by method',
    () {
      final expenses = ReportSeries.expensesByDay([
        Expense(
          id: 'later',
          amount: const Money(20),
          createdAt: DateTime(2026, 10, 2),
        ),
        Expense(
          id: 'early',
          amount: const Money(30),
          createdAt: DateTime(2026, 10, 1),
        ),
      ]);
      expect(expenses.map((point) => point.date.day), [1, 2]);

      final methods = ReportSeries.customerPaymentsByMethod([
        Payment(
          id: 'cash',
          amount: const Money(100),
          partyId: 'c1',
          method: PaymentMethod.cash,
          createdAt: now,
        ),
        Payment(
          id: 'transfer',
          amount: const Money(75),
          partyId: 'c1',
          method: PaymentMethod.bankTransfer,
          createdAt: now,
        ),
        Payment(
          id: 'supplier',
          amount: const Money(500),
          partyId: 'v1',
          partyType: PaymentPartyType.supplier,
          method: PaymentMethod.cash,
          createdAt: now,
        ),
      ]);
      expect(methods.map((item) => item.amount.units), [100, 75]);
      expect(methods.map((item) => item.count), [1, 1]);
    },
  );

  test(
    'product revenue includes proportionally allocated invoice discount',
    () {
      final discounted = sale.copyWith(
        discount: const Money(30),
        items: const [
          SaleItem(
            productId: 'p1',
            productName: 'صنف أول',
            quantity: 2,
            unitPrice: Money(100),
          ),
          SaleItem(
            productId: 'p2',
            productName: 'صنف ثان',
            quantity: 1,
            unitPrice: Money(100),
          ),
        ],
      );
      final totals = ReportSeries.bestSellingProducts([discounted]);
      expect(totals.map((item) => item.amount.units), [180, 90]);
      expect(totals.fold(0, (sum, item) => sum + item.amount.units), 270);
      expect(
        ReportSeries.bestSellingProducts([
          discounted,
        ], productId: 'p1').single.amount,
        const Money(180),
      );
    },
  );
}
