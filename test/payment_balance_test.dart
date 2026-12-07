import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/payments/application/payment_balance.dart';
import 'package:small_store_manager/features/payments/domain/payment.dart';
import 'package:small_store_manager/features/purchases/domain/purchase.dart';
import 'package:small_store_manager/features/purchases/domain/purchase_item.dart';
import 'package:small_store_manager/features/reports/domain/report_summary.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';

void main() {
  final sale = Sale(
    id: 'sale-1',
    invoiceNumber: 'INV-1',
    customerId: 'customer-1',
    items: const [
      SaleItem(
        productId: 'product-1',
        productName: 'Item',
        quantity: 2,
        unitPrice: Money(100),
        unitCost: Money(30),
      ),
    ],
    createdAt: DateTime(2026, 10, 10),
    paid: const Money(20),
  );
  final customerPayment = Payment(
    id: 'customer-payment-1',
    partyId: 'customer-1',
    partyType: PaymentPartyType.customer,
    saleId: sale.id,
    amount: const Money(30),
    createdAt: DateTime(2026, 10, 10, 12),
  );

  final purchase = Purchase(
    id: 'purchase-1',
    invoiceNumber: 'PUR-1',
    supplierId: 'supplier-1',
    items: const [
      PurchaseItem(
        productId: 'product-1',
        productName: 'Item',
        quantity: 2,
        unitCost: Money(150),
      ),
    ],
    createdAt: DateTime(2026, 10, 10),
    paid: const Money(40),
    returnedAmount: const Money(20),
  );
  final supplierPayment = Payment(
    id: 'supplier-payment-1',
    partyId: 'supplier-1',
    partyType: PaymentPartyType.supplier,
    purchaseId: purchase.id,
    amount: const Money(40),
    createdAt: DateTime(2026, 10, 10, 13),
  );

  test('invoice balance includes later linked payments once', () {
    expect(paymentsAppliedToSale(sale, [customerPayment]), const Money(30));
    expect(outstandingOnSale(sale, [customerPayment]), const Money(150));
    expect(
      customerOutstanding(
        customerId: 'customer-1',
        sales: [sale],
        payments: [customerPayment],
      ),
      const Money(150),
    );
  });

  test('supplier balance includes invoice returns and later payouts', () {
    expect(
      paymentsAppliedToPurchase(purchase, [supplierPayment]),
      const Money(40),
    );
    expect(
      outstandingOnPurchase(purchase, [supplierPayment]),
      const Money(200),
    );
    expect(
      supplierOutstanding(
        supplierId: 'supplier-1',
        purchases: [purchase],
        payments: [supplierPayment],
      ),
      const Money(200),
    );
  });

  test(
    'period collection adds payment rows to initial invoice payment once',
    () {
      final summary = ReportSummary(
        sales: [sale],
        purchases: [purchase],
        expenses: const [],
        lowStock: const [],
        payments: [customerPayment, supplierPayment],
        allPayments: [customerPayment, supplierPayment],
      );

      expect(summary.collected, const Money(50));
      expect(summary.supplierPaid, const Money(80));
      expect(summary.customerRemaining, const Money(150));
      expect(summary.supplierRemaining, const Money(200));
    },
  );
}
