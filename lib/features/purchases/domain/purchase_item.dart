import 'package:hive/hive.dart';

import '../../../core/finance/finance_calculator.dart';
import '../../../core/finance/money.dart';
import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';

/// One line on a purchase invoice.
///
/// Unit cost is a snapshot taken at purchase time, so later price changes do
/// not rewrite history.
class PurchaseItem {
  const PurchaseItem({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitCost,
    this.serverItemId,
    this.discount = Money.zero,
    this.discountIsPercentage = false,
    this.financialDataAvailable = true,
  });

  /// Identifier of the purchased product.
  final String productId;

  /// Product name at the time of purchase.
  final String productName;

  /// Units purchased; never negative.
  final int quantity;

  /// Stable server row ID required to submit a supplier return.
  final int? serverItemId;

  /// Cost per unit at the time of purchase.
  final Money unitCost;

  /// Line discount, as an amount or percentage.
  final Money discount;

  /// Whether [discount] is a percentage.
  final bool discountIsPercentage;

  /// Whether required quantity and unit-cost fields existed in the source.
  ///
  /// Legacy payloads may omit either value. Their zero fallback is retained
  /// for compatibility, but presentation must not treat it as verified data.
  final bool financialDataAvailable;

  /// Whether the saved line can safely participate in invoice calculations.
  bool get hasUsableFinancialData =>
      financialDataAvailable && quantity > 0 && !unitCost.isNegative;

  /// Line total before discount.
  Money get subtotal =>
      FinanceCalculator.lineSubtotal(unitPrice: unitCost, quantity: quantity);

  /// Discount actually applied, clamped to the subtotal.
  Money get appliedDiscount => FinanceCalculator.discountAmount(
    subtotal: subtotal,
    discount: discount,
    isPercentage: discountIsPercentage,
  );

  /// Line total after discount.
  Money get total => subtotal - appliedDiscount;

  /// Serialises for the REST API.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'productId': productId,
    'productName': productName,
    'quantity': quantity,
    'serverItemId': serverItemId,
    'unitCost': unitCost.toJson(),
    'discount': discount.toJson(),
    'discountIsPercentage': discountIsPercentage,
    'subtotal': subtotal.toJson(),
    'total': total.toJson(),
  };

  /// Parses an API payload, defaulting a missing quantity to zero.
  static PurchaseItem? fromJson(Map<String, dynamic> json) {
    final productId = asNonEmptyString(json['productId']) ?? '';
    if (productId.isEmpty) return null;

    final parsedQuantity = asIntOrNull(json['quantity']);
    final parsedUnitCost = Money.tryParse(json['unitCost']);
    return PurchaseItem(
      productId: productId,
      productName: asNonEmptyString(json['productName']) ?? '',
      quantity: asQuantity(json['quantity']),
      serverItemId: asIntOrNull(json['serverItemId']),
      unitCost: parsedUnitCost ?? Money.zero,
      discount: Money.tryParse(json['discount']) ?? Money.zero,
      discountIsPercentage: asBool(json['discountIsPercentage']),
      financialDataAvailable:
          parsedQuantity != null &&
          parsedQuantity > 0 &&
          parsedUnitCost != null &&
          !parsedUnitCost.isNegative,
    );
  }

  /// Returns a copy with the given fields replaced.
  PurchaseItem copyWith({
    String? productId,
    String? productName,
    int? quantity,
    int? serverItemId,
    Money? unitCost,
    Money? discount,
    bool? discountIsPercentage,
    bool? financialDataAvailable,
  }) {
    return PurchaseItem(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      serverItemId: serverItemId ?? this.serverItemId,
      unitCost: unitCost ?? this.unitCost,
      discount: discount ?? this.discount,
      discountIsPercentage: discountIsPercentage ?? this.discountIsPercentage,
      financialDataAvailable:
          financialDataAvailable ?? this.financialDataAvailable,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PurchaseItem &&
          other.productId == productId &&
          other.productName == productName &&
          other.quantity == quantity &&
          other.serverItemId == serverItemId &&
          other.unitCost == unitCost &&
          other.discount == discount &&
          other.discountIsPercentage == discountIsPercentage &&
          other.financialDataAvailable == financialDataAvailable;

  @override
  int get hashCode => Object.hash(
    productId,
    productName,
    quantity,
    serverItemId,
    unitCost,
    discount,
    discountIsPercentage,
    financialDataAvailable,
  );

  @override
  String toString() => hasUsableFinancialData
      ? 'PurchaseItem($productName x$quantity, $total)'
      : 'PurchaseItem($productName, incomplete financial data)';
}

/// Hive adapter for [PurchaseItem].
class PurchaseItemAdapter extends TypeAdapter<PurchaseItem> {
  @override
  int get typeId => HiveTypeIds.purchaseItem;

  @override
  PurchaseItem read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    return PurchaseItem(
      productId: fields.string(0),
      productName: fields.string(1),
      quantity: fields.integer(2),
      serverItemId: fields.integer(7, fallback: -1) < 0
          ? null
          : fields.integer(7),
      unitCost: fields.money(3),
      discount: fields.money(4),
      discountIsPercentage: fields.boolean(5),
      financialDataAvailable: fields.boolean(6, fallback: true),
    );
  }

  @override
  void write(BinaryWriter writer, PurchaseItem obj) {
    final fields = HiveFieldWriter(writer, 8);
    fields
      ..string(0, obj.productId)
      ..string(1, obj.productName)
      ..integer(2, obj.quantity)
      ..money(3, obj.unitCost)
      ..money(4, obj.discount)
      ..boolean(5, obj.discountIsPercentage)
      ..boolean(6, obj.hasUsableFinancialData);
    fields.integer(7, obj.serverItemId ?? -1);
  }
}
