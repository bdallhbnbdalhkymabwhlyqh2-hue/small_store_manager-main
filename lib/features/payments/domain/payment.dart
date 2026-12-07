import 'package:hive/hive.dart';

import '../../../core/finance/money.dart';
import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';

/// Which side of the ledger a payment settles.
enum PaymentPartyType {
  customer,
  supplier;

  /// Stable index persisted to storage.
  int get storageValue => index;

  /// Arabic display label for user interfaces.
  String get arabicLabel {
    switch (this) {
      case PaymentPartyType.customer:
        return 'عميل';
      case PaymentPartyType.supplier:
        return 'مورد';
    }
  }

  /// Parses a persisted index, defaulting to [customer] for unknown values.
  static PaymentPartyType fromStorage(Object? value) {
    final index = asIntOrNull(value);
    if (index == null || index < 0 || index >= PaymentPartyType.values.length) {
      return PaymentPartyType.customer;
    }
    return PaymentPartyType.values[index];
  }
}

/// How a payment was tendered.
enum PaymentMethod {
  cash,
  bankTransfer,
  mobileWallet,
  other;

  /// Stable index persisted to storage.
  int get storageValue => index;

  /// Arabic display label for user interfaces.
  String get arabicLabel {
    switch (this) {
      case PaymentMethod.cash:
        return 'نقداً';
      case PaymentMethod.bankTransfer:
        return 'تحويل بنكي';
      case PaymentMethod.mobileWallet:
        return 'محفظة إلكترونية';
      case PaymentMethod.other:
        return 'أخرى';
    }
  }

  /// Parses a persisted index, defaulting to [cash] for unknown values.
  static PaymentMethod fromStorage(Object? value) {
    final index = asIntOrNull(value);
    if (index == null || index < 0 || index >= PaymentMethod.values.length) {
      return PaymentMethod.cash;
    }
    return PaymentMethod.values[index];
  }
}

/// A payment received from a customer or made to a supplier.
///
/// [amount] is always positive; direction is conveyed by [partyType], so a
/// payment can never be mistaken for a negative amount.
class Payment {
  const Payment({
    required this.id,
    required this.amount,
    required this.partyId,
    required this.createdAt,
    this.partyType = PaymentPartyType.customer,
    this.method = PaymentMethod.cash,
    this.saleId,
    this.purchaseId,
    this.notes,
  });

  /// Stable server identifier.
  final String id;

  /// Amount tendered, in whole Rials; always positive.
  final Money amount;

  /// Customer or supplier this payment belongs to.
  final String partyId;

  /// Which side of the ledger this payment settles.
  final PaymentPartyType partyType;

  /// How the money was tendered.
  final PaymentMethod method;

  /// Related sale invoice, when paying off a specific sale.
  final String? saleId;

  /// Related purchase invoice, when paying off a specific purchase.
  final String? purchaseId;

  /// Free-form notes.
  final String? notes;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Whether this payment reduces a customer's debt.
  bool get isFromCustomer => partyType == PaymentPartyType.customer;

  /// Serialises for the REST API.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'amount': amount.toJson(),
    'partyId': partyId,
    'partyType': partyType.storageValue,
    'method': method.storageValue,
    'saleId': saleId,
    'purchaseId': purchaseId,
    'notes': notes,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  /// Parses an API payload.
  ///
  /// A negative amount is stored as its absolute value, because direction
  /// belongs to [partyType] rather than the sign.
  static Payment? fromJson(Map<String, dynamic> json) {
    final id = asNonEmptyString(json['id']) ?? '';
    if (id.isEmpty) return null;

    final partyId = asNonEmptyString(json['partyId']) ?? '';
    if (partyId.isEmpty) return null;

    final parsed = Money.tryParse(json['amount']) ?? Money.zero;
    return Payment(
      id: id,
      amount: parsed.absolute,
      partyId: partyId,
      partyType: PaymentPartyType.fromStorage(json['partyType']),
      method: PaymentMethod.fromStorage(json['method']),
      saleId: asNonEmptyString(json['saleId']),
      purchaseId: asNonEmptyString(json['purchaseId']),
      notes: asNonEmptyString(json['notes']),
      createdAt: asDateTimeOrNull(json['createdAt']) ?? DateTime.now(),
    );
  }

  /// Returns a copy with the given fields replaced.
  Payment copyWith({
    String? id,
    Money? amount,
    String? partyId,
    PaymentPartyType? partyType,
    PaymentMethod? method,
    String? saleId,
    String? purchaseId,
    String? notes,
    DateTime? createdAt,
  }) {
    return Payment(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      partyId: partyId ?? this.partyId,
      partyType: partyType ?? this.partyType,
      method: method ?? this.method,
      saleId: saleId ?? this.saleId,
      purchaseId: purchaseId ?? this.purchaseId,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Payment &&
          other.id == id &&
          other.amount == amount &&
          other.partyId == partyId &&
          other.partyType == partyType &&
          other.method == method &&
          other.saleId == saleId &&
          other.purchaseId == purchaseId &&
          other.notes == notes &&
          other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    amount,
    partyId,
    partyType,
    method,
    saleId,
    purchaseId,
    notes,
    createdAt,
  );

  @override
  String toString() => 'Payment($id, ${partyType.name}, $amount)';
}

/// Hive adapter for [Payment].
class PaymentAdapter extends TypeAdapter<Payment> {
  @override
  int get typeId => HiveTypeIds.payment;

  @override
  Payment read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    final amount = fields.money(1);
    return Payment(
      id: fields.string(0),
      // Absolute value on read, so an older record with a negative sign still
      // loads as a valid payment.
      amount: amount.absolute,
      partyId: fields.string(2),
      partyType: PaymentPartyType.fromStorage(fields.integer(3)),
      method: PaymentMethod.fromStorage(fields.integer(4)),
      saleId: fields.stringOrNull(5),
      purchaseId: fields.stringOrNull(6),
      notes: fields.stringOrNull(7),
      createdAt: fields.dateTime(8),
    );
  }

  @override
  void write(BinaryWriter writer, Payment obj) {
    final fields = HiveFieldWriter(writer, 9);
    fields
      ..string(0, obj.id)
      ..money(1, obj.amount)
      ..string(2, obj.partyId)
      ..integer(3, obj.partyType.storageValue)
      ..integer(4, obj.method.storageValue)
      ..stringOrNull(5, obj.saleId)
      ..stringOrNull(6, obj.purchaseId)
      ..stringOrNull(7, obj.notes)
      ..dateTime(8, obj.createdAt);
  }
}
