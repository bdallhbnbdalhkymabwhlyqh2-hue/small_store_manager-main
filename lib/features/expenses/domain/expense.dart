import 'package:hive/hive.dart';

import '../../../core/finance/money.dart';
import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';

/// Common categories for an operating expense.
///
/// Stored by [ExpenseCategory.storageValue] index, so entries are only ever
/// appended — reordering would rewrite persisted meaning.
enum ExpenseCategory {
  rent,
  utilities,
  salaries,
  transport,
  maintenance,
  marketing,
  other;

  /// Stable index persisted to storage.
  int get storageValue => index;

  /// Arabic display label for user interfaces.
  String get arabicLabel {
    switch (this) {
      case ExpenseCategory.rent:
        return 'إيجار';
      case ExpenseCategory.utilities:
        return 'فواتير ومرافق';
      case ExpenseCategory.salaries:
        return 'رواتب';
      case ExpenseCategory.transport:
        return 'نقل ومواصلات';
      case ExpenseCategory.maintenance:
        return 'صيانة';
      case ExpenseCategory.marketing:
        return 'تسويق';
      case ExpenseCategory.other:
        return 'أخرى';
    }
  }

  /// Parses a persisted index, defaulting to [other] for unknown values.
  static ExpenseCategory fromStorage(Object? value) {
    final index = asIntOrNull(value);
    if (index == null || index < 0 || index >= ExpenseCategory.values.length) {
      return ExpenseCategory.other;
    }
    return ExpenseCategory.values[index];
  }
}

/// A single operating expense.
///
/// [amount] is a [Money], so it can never be negative through this API: use
/// [Expense.fromJson], which clamps a negative server value to zero.
class Expense {
  const Expense({
    required this.id,
    required this.amount,
    required this.createdAt,
    this.category = ExpenseCategory.other,
    this.description,
    this.supplierId,
    this.notes,
  });

  /// Stable server identifier.
  final String id;

  /// Amount spent, in whole Rials.
  final Money amount;

  /// Expense category.
  final ExpenseCategory category;

  /// Short description of what the money was spent on.
  final String? description;

  /// Related supplier, when the expense was paid to one.
  final String? supplierId;

  /// Free-form notes.
  final String? notes;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Serialises for the REST API.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'amount': amount.toJson(),
    'category': category.storageValue,
    'description': description,
    'supplierId': supplierId,
    'notes': notes,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  /// Parses an API payload.
  ///
  /// A negative amount from the server is clamped to zero, since an expense is
  /// by definition an outgoing amount.
  static Expense? fromJson(Map<String, dynamic> json) {
    final id = asNonEmptyString(json['id']) ?? '';
    if (id.isEmpty) return null;

    final parsed = Money.tryParse(json['amount']) ?? Money.zero;
    return Expense(
      id: id,
      amount: parsed.isNegative ? Money.zero : parsed,
      category: ExpenseCategory.fromStorage(json['category']),
      description: asNonEmptyString(json['description']),
      supplierId: asNonEmptyString(json['supplierId']),
      notes: asNonEmptyString(json['notes']),
      createdAt: asDateTimeOrNull(json['createdAt']) ?? DateTime.now(),
    );
  }

  /// Returns a copy with the given fields replaced.
  Expense copyWith({
    String? id,
    Money? amount,
    ExpenseCategory? category,
    String? description,
    String? supplierId,
    String? notes,
    DateTime? createdAt,
  }) {
    return Expense(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      category: category ?? this.category,
      description: description ?? this.description,
      supplierId: supplierId ?? this.supplierId,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Expense &&
          other.id == id &&
          other.amount == amount &&
          other.category == category &&
          other.description == description &&
          other.supplierId == supplierId &&
          other.notes == notes &&
          other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    amount,
    category,
    description,
    supplierId,
    notes,
    createdAt,
  );

  @override
  String toString() => 'Expense($id, $category, $amount)';
}

/// Hive adapter for [Expense].
class ExpenseAdapter extends TypeAdapter<Expense> {
  @override
  int get typeId => HiveTypeIds.expense;

  @override
  Expense read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    // Clamp on read too, so a record written before a validation rule existed
    // cannot reintroduce a negative expense.
    final amount = fields.money(2);
    return Expense(
      id: fields.string(0),
      amount: amount.isNegative ? Money.zero : amount,
      category: ExpenseCategory.fromStorage(fields.integer(1)),
      description: fields.stringOrNull(3),
      supplierId: fields.stringOrNull(4),
      notes: fields.stringOrNull(5),
      createdAt: fields.dateTime(6),
    );
  }

  @override
  void write(BinaryWriter writer, Expense obj) {
    final fields = HiveFieldWriter(writer, 7);
    fields
      ..string(0, obj.id)
      ..integer(1, obj.category.storageValue)
      ..money(2, obj.amount)
      ..stringOrNull(3, obj.description)
      ..stringOrNull(4, obj.supplierId)
      ..stringOrNull(5, obj.notes)
      ..dateTime(6, obj.createdAt);
  }
}
