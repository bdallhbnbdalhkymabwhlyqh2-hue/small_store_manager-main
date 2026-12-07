import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/inventory_calculator.dart'
    show CalculationException;
import '../../../core/finance/money.dart';
import '../../../core/offline/pending_operation.dart';
import '../domain/expense.dart';

/// Read and write access to operating expenses.
class ExpenseRepository {
  ExpenseRepository()
    : _source = HiveDataSource<Expense>(
        boxName: 'expenses',
        collection: 'expenses',
        decode: _decode,
      );

  final HiveDataSource<Expense> _source;

  static Expense? _decode(Object? raw) => raw is Expense ? raw : null;

  /// All cached expenses, newest first.
  Future<List<Expense>> getAll() async {
    final expenses = await _source.getAll();
    expenses.sort((Expense a, Expense b) => b.createdAt.compareTo(a.createdAt));
    return expenses;
  }

  /// The expense with [id], or `null`.
  Future<Expense?> getById(String id) => _source.getById(id);

  /// Records [expense] and queues it for sync.
  Future<void> save(Expense expense) async {
    await _source.putAndEnqueue(
      id: expense.id,
      value: expense,
      operations: <PendingWrite>[
        PendingWrite(
          entity: 'expenses',
          entityId: expense.id,
          type: PendingOperationType.update,
          payload: expense.toJson(),
        ),
      ],
    );
  }

  /// Removes [id].
  Future<void> delete(String id) async {
    await _source.deleteAndEnqueue(
      id: id,
      operation: PendingWrite(
        entity: 'expenses',
        entityId: id,
        type: PendingOperationType.delete,
        payload: <String, dynamic>{'id': id},
      ),
    );
  }

  /// Total of [amounts]; rejects a negative entry.
  static Money total(Iterable<Money> amounts) {
    var sum = Money.zero;
    for (final amount in amounts) {
      if (amount.isNegative) {
        throw const CalculationException('المصروف لا يمكن أن يكون سالباً');
      }
      sum += amount;
    }
    return sum;
  }

  /// Total spent per category, for the reports screen.
  static Map<ExpenseCategory, Money> totalsByCategory(List<Expense> expenses) {
    final totals = <ExpenseCategory, Money>{};
    for (final expense in expenses) {
      totals[expense.category] =
          (totals[expense.category] ?? Money.zero) + expense.amount;
    }
    return totals;
  }
}
