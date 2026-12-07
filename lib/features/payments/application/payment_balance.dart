import '../../../core/finance/money.dart';
import '../../purchases/domain/purchase.dart';
import '../../sales/domain/sale.dart';
import '../domain/payment.dart';

/// Later customer payments already applied to [sale]. The sale's own `paid`
/// field represents the amount tendered at checkout and is kept separate.
Money paymentsAppliedToSale(Sale sale, Iterable<Payment> payments) => payments
    .where(
      (payment) =>
          payment.partyType == PaymentPartyType.customer &&
          payment.saleId == sale.id,
    )
    .fold(Money.zero, (sum, payment) => sum + payment.amount);

/// Remaining invoice amount after the checkout payment and later payments.
Money outstandingOnSale(Sale sale, Iterable<Payment> payments) {
  if (!sale.status.isEffective) return Money.zero;
  return Money(
    (sale.remaining.units - paymentsAppliedToSale(sale, payments).units).clamp(
      0,
      sale.total.units,
    ),
  );
}

/// Later supplier payments already applied to [purchase].
Money paymentsAppliedToPurchase(
  Purchase purchase,
  Iterable<Payment> payments,
) => payments
    .where(
      (payment) =>
          payment.partyType == PaymentPartyType.supplier &&
          payment.purchaseId == purchase.id,
    )
    .fold(Money.zero, (sum, payment) => sum + payment.amount);

/// Remaining supplier invoice amount after its initial payment and returns.
Money outstandingOnPurchase(Purchase purchase, Iterable<Payment> payments) {
  if (!purchase.status.isEffective) return Money.zero;
  return Money(
    (purchase.remaining.units -
            paymentsAppliedToPurchase(purchase, payments).units)
        .clamp(0, purchase.netTotal.units),
  );
}

/// Current customer balance including later and unallocated payments.
Money customerOutstanding({
  required String customerId,
  required Iterable<Sale> sales,
  required Iterable<Payment> payments,
}) {
  final invoiced = sales
      .where((sale) => sale.customerId == customerId && sale.status.isEffective)
      .fold(Money.zero, (sum, sale) => sum + sale.remaining);
  final received = payments
      .where(
        (payment) =>
            payment.partyType == PaymentPartyType.customer &&
            payment.partyId == customerId,
      )
      .fold(Money.zero, (sum, payment) => sum + payment.amount);
  return invoiced - received;
}

/// Current supplier balance including later and unallocated payments.
Money supplierOutstanding({
  required String supplierId,
  required Iterable<Purchase> purchases,
  required Iterable<Payment> payments,
}) {
  final invoiced = purchases
      .where(
        (purchase) =>
            purchase.supplierId == supplierId && purchase.status.isEffective,
      )
      .fold(Money.zero, (sum, purchase) => sum + purchase.remaining);
  final paid = payments
      .where(
        (payment) =>
            payment.partyType == PaymentPartyType.supplier &&
            payment.partyId == supplierId,
      )
      .fold(Money.zero, (sum, payment) => sum + payment.amount);
  return invoiced - paid;
}
