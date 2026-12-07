import 'package:hive/hive.dart';

import '../../../core/finance/finance_calculator.dart';
import '../../../core/finance/money.dart';
import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';
import '../../../core/utils/local_id.dart';
import 'sale_item.dart';

/// Lifecycle of a sale invoice.
enum SaleStatus {
  /// Recorded but not yet finalised.
  draft,

  /// Finalised and counted toward stock and reports.
  completed,

  /// Cancelled; excluded from stock and reports.
  cancelled;

  /// Stable index persisted to storage.
  int get storageValue => index;

  /// Parses a persisted index, defaulting to [draft] for unknown values.
  static SaleStatus fromStorage(Object? value) {
    final index = asIntOrNull(value);
    if (index == null || index < 0 || index >= SaleStatus.values.length) {
      return SaleStatus.draft;
    }
    return SaleStatus.values[index];
  }

  /// Whether this sale affects inventory and reports.
  bool get isEffective => this == SaleStatus.completed;
}

/// A customer sale invoice.
///
/// Monetary totals are **derived** from [items] via [FinanceCalculator] rather
/// than stored as authoritative fields, so a stored invoice can never disagree
/// with its own line items.
class Sale {
  const Sale({
    required this.id,
    required this.invoiceNumber,
    required this.items,
    required this.createdAt,
    this.customerId,
    this.customerName,
    this.discount = Money.zero,
    this.discountIsPercentage = false,
    this.paid = Money.zero,
    this.status = SaleStatus.completed,
    this.notes,
  });

  /// Stable server identifier.
  final String id;

  /// Human-facing invoice number.
  final String invoiceNumber;

  /// Human-readable invoice reference, including a safe legacy fallback.
  ///
  /// Old releases stored UUID-shaped values in `invoiceNumber`. Compact those
  /// for display without changing the persisted value or internal [id]. This
  /// mirrors [Purchase.displayInvoiceNumber] so sale and purchase receipts read
  /// consistently.
  String get displayInvoiceNumber {
    final value = invoiceNumber.trim();
    final oldReference = RegExp(
      r'^INV-([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$',
    ).firstMatch(value);
    if (oldReference != null) {
      return compactUuidReference('INV', oldReference.group(1)!);
    }
    if (value.isNotEmpty) return value;

    final idUuid = RegExp(
      r'^(?:sale-)?([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$',
    ).firstMatch(id);
    if (idUuid != null) return compactUuidReference('INV', idUuid.group(1)!);
    return 'INV-${id.isEmpty ? 'UNKNOWN' : id}';
  }

  /// Identifier of the customer, or `null` for a walk-in sale.
  final String? customerId;

  /// Customer name at the time of sale.
  final String? customerName;

  /// Lines on this invoice.
  final List<SaleItem> items;

  /// Invoice-level discount applied after line discounts.
  final Money discount;

  /// Whether [discount] is a percentage.
  final bool discountIsPercentage;

  /// Amount already paid towards this invoice.
  final Money paid;

  /// Lifecycle state.
  final SaleStatus status;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Free-form notes.
  final String? notes;

  /// Sum of every line subtotal, before any discount.
  Money get subtotal =>
      items.fold(Money.zero, (Money sum, SaleItem item) => sum + item.subtotal);

  /// Invoice-level discount actually applied, clamped to the subtotal.
  Money get appliedDiscount => FinanceCalculator.discountAmount(
    subtotal: subtotal,
    discount: discount,
    isPercentage: discountIsPercentage,
  );

  /// Invoice total after line and invoice discounts.
  Money get total {
    final afterLineDiscounts = items.fold(
      Money.zero,
      (Money sum, SaleItem item) => sum + item.total,
    );
    return FinanceCalculator.total(
      subtotal: afterLineDiscounts,
      discount: discount,
      isPercentage: discountIsPercentage,
    );
  }

  /// Amount still owed on this invoice.
  Money get remaining => FinanceCalculator.remaining(total: total, paid: paid);

  /// Whether this invoice is fully paid.
  bool get isSettled => remaining.isZero;

  /// Cost of goods sold across all lines.
  Money get costOfGoods =>
      items.fold(Money.zero, (Money sum, SaleItem item) => sum + item.cost);

  /// Gross profit for this invoice.
  Money get profit => total - costOfGoods;

  /// Total units across all lines.
  int get totalQuantity =>
      items.fold(0, (int sum, SaleItem item) => sum + item.quantity);

