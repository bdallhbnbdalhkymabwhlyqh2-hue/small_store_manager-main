import 'package:hive/hive.dart';

import '../../../core/finance/finance_calculator.dart';
import '../../../core/finance/money.dart';
import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';

/// One line on a sale invoice.
///
/// Unit price and cost are **snapshots** taken at the time of sale, not
/// references to the current product. This keeps historical profit correct even
/// after the product's price changes.
class SaleItem {
  const SaleItem({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    this.serverItemId,
    this.unitCost = Money.zero,
    this.discount = Money.zero,
    this.discountIsPercentage = false,
  });

  /// Identifier of the sold product.
  final String productId;

  /// Product name at the time of sale.
  final String productName;

  /// Units sold; never negative.
  final int quantity;

  /// Stable server row ID needed to submit a branch-scoped return.
  /// Locally created lines receive it after the first successful sync.
  final int? serverItemId;

  /// Selling price per unit at the time of sale.
  final Money unitPrice;

  /// Cost per unit at the time of sale, used for profit reporting.
  final Money unitCost;

  /// Line discount, as an amount or a percentage of the subtotal.
  final Money discount;

  /// Whether [discount] is a percentage rather than a fixed amount.
  final bool discountIsPercentage;

  /// Line total before discount.
  Money get subtotal =>
      FinanceCalculator.lineSubtotal(unitPrice: unitPrice, quantity: quantity);

  /// Discount actually applied, clamped so it cannot exceed the subtotal.
  Money get appliedDiscount => FinanceCalculator.discountAmount(
    subtotal: subtotal,
    discount: discount,
    isPercentage: discountIsPercentage,
  );

  /// Line total after discount.
  Money get total => subtotal - appliedDiscount;

  /// Cost of goods for this line.
  Money get cost =>
      FinanceCalculator.lineSubtotal(unitPrice: unitCost, quantity: quantity);

  /// Gross profit for this line.
  Money get profit => total - cost;

  /// Serialises for the REST API.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'productId': productId,
    'productName': productName,
    'quantity': quantity,
    'serverItemId': serverItemId,
    'unitPrice': unitPrice.toJson(),
    'unitCost': unitCost.toJson(),
    'discount': discount.toJson(),
    'discountIsPercentage': discountIsPercentage,
    'subtotal': subtotal.toJson(),
    'total': total.toJson(),
  };

  /// Parses an API payload, defaulting a missing quantity to zero.
  static SaleItem? fromJson(Map<String, dynamic> json) {
    final productId = asNonEmptyString(json['productId']) ?? '';
    if (productId.isEmpty) return null;

    return SaleItem(
      productId: productId,
      productName: asNonEmptyString(json['productName']) ?? '',
      quantity: asQuantity(json['quantity']),
      serverItemId: asIntOrNull(json['serverItemId']),
      unitPrice: Money.tryParse(json['unitPrice']) ?? Money.zero,
      unitCost: Money.tryParse(json['unitCost']) ?? Money.zero,
      discount: Money.tryParse(json['discount']) ?? Money.zero,
      discountIsPercentage: asBool(json['discountIsPercentage']),
    );
  }

  /// Returns a copy with the given fields replaced.
  SaleItem copyWith({
    String? productId,
    String? productName,
    int? quantity,
    int? serverItemId,
    Money? unitPrice,
    Money? unitCost,
    Money? discount,
    bool? discountIsPercentage,
  }) {
    return SaleItem(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      serverItemId: serverItemId ?? this.serverItemId,
      unitPrice: unitPrice ?? this.unitPrice,
      unitCost: unitCost ?? this.unitCost,
      discount: discount ?? this.discount,
      discountIsPercentage: discountIsPercentage ?? this.discountIsPercentage,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SaleItem &&
          other.productId == productId &&
          other.productName == productName &&
          other.quantity == quantity &&
          other.serverItemId == serverItemId &&
          other.unitPrice == unitPrice &&
          other.unitCost == unitCost &&
          other.discount == discount &&
          other.discountIsPercentage == discountIsPercentage;

  @override
  int get hashCode => Object.hash(
    productId,
    productName,
    quantity,
    serverItemId,
    unitPrice,
    unitCost,
    discount,
    discountIsPercentage,
  );

  @override
  String toString() => 'SaleItem($productName x$quantity, total: $total)';
}

/// Hive adapter for [SaleItem].
///
/// Sale items are stored as plain maps inside the parent [Sale]'s list, so this
/// adapter is registered for standalone use and direct lookups only.
class SaleItemAdapter extends TypeAdapter<SaleItem> {
  @override
  int get typeId => HiveTypeIds.saleItem;

  @override
  SaleItem read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    return SaleItem(
      productId: fields.string(0),
      productName: fields.string(1),
      quantity: fields.integer(2),
      serverItemId: fields.integer(7, fallback: -1) < 0
          ? null
          : fields.integer(7),
      unitPrice: fields.money(3),
      unitCost: fields.money(4),
      discount: fields.money(5),
      discountIsPercentage: fields.boolean(6),
    );
  }

  @override
  void write(BinaryWriter writer, SaleItem obj) {
    final fields = HiveFieldWriter(writer, 8);
    fields
      ..string(0, obj.productId)
      ..string(1, obj.productName)
      ..integer(2, obj.quantity)
      ..money(3, obj.unitPrice)
      ..money(4, obj.unitCost)
      ..money(5, obj.discount)
      ..boolean(6, obj.discountIsPercentage)
      ..integer(7, obj.serverItemId ?? -1);
  }
}
