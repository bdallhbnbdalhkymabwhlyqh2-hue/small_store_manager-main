import 'package:hive/hive.dart';

import '../../../core/finance/money.dart';
import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';
import '../../../core/utils/yemeni_phone.dart';

/// A customer account.
///
/// [balance] is derived from the customer's sales and payments rather than
/// stored authoritatively, but is cached here for fast list rendering. Always
/// recompute it from source records before relying on it for a decision.
class Customer {
  const Customer({
    required this.id,
    required this.name,
    this.phone,
    this.address,
    this.notes,
    this.balance = Money.zero,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Stable server identifier.
  final String id;

  /// Display name.
  final String name;

  /// Normalised Yemeni phone, or `null` when not supplied.
  final String? phone;

  /// Optional postal or street address.
  final String? address;

  /// Free-form notes.
  final String? notes;

  /// Cached outstanding debt owed by this customer.
  final Money balance;

  /// Soft-delete flag.
  final bool isActive;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Last modification timestamp.
  final DateTime updatedAt;

  /// Whether this customer currently owes the business money.
  bool get hasDebt => balance.isPositive;

  /// Serialises for the REST API.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'phone': phone,
    'address': address,
    'notes': notes,
    'balance': balance.toJson(),
    'isActive': isActive,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// Parses an API payload.
  ///
  /// The phone is normalised through [YemeniPhone]; an unparseable number is
  /// dropped rather than stored in a non-canonical form.
  static Customer? fromJson(Map<String, dynamic> json) {
    final id = asNonEmptyString(json['id']) ?? '';
    final name = asNonEmptyString(json['name']) ?? '';
    if (id.isEmpty || name.isEmpty) return null;

    final now = DateTime.now();
    return Customer(
      id: id,
      name: name,
      phone: YemeniPhone.normalize(json['phone']?.toString() ?? ''),
      address: asNonEmptyString(json['address']),
      notes: asNonEmptyString(json['notes']),
      balance: Money.tryParse(json['balance']) ?? Money.zero,
      isActive: asBool(json['isActive'], fallback: true),
      createdAt: asDateTimeOrNull(json['createdAt']) ?? now,
      updatedAt: asDateTimeOrNull(json['updatedAt']) ?? now,
    );
  }

  /// Returns a copy with the given fields replaced.
  Customer copyWith({
    String? id,
    String? name,
    String? phone,
    String? address,
    String? notes,
    Money? balance,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Customer(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      notes: notes ?? this.notes,
      balance: balance ?? this.balance,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Customer &&
          other.id == id &&
          other.name == name &&
          other.phone == phone &&
          other.address == address &&
          other.notes == notes &&
          other.balance == balance &&
          other.isActive == isActive &&
          other.createdAt == createdAt &&
          other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    phone,
    address,
    notes,
    balance,
    isActive,
    createdAt,
    updatedAt,
  );

  @override
  String toString() => 'Customer($id, $name, balance: $balance)';
}

/// Hive adapter for [Customer].
class CustomerAdapter extends TypeAdapter<Customer> {
  @override
  int get typeId => HiveTypeIds.customer;

  @override
  Customer read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    final now = DateTime.now();
    return Customer(
      id: fields.string(0),
      name: fields.string(1),
      phone: fields.stringOrNull(2),
      address: fields.stringOrNull(3),
      notes: fields.stringOrNull(4),
      balance: fields.money(5),
      isActive: fields.boolean(6, fallback: true),
      createdAt: fields.dateTime(7, fallback: now),
      updatedAt: fields.dateTime(8, fallback: now),
    );
  }

  @override
  void write(BinaryWriter writer, Customer obj) {
    final fields = HiveFieldWriter(writer, 9);
    fields
      ..string(0, obj.id)
      ..string(1, obj.name)
      ..stringOrNull(2, obj.phone)
      ..stringOrNull(3, obj.address)
      ..stringOrNull(4, obj.notes)
      ..money(5, obj.balance)
      ..boolean(6, obj.isActive)
      ..dateTime(7, obj.createdAt)
      ..dateTime(8, obj.updatedAt);
  }
}