  /// Returns a copy with the given fields replaced.
  Sale copyWith({
    String? id,
    String? invoiceNumber,
    String? customerId,
    String? customerName,
    List<SaleItem>? items,
    Money? discount,
    bool? discountIsPercentage,
    Money? paid,
    SaleStatus? status,
    DateTime? createdAt,
    String? notes,
  }) {
    return Sale(
      id: id ?? this.id,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      items: items ?? this.items,
      discount: discount ?? this.discount,
      discountIsPercentage: discountIsPercentage ?? this.discountIsPercentage,
      paid: paid ?? this.paid,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      notes: notes ?? this.notes,
    );
  }

  /// Parses an API payload for a sale invoice.
  static Sale? fromJson(Map<String, dynamic> json) {
    final id = asNonEmptyString(json['id']) ?? '';
    if (id.isEmpty) return null;

    final rawItems = json['items'];
    final items = <SaleItem>[];
    if (rawItems is List) {
      for (final entry in rawItems) {
        if (entry is Map<String, dynamic>) {
          final item = SaleItem.fromJson(entry);
          if (item != null) items.add(item);
        }
      }
    }

    return Sale(
      id: id,
      invoiceNumber: asNonEmptyString(json['invoiceNumber']) ?? '',
      customerId: asNonEmptyString(json['customerId']),
      customerName: asNonEmptyString(json['customerName']),
      items: items,
      discount: Money.tryParse(json['discount']) ?? Money.zero,
      discountIsPercentage: asBool(json['discountIsPercentage']),
      paid: Money.tryParse(json['paid']) ?? Money.zero,
      status: SaleStatus.fromStorage(json['status']),
      createdAt: asDateTimeOrNull(json['createdAt']) ?? DateTime.now(),
      notes: asNonEmptyString(json['notes']),
    );
  }

  /// Serialises for the REST API.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'invoiceNumber': invoiceNumber,
    'customerId': customerId,
    'customerName': customerName,
    'items': items.map((SaleItem item) => item.toJson()).toList(),
    'discount': discount.toJson(),
    'discountIsPercentage': discountIsPercentage,
    'paid': paid.toJson(),
    'status': status.storageValue,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'notes': notes,
    'subtotal': subtotal.toJson(),
    'total': total.toJson(),
    'remaining': remaining.toJson(),
  };
}

/// Hive adapter for [Sale].
///
/// Line items are stored as plain maps rather than nested objects, so a
/// malformed line cannot make the whole invoice unreadable.
class SaleAdapter extends TypeAdapter<Sale> {
  @override
  int get typeId => HiveTypeIds.sale;

  @override
  Sale read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    return Sale(
      id: fields.string(0),
      invoiceNumber: fields.string(1),
      customerId: fields.stringOrNull(2),
      customerName: fields.stringOrNull(3),
      items: _decodeItems(fields.rawList(4)),
      discount: fields.money(5),
      discountIsPercentage: fields.boolean(6),
      paid: fields.money(7),
      status: SaleStatus.fromStorage(fields.integer(8)),
      createdAt: fields.dateTime(9),
      notes: fields.stringOrNull(10),
    );
  }

  @override
  void write(BinaryWriter writer, Sale obj) {
    final fields = HiveFieldWriter(writer, 11);
    fields
      ..string(0, obj.id)
      ..string(1, obj.invoiceNumber)
      ..stringOrNull(2, obj.customerId)
      ..stringOrNull(3, obj.customerName)
      ..list(4, _encodeItems(obj.items))
      ..money(5, obj.discount)
      ..boolean(6, obj.discountIsPercentage)
      ..money(7, obj.paid)
      ..integer(8, obj.status.storageValue)
      ..dateTime(9, obj.createdAt)
      ..stringOrNull(10, obj.notes);
  }

  static List<Map<dynamic, dynamic>> _encodeItems(List<SaleItem> items) {
    return items
        .map(
          (SaleItem item) => <dynamic, dynamic>{
            'productId': item.productId,
            'productName': item.productName,
            'quantity': item.quantity,
            'serverItemId': item.serverItemId,
            'unitPrice': item.unitPrice.units,
            'unitCost': item.unitCost.units,
            'discount': item.discount.units,
            'discountIsPercentage': item.discountIsPercentage,
          },
        )
        .toList();
  }

  static List<SaleItem> _decodeItems(List<dynamic> raw) {
    final items = <SaleItem>[];
    for (final entry in raw) {
      if (entry is Map) {
        final item = SaleItem(
          productId: entry['productId']?.toString() ?? '',
          productName: entry['productName']?.toString() ?? '',
          quantity: asIntOrNull(entry['quantity']) ?? 0,
          serverItemId: asIntOrNull(entry['serverItemId']),
          unitPrice: Money(asInt(entry['unitPrice'])),
          unitCost: Money(asInt(entry['unitCost'])),
          discount: Money(asInt(entry['discount'])),
          discountIsPercentage: asBool(entry['discountIsPercentage']),
        );
        items.add(item);
      }
    }
    return items;
  }
}
