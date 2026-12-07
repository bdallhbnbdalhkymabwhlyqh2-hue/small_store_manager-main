import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/finance/money.dart';
import '../../../core/offline/sync_providers.dart';
import '../../payments/application/payment_providers.dart';
import '../../payments/domain/payment.dart';
import '../../sales/application/sale_providers.dart';
import '../../sales/domain/sale.dart';
import '../data/customer_repository.dart';
import '../domain/customer.dart';

/// Customer repository provider.
final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  ref.watch(syncDataRevisionProvider);
  return CustomerRepository();
});

/// A single transaction on a customer's account.
@immutable
class CustomerTransaction {
  const CustomerTransaction({
    required this.date,
    required this.description,
    required this.debit,
    required this.credit,
  });

  /// When the transaction happened.
  final DateTime date;

  /// What produced the entry, e.g. an invoice number.
  final String description;

  /// Amount added to what the customer owes.
  final Money debit;

  /// Amount the customer paid, reducing what they owe.
  final Money credit;

  /// Signed effect on the balance.
  Money get net => debit - credit;
}

/// Builds a running statement for one customer from their invoices and
/// payments, ordered oldest first.
///
/// The closing balance is derived from the entries, so the statement always
/// agrees with the underlying records.
List<CustomerTransaction> buildStatement({
  required List<Sale> sales,
  required List<Payment> payments,
}) {
  final entries = <CustomerTransaction>[];

  for (final sale in sales.where((Sale s) => s.status.isEffective)) {
    entries.add(
      CustomerTransaction(
        date: sale.createdAt,
        description: 'فاتورة ${sale.displayInvoiceNumber}',
        debit: sale.total,
        credit: sale.paid,
      ),
    );
  }

  for (final payment in payments.where(
    (Payment p) => p.partyType == PaymentPartyType.customer,
  )) {
    entries.add(
      CustomerTransaction(
        date: payment.createdAt,
        description: 'دفعة',
        debit: Money.zero,
        credit: payment.amount,
      ),
    );
  }

  entries.sort(
    (CustomerTransaction a, CustomerTransaction b) => a.date.compareTo(b.date),
  );
  return entries;
}

/// Closing debt owed by a customer, from their statement entries.
Money statementBalance(List<CustomerTransaction> statement) {
  return statement.fold(
    Money.zero,
    (Money sum, CustomerTransaction t) => sum + t.net,
  );
}

/// The customer's own transactions.
final customerTransactionsProvider =
    FutureProvider.family<List<CustomerTransaction>, String>((ref, id) async {
      final sales = await ref.watch(saleRepositoryProvider).getAll();
      final payments = await ref.watch(paymentRepositoryProvider).getAll();

      return buildStatement(
        sales: sales.where((Sale s) => s.customerId == id).toList(),
        payments: payments.where((Payment p) => p.partyId == id).toList(),
      );
    });

/// Bumped after any customer mutation.
final customerRevisionProvider =
    NotifierProvider<CustomerRevisionNotifier, int>(
      CustomerRevisionNotifier.new,
    );

/// A counter signalling that cached customers have changed.
class CustomerRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  /// Signals that customers were written.
  void bump() => state++;
}

/// All customers, optionally filtered by a search term.
final customersProvider = FutureProvider.family<List<Customer>, String>((
  ref,
  search,
) async {
  ref.watch(customerRevisionProvider);
  final customers = await ref.watch(customerRepositoryProvider).getAll();
  return CustomerRepository.search(customers, search);
});

/// A single customer by id.
final customerByIdProvider = FutureProvider.family<Customer?, String>((
  ref,
  id,
) async {
  ref.watch(customerRevisionProvider);
  return ref.watch(customerRepositoryProvider).getById(id);
});

/// Customers who currently owe money.
final customersWithDebtProvider = FutureProvider<List<Customer>>((ref) async {
  ref.watch(customerRevisionProvider);
  final customers = await ref.watch(customerRepositoryProvider).getAll();
  final balances = await ref.watch(customerBalancesProvider.future);
  final owing =
      customers
          .map(
            (customer) =>
                customer.copyWith(balance: balances[customer.id] ?? Money.zero),
          )
          .where((customer) => customer.isActive && customer.hasDebt)
          .toList()
        ..sort((Customer a, Customer b) => b.balance.compareTo(a.balance));
  return owing;
});

/// Authoritative outstanding debt per customer id.
///
/// Derived from invoices and payments through [buildStatement] and
/// [statementBalance] - the same logic the statement screen uses - so the list
/// can never show a stale cached balance that disagrees with the detail page.
final customerBalancesProvider = FutureProvider<Map<String, Money>>((
  ref,
) async {
  final sales = await ref.watch(saleRepositoryProvider).getAll();
  final payments = await ref.watch(paymentRepositoryProvider).getAll();

  final salesByCustomer = <String, List<Sale>>{};
  for (final sale in sales) {
    final id = sale.customerId;
    if (id == null) continue;
    salesByCustomer.putIfAbsent(id, () => <Sale>[]).add(sale);
  }
  final paymentsByCustomer = <String, List<Payment>>{};
  for (final payment in payments) {
    if (payment.partyType != PaymentPartyType.customer) continue;
    paymentsByCustomer
        .putIfAbsent(payment.partyId, () => <Payment>[])
        .add(payment);
  }

  final ids = <String>{...salesByCustomer.keys, ...paymentsByCustomer.keys};
  return <String, Money>{
    for (final id in ids)
      id: statementBalance(
        buildStatement(
          sales: salesByCustomer[id] ?? const <Sale>[],
          payments: paymentsByCustomer[id] ?? const <Payment>[],
        ),
      ),
  };
});
