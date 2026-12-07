import 'package:hive/hive.dart';

import '../../../core/finance/money.dart';
import '../../../core/finance/inventory_calculator.dart';
import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';

/// Unit a product's stock is counted in.
///
/// Stored by [ProductUnit.storageValue] index, so entries are only ever
/// appended — reordering would rewrite persisted meaning.
enum ProductUnit {
  piece,
  kilogram,
  gram,
  litre,
  box,
  pack;

  /// Stable index persisted to storage.
  int get storageValue => index;

  /// Parses a persisted index, defaulting to [piece] for unknown values.
  static ProductUnit fromStorage(Object? value) {
    final index = asIntOrNull(value);
    if (index == null || index < 0 || index >= ProductUnit.values.length) {
      return ProductUnit.piece;
    }
    return ProductUnit.values[index];
  }

  /// Arabic label for display.
  String get arabicLabel => switch (this) {
    ProductUnit.piece => 'حبة',
    ProductUnit.kilogram => 'كيلوجرام',
    ProductUnit.gram => 'جرام',
    ProductUnit.litre => 'لتر',
    ProductUnit.box => 'كرتون',
    ProductUnit.pack => 'عبوة',
  };
}

/// An item in the store's catalogue.
///
/// Immutable, with money held as [Money] so arithmetic is exact. Persisted
/// locally and synced with the API, so it carries both a JSON representation
/// and a Hive adapter.
class Product {
  const Product({
    required this.id,
    required this.name,
    this.barcode,
    this.sku,
    this.unit = ProductUnit.piece,
    this.categoryId,
    this.unitCost = Money.zero,
    this.salePrice = Money.zero,
    this.stockQuantity = 0,
    this.reorderLevel = 0,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Stable server identifier. Empty for a not-yet-synced local record.
  final String id;

  /// Display name.
  final String name;

  /// Optional barcode scanned at the point of sale.
  final String? barcode;

  /// Stock keeping unit code, unique within the catalogue.
  final String? sku;

  /// Unit the quantity is counted in.
  final ProductUnit unit;

  /// Identifier of the owning category, when one is assigned.
  final String? categoryId;

  /// Unit cost in Rials; the basis for profit calculations.
  final Money unitCost;

  /// Unit selling price in Rials.
  final Money salePrice;

  /// Units currently on hand.
  final int stockQuantity;

  /// Level at which the item should be reordered.
  final int reorderLevel;

  /// Soft-delete flag; archived items stay for historical reports.
  final bool isActive;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Last modification timestamp.
  final DateTime updatedAt;

  /// Whether stock has reached or fallen below [reorderLevel].
  bool get isLowStock => stockQuantity <= reorderLevel;

  /// Value of the stock on hand for this product.
  Money get stockValue => InventoryCalculator.stockValue(
    quantity: stockQuantity,
    unitCost: unitCost,
  );

  /// Expected profit if all stock on hand is sold at the current price.
  Money get potentialProfit => (salePrice - unitCost) * stockQuantity;

  /// Serialises for the REST API.
  ///
  /// Money is emitted as an integer unit count so no precision is lost.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'barcode': barcode,
    'sku': sku,
    'unit': unit.storageValue,
    'categoryId': categoryId,
    'unitCost': unitCost.toJson(),
    'salePrice': salePrice.toJson(),
    'stockQuantity': stockQuantity,
    'reorderLevel': reorderLevel,
    'isActive': isActive,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// Parses an API payload, tolerating absent optional fields.
  ///
  /// Returns `null` without a usable [id] or [name], since a record with no
  /// identifier cannot be stored or synced.
  static Product? fromJson(Map<String, dynamic> json) {
    final id = asNonEmptyString(json['id']) ?? '';
    final name = asNonEmptyString(json['name']) ?? '';
    if (id.isEmpty || name.isEmpty) return null;

    final now = DateTime.now();
    return Product(
      id: id,
      name: name,
      barcode: asNonEmptyString(json['barcode']),
      sku: asNonEmptyString(json['sku']),
      unit: ProductUnit.fromStorage(json['unit']),
      categoryId: asNonEmptyString(json['categoryId']),
      unitCost: Money.tryParse(json['unitCost']) ?? Money.zero,
      salePrice: Money.tryParse(json['salePrice']) ?? Money.zero,
      stockQuantity: asQuantity(json['stockQuantity']),
      reorderLevel: asQuantity(json['reorderLevel']),
      isActive: asBool(json['isActive'], fallback: true),
      createdAt: asDateTimeOrNull(json['createdAt']) ?? now,
      updatedAt: asDateTimeOrNull(json['updatedAt']) ?? now,
    );
  }

  /// Returns a copy with the given fields replaced.
  Product copyWith({
    String? id,
    String? name,
    String? barcode,
    String? sku,
    ProductUnit? unit,
    String? categoryId,
    Money? unitCost,
    Money? salePrice,
    int? stockQuantity,
    int? reorderLevel,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      barcode: barcode ?? this.barcode,
      sku: sku ?? this.sku,
      unit: unit ?? this.unit,
      categoryId: categoryId ?? this.categoryId,
      unitCost: unitCost ?? this.unitCost,
      salePrice: salePrice ?? this.salePrice,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      reorderLevel: reorderLevel ?? this.reorderLevel,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Product &&
          other.id == id &&
          other.name == name &&
          other.barcode == barcode &&
          other.sku == sku &&
          other.unit == unit &&
          other.categoryId == categoryId &&
          other.unitCost == unitCost &&
          other.salePrice == salePrice &&
          other.stockQuantity == stockQuantity &&
          other.reorderLevel == reorderLevel &&
          other.isActive == isActive &&
          other.createdAt == createdAt &&
          other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    barcode,
    sku,
    unit,
    categoryId,
    unitCost,
    salePrice,
    stockQuantity,
    reorderLevel,
    isActive,
    createdAt,
    updatedAt,
  );

  @override
  String toString() => 'Product($id, $name, stock: $stockQuantity)';
}

/// A group of products, for filtering and reporting.
class Category {
  const Category({required this.id, required this.name, this.isActive = true});

  /// Stable identifier.
  final String id;

  /// Display name.
  final String name;

  /// Soft-delete flag.
  final bool isActive;

  /// Parses an API payload, returning `null` without a usable id or name.
  static Category? fromJson(Map<String, dynamic> json) {
    final id = asNonEmptyString(json['id']) ?? '';
    final name = asNonEmptyString(json['name']) ?? '';
    if (id.isEmpty || name.isEmpty) return null;
    return Category(
      id: id,
      name: name,
      isActive: asBool(json['isActive'], fallback: true),
    );
  }

  /// Serialises for the REST API.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'isActive': isActive,
  };

  /// Returns a copy with the given fields replaced.
  Category copyWith({String? id, String? name, bool? isActive}) => Category(
    id: id ?? this.id,
    name: name ?? this.name,
    isActive: isActive ?? this.isActive,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Category &&
          other.id == id &&
          other.name == name &&
          other.isActive == isActive;

  @override
  int get hashCode => Object.hash(id, name, isActive);

  @override
  String toString() => 'Category($id, $name)';
}

/// Hive adapter for [Category].
class CategoryAdapter extends TypeAdapter<Category> {
  @override
  int get typeId => HiveTypeIds.category;

  @override
  Category read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    return Category(
      id: fields.string(0),
      name: fields.string(1),
      isActive: fields.boolean(2, fallback: true),
    );
  }

  @override
  void write(BinaryWriter writer, Category obj) {
    final fields = HiveFieldWriter(writer, 3);
    fields
      ..string(0, obj.id)
      ..string(1, obj.name)
      ..boolean(2, obj.isActive);
  }
}

/// Hive adapter for [Product].
///
/// Field IDs are part of the on-disk format and are never renumbered; new
/// fields are appended with a default for legacy records.
class ProductAdapter extends TypeAdapter<Product> {
  @override
  int get typeId => HiveTypeIds.product;

  @override
  Product read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    final now = DateTime.now();
    return Product(
      id: fields.string(0),
      name: fields.string(1),
      barcode: fields.stringOrNull(2),
      categoryId: fields.stringOrNull(3),
      unitCost: fields.money(4),
      salePrice: fields.money(5),
      stockQuantity: fields.integer(6),
      reorderLevel: fields.integer(7),
      isActive: fields.boolean(8, fallback: true),
      createdAt: fields.dateTime(9, fallback: now),
      updatedAt: fields.dateTime(10, fallback: now),
      // Fields 11-13 were appended after the first release; older records
      // simply do not contain them and fall back to the defaults above.
      sku: fields.stringOrNull(11),
      unit: ProductUnit.fromStorage(fields.integer(12)),
    );
  }

  @override
  void write(BinaryWriter writer, Product obj) {
    final fields = HiveFieldWriter(writer, 13);
    fields
      ..string(0, obj.id)
      ..string(1, obj.name)
      ..stringOrNull(2, obj.barcode)
      ..stringOrNull(3, obj.categoryId)
      ..money(4, obj.unitCost)
      ..money(5, obj.salePrice)
      ..integer(6, obj.stockQuantity)
      ..integer(7, obj.reorderLevel)
      ..boolean(8, obj.isActive)
      ..dateTime(9, obj.createdAt)
      ..dateTime(10, obj.updatedAt)
      ..stringOrNull(11, obj.sku)
      ..integer(12, obj.unit.storageValue);
  }
}
