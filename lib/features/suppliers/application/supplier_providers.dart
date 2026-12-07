import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/finance/money.dart';
import '../../../core/offline/sync_providers.dart';
import '../../payments/application/payment_providers.dart';
import '../../payments/application/payment_balance.dart';
import '../../payments/domain/payment.dart';
import '../../purchases/application/purchase_service.dart';
import '../../purchases/domain/purchase.dart';

import '../data/supplier_repository.dart';
import '../domain/supplier.dart';

/// Supplier repository provider.
final supplierRepositoryProvider = Provider<SupplierRepository>((ref) {
  ref.watch(syncDataRevisionProvider);
  return SupplierRepository();
});

/// Bumped after any supplier mutation.
final supplierRevisionProvider =
    NotifierProvider<SupplierRevisionNotifier, int>(
      SupplierRevisionNotifier.new,
    );

/// A counter signalling that cached suppliers have changed.
class SupplierRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  /// Signals that suppliers were written.
  void bump() => state++;
}

/// All suppliers, optionally filtered by a search term.
final suppliersProvider = FutureProvider.family<List<Supplier>, String>((
  ref,
  search,
) async {
  ref.watch(supplierRevisionProvider);
  final suppliers = await ref.watch(supplierRepositoryProvider).getAll();
  return SupplierRepository.search(suppliers, search);
});

/// A single supplier by id.
final supplierByIdProvider = FutureProvider.family<Supplier?, String>((
  ref,
  id,
) async {
  ref.watch(supplierRevisionProvider);
  return ref.watch(supplierRepositoryProvider).getById(id);
});

/// Suppliers the business still owes money to.
final suppliersWithBalanceProvider = FutureProvider<List<Supplier>>((
  ref,
) async {
  ref.watch(supplierRevisionProvider);
  final suppliers = await ref.watch(supplierRepositoryProvider).getAll();
  final owing =
      suppliers
          .where((Supplier s) => s.isActive && s.hasOutstandingBalance)
          .toList()
        ..sort((Supplier a, Supplier b) => b.balance.compareTo(a.balance));
  return owing;
});

/// Authoritative amount still owed, per supplier id.
///
/// Derived from purchase invoices minus payments made, using
/// [FinanceCalculator.supplierBalance] so the list matches the purchase and
/// payment records rather than a cached field that can drift.
final supplierBalancesProvider = FutureProvider<Map<String, Money>>((
  ref,
) async {
  final purchases = await ref.watch(purchaseRepositoryProvider).getAll();
  final payments = await ref.watch(paymentRepositoryProvider).getAll();

  final purchasesBySupplier = <String, List<Purchase>>{};
  for (final purchase in purchases) {
    final id = purchase.supplierId;
    if (id == null) continue;
    purchasesBySupplier.putIfAbsent(id, () => <Purchase>[]).add(purchase);
  }
  final paymentsBySupplier = <String, List<Payment>>{};
  for (final payment in payments) {
    if (payment.partyType != PaymentPartyType.supplier) continue;
    paymentsBySupplier
        .putIfAbsent(payment.partyId, () => <Payment>[])
        .add(payment);
  }

  final ids = <String>{...purchasesBySupplier.keys, ...paymentsBySupplier.keys};
  return <String, Money>{
    for (final id in ids)
      id: supplierOutstanding(
        supplierId: id,
        purchases: purchasesBySupplier[id] ?? const <Purchase>[],
        payments: paymentsBySupplier[id] ?? const <Payment>[],
      ),
  };
});
