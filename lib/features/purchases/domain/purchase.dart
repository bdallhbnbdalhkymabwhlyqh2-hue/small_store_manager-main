import 'package:hive/hive.dart';

import '../../../core/finance/finance_calculator.dart';
import '../../../core/finance/money.dart';
import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';
import '../../../core/utils/local_id.dart';
import 'purchase_item.dart';

/// Lifecycle of a purchase invoice.
enum PurchaseStatus {
  /// Recorded but not yet received.
  draft,

  /// Goods received; stock has been increased.
  received,

  /// Cancelled; excluded from stock and reports.
  cancelled;

  /// Stable index persisted to storage.
  int get storageValue => index;

  /// Parses a persisted index, defaulting to [draft] for unknown values.
  static PurchaseStatus fromStorage(Object? value) {
    final index = asIntOrNull(value);
    if (index == null || index < 0 || index >= PurchaseStatus.values.length) {
      return PurchaseStatus.draft;
    }
    return PurchaseStatus.values[index];
  }

  /// Whether this purchase affects inventory and reports.
  bool get isEffective => this == PurchaseStatus.received;
}

/// A purchase invoice from a supplier.
///
/// Totals are derived from [items] through [FinanceCalculator], so a stored
/// invoice can never contradict its own lines.
class Purchase {
  const Purchase({
    required this.id,
    required this.invoiceNumber,
    required this.items,
    required this.createdAt,
    this.supplierId,
    this.supplierName,
    this.discount = Money.zero,
    this.discountIsPercentage = false,
    this.paid = Money.zero,
    this.returnedAmount = Money.zero,
    this.status = PurchaseStatus.received,
    this.notes,
  });

  /// Stable server identifier.
  final String id;

  /// Human-facing invoice number.
  final String invoiceNumber;

  /// Human-readable invoice reference, including a safe legacy fallback.
  ///
  /// Old releases stored UUID-shaped values in `invoiceNumber`. Compact those
  /// for display without changing the persisted value or internal [id].
  String get displayInvoiceNumber {
    final value = invoiceNumber.trim();
    final oldReference = RegExp(
      r'^PUR-([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$',
    ).firstMatch(value);
    if (oldReference != null) {
      return compactUuidReference('PUR', oldReference.group(1)!);
    }
    if (value.isNotEmpty) return value;

    final idUuid = RegExp(
      r'^(?:purchase-)?([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$',
    ).firstMatch(id);
    if (idUuid != null) return compactUuidReference('PUR', idUuid.group(1)!);
    return 'PUR-${id.isEmpty ? 'UNKNOWN' : id}';
  }

  /// Identifier of the supplier, or `null`.
  final String? supplierId;

  /// Supplier name at the time of purchase.
  final String? supplierName;

  /// Lines on this invoice.
  final List<PurchaseItem> items;

  /// Invoice-level discount applied after line discounts.
  final Money discount;

  /// Whether [discount] is a percentage.
  final bool discountIsPercentage;

  /// Amount already paid towards this invoice.
  final Money paid;

  /// Cash already refunded by the supplier for returned goods.
  final Money returnedAmount;

  /// Lifecycle state.
  final PurchaseStatus status;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Free-form notes.
  final String? notes;

  /// Whether the saved lines contain valid quantity and unit-cost data.
  bool get hasCompleteFinancialData =>
      items.isNotEmpty &&
      items.every((PurchaseItem item) => item.hasUsableFinancialData);

  /// Sum of every line subtotal, before any discount.
  Money get subtotal => items.fold(
    Money.zero,
    (Money sum, PurchaseItem item) => sum + item.subtotal,
  );

  /// Sum of line totals after each line-level discount.
  Money get subtotalAfterLineDiscounts => items.fold(
    Money.zero,
    (Money sum, PurchaseItem item) => sum + item.total,
  );

  /// Invoice-level discount actually applied after line discounts.
  Money get appliedDiscount => FinanceCalculator.discountAmount(
    subtotal: subtotalAfterLineDiscounts,
    discount: discount,
    isPercentage: discountIsPercentage,
  );

  /// Invoice total after line and invoice discounts.
  Money get total => FinanceCalculator.total(
    subtotal: subtotalAfterLineDiscounts,
    discount: discount,
    isPercentage: discountIsPercentage,
  );

  /// Total cost of goods on this invoice.
  ///
  /// Named separately from [total] because it is the figure that updates
  /// inventory valuation and supplier balances.
  Money get purchaseCost => total;

  /// Invoice value after accepted supplier returns.
  Money get netTotal =>
      Money((total.units - returnedAmount.units).clamp(0, total.units).toInt());

  /// Amount still owed to the supplier for this invoice.
  Money get remaining =>
      FinanceCalculator.remaining(total: netTotal, paid: paid);

  /// Whether this invoice is fully paid.
  bool get isSettled => remaining.isZero;

  /// Total units across all lines.
  int get totalQuantity =>
      items.fold(0, (int sum, PurchaseItem item) => sum + item.quantity);

  /// Returns a copy with the given fields replaced.
  Purchase copyWith({
    String? id,
    String? invoiceNumber,
    String? supplierId,
    String? supplierName,
    List<PurchaseItem>? items,
    Money? discount,
    bool? discountIsPercentage,
    Money? paid,
    Money? returnedAmount,
    PurchaseStatus? status,
    DateTime? createdAt,
    String? notes,
  }) {
    return Purchase(
      id: id ?? this.id,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      items: items ?? this.items,
      discount: discount ?? this.discount,
      discountIsPercentage: discountIsPercentage ?? this.discountIsPercentage,
      paid: paid ?? this.paid,
      returnedAmount: returnedAmount ?? this.returnedAmount,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      notes: notes ?? this.notes,
    );
  }

