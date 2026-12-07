import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/offline/sync_providers.dart';
import '../data/expense_repository.dart';
import '../domain/expense.dart';

/// Expense repository provider.
final expenseRepositoryProvider = Provider<ExpenseRepository>((ref) {
  ref.watch(syncDataRevisionProvider);
  return ExpenseRepository();
});

/// All expenses, newest first.
final expensesProvider = FutureProvider<List<Expense>>((ref) async {
  return ref.watch(expenseRepositoryProvider).getAll();
});

/// Expenses recorded on the same calendar day as [when].
final expensesOnDayProvider = FutureProvider<List<Expense>>((ref) async {
  final expenses = await ref.watch(expenseRepositoryProvider).getAll();
  final now = DateTime.now();
  return expenses
      .where(
        (Expense e) =>
            e.createdAt.year == now.year &&
            e.createdAt.month == now.month &&
            e.createdAt.day == now.day,
      )
      .toList();
});

/// Bumped after any expense mutation.
final expenseRevisionProvider = NotifierProvider<ExpenseRevisionNotifier, int>(
  ExpenseRevisionNotifier.new,
);

/// A counter signalling that cached expenses have changed.
class ExpenseRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  /// Signals that expenses were written.
  void bump() => state++;
}
