import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../payments/application/payment_providers.dart';
import '../../payments/domain/payment.dart';

/// Cached payments used for the report's payment-method breakdown.
///
/// The repository is Hive-backed, so this remains available offline and does
/// not trigger a separate remote query.
final reportPaymentsProvider = FutureProvider<List<Payment>>((ref) async {
  return ref.watch(paymentRepositoryProvider).getAll();
});