  /// Parses an API payload, skipping malformed line items.
  static Purchase? fromJson(Map<String, dynamic> json) {
    final id = asNonEmptyString(json['id']) ?? '';
    if (id.isEmpty) return null;

    final rawItems = json['items'];
    final items = <PurchaseItem>[];
    if (rawItems is List) {
      for (final entry in rawItems) {
        if (entry is Map<String, dynamic>) {
          final item = PurchaseItem.fromJson(entry);
          if (item != null) items.add(item);
        }
      }
    }

    return Purchase(
      id: id,
      invoiceNumber: asNonEmptyString(json['invoiceNumber']) ?? '',
      supplierId: asNonEmptyString(json['supplierId']),
      supplierName: asNonEmptyString(json['supplierName']),
      items: items,
      discount: Money.tryParse(json['discount']) ?? Money.zero,
      discountIsPercentage: asBool(json['discountIsPercentage']),
      paid: Money.tryParse(json['paid']) ?? Money.zero,
      returnedAmount: Money.tryParse(json['returnedAmount']) ?? Money.zero,
      status: PurchaseStatus.fromStorage(json['status']),
      createdAt: asDateTimeOrNull(json['createdAt']) ?? DateTime.now(),
      notes: asNonEmptyString(json['notes']),
    );
  }

  /// Serialises for the REST API.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'invoiceNumber': invoiceNumber,
    'supplierId': supplierId,
    'supplierName': supplierName,
    'items': items.map((PurchaseItem item) => item.toJson()).toList(),
    'discount': discount.toJson(),
    'discountIsPercentage': discountIsPercentage,
    'paid': paid.toJson(),
    'returnedAmount': returnedAmount.toJson(),
    'status': status.storageValue,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'notes': notes,
    'subtotal': subtotal.toJson(),
    'total': total.toJson(),
    'remaining': remaining.toJson(),
  };

  @override
  String toString() =>
      'Purchase($invoiceNumber, items: ${items.length}, total: $total)';
}

/// Hive adapter for [Purchase].
///
/// Lines are stored as plain maps so one malformed line cannot make the whole
/// invoice unreadable.
class PurchaseAdapter extends TypeAdapter<Purchase> {
  @override
  int get typeId => HiveTypeIds.purchase;

  @override
  Purchase read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    return Purchase(
      id: fields.string(0),
      invoiceNumber: fields.string(1),
      supplierId: fields.stringOrNull(2),
      supplierName: fields.stringOrNull(3),
      items: _decodeItems(fields.rawList(4)),
      discount: fields.money(5),
      discountIsPercentage: fields.boolean(6),
      paid: fields.money(7),
      status: PurchaseStatus.fromStorage(fields.integer(8)),
      createdAt: fields.dateTime(9),
      notes: fields.stringOrNull(10),
      returnedAmount: fields.money(11),
    );
  }

  @override
  void write(BinaryWriter writer, Purchase obj) {
    final fields = HiveFieldWriter(writer, 12);
    fields
      ..string(0, obj.id)
      ..string(1, obj.invoiceNumber)
      ..stringOrNull(2, obj.supplierId)
      ..stringOrNull(3, obj.supplierName)
      ..list(4, _encodeItems(obj.items))
      ..money(5, obj.discount)
      ..boolean(6, obj.discountIsPercentage)
      ..money(7, obj.paid)
      ..integer(8, obj.status.storageValue)
      ..dateTime(9, obj.createdAt)
      ..stringOrNull(10, obj.notes);
    fields.money(11, obj.returnedAmount);
  }

  static List<Map<dynamic, dynamic>> _encodeItems(List<PurchaseItem> items) {
    return items
        .map(
          (PurchaseItem item) => <dynamic, dynamic>{
            'productId': item.productId,
            'serverItemId': item.serverItemId,
            'productName': item.productName,
            'quantity': item.quantity,
            'unitCost': item.unitCost.units,
            'discount': item.discount.units,
            'discountIsPercentage': item.discountIsPercentage,
            'financialDataAvailable': item.hasUsableFinancialData,
          },
        )
        .toList();
  }

  static List<PurchaseItem> _decodeItems(List<dynamic> raw) {
    final items = <PurchaseItem>[];
    for (final entry in raw) {
      if (entry is Map) {
        final quantity = asIntOrNull(entry['quantity']);
        final unitCost = Money.tryParse(entry['unitCost']);
        items.add(
          PurchaseItem(
            productId: entry['productId']?.toString() ?? '',
            serverItemId: asIntOrNull(entry['serverItemId']),
            productName: entry['productName']?.toString() ?? '',
            quantity: quantity ?? 0,
            unitCost: unitCost ?? Money.zero,
            discount: Money(asInt(entry['discount'])),
            discountIsPercentage: asBool(entry['discountIsPercentage']),
            financialDataAvailable:
                asBool(entry['financialDataAvailable'], fallback: true) &&
                quantity != null &&
                quantity > 0 &&
                unitCost != null &&
                !unitCost.isNegative,
          ),
        );
      }
    }
    return items;
  }
}
