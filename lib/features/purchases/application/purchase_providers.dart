import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/purchase.dart';

import 'purchase_service.dart';

/// All purchases, newest first.
final purchasesProvider = FutureProvider<List<Purchase>>((ref) async {
  return ref.watch(purchaseRepositoryProvider).getAll();
});

/// A single purchase by id.
final purchaseByIdProvider = FutureProvider.family<Purchase?, String>((
  ref,
  id,
) {
  return ref.watch(purchaseRepositoryProvider).getById(id);
});
