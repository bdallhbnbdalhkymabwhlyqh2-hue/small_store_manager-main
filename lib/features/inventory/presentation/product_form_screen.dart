import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/finance/finance_calculator.dart';
import '../../../core/finance/inventory_calculator.dart';
import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/local_id.dart';
import '../application/category_providers.dart';
import '../application/product_providers.dart';
import '../domain/product.dart';

/// Create or edit a product.
///
/// Pass [product] to edit an existing record, or leave it null to create one.
/// Validation rejects negative quantities and prices before any write.
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key, this.product});

  /// Existing product to edit, or `null` to create a new one.
  final Product? product;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _barcode;
  late final TextEditingController _sku;
  late final TextEditingController _cost;
  late final TextEditingController _price;
  late final TextEditingController _stock;
  late final TextEditingController _reorder;

  late ProductUnit _unit;
  String? _categoryId;
  bool _saving = false;

  bool get _isEditing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    _name = TextEditingController(text: product?.name ?? '');
    _barcode = TextEditingController(text: product?.barcode ?? '');
    _sku = TextEditingController(text: product?.sku ?? '');
    _cost = TextEditingController(
      text: product == null ? '' : '${product.unitCost.units}',
    );
    _price = TextEditingController(
      text: product == null ? '' : '${product.salePrice.units}',
    );
    _stock = TextEditingController(
      text: product == null ? '0' : '${product.stockQuantity}',
    );
    _reorder = TextEditingController(
      text: product == null ? '0' : '${product.reorderLevel}',
    );
    _unit = product?.unit ?? ProductUnit.piece;
    _categoryId = product?.categoryId;
  }

  @override
  void dispose() {
    _name.dispose();
    _barcode.dispose();
    _sku.dispose();
    _cost.dispose();
    _price.dispose();
    _stock.dispose();
    _reorder.dispose();
    super.dispose();
  }

  /// Builds the product and persists it.
  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);

    try {
      final now = DateTime.now();
      final existing = widget.product;
      final product = Product(
        id: existing?.id ?? newLocalId('product'),
        name: _name.text.trim(),
        barcode: _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
        categoryId: _categoryId,
        sku: _sku.text.trim().isEmpty ? null : _sku.text.trim(),
        unit: _unit,
        unitCost: Money(int.parse(_cost.text.trim())),
        salePrice: Money(int.parse(_price.text.trim())),
        stockQuantity: int.parse(_stock.text.trim()),
        reorderLevel: int.parse(_reorder.text.trim()),
        isActive: existing?.isActive ?? true,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );

      await ref.read(productRepositoryProvider).save(product);
      ref.read(productRevisionProvider.notifier).bump();
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error, stackTrace) {
      debugPrint('Could not save product: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر حفظ المنتج. بياناتك ما زالت موجودة.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = ref.watch(categoriesProvider);
    final cost = Money.tryParse(_cost.text) ?? Money.zero;
    final price = Money.tryParse(_price.text) ?? Money.zero;

    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'تعديل منتج' : 'منتج جديد')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppTheme.screenPadding),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم المنتج'),
              textInputAction: TextInputAction.next,
              validator: (String? value) =>
                  (value == null || value.trim().isEmpty)
                  ? 'أدخل اسم المنتج'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _barcode,
              decoration: const InputDecoration(labelText: 'الباركود'),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _sku,
              decoration: const InputDecoration(labelText: 'رمز المنتج SKU'),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ProductUnit>(
              initialValue: _unit,
              decoration: const InputDecoration(labelText: 'الوحدة'),
              items: [
                for (final ProductUnit unit in ProductUnit.values)
                  DropdownMenuItem<ProductUnit>(
                    value: unit,
                    child: Text(unit.arabicLabel),
                  ),
              ],
              onChanged: (ProductUnit? value) =>
                  setState(() => _unit = value ?? ProductUnit.piece),
            ),
            const SizedBox(height: 12),
            categories.when(
              loading: () => const LinearProgressIndicator(),
              error: (error, _) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('تعذر تحميل الفئات'),
                subtitle: Text('$error'),
                trailing: IconButton(
                  tooltip: 'إعادة المحاولة',
                  onPressed: () => ref.invalidate(categoriesProvider),
                  icon: const Icon(Icons.refresh),
                ),
              ),
              data: (values) {
                final available = values.where(
                  (category) => category.isActive || category.id == _categoryId,
                );
                final ids = available.map((category) => category.id).toSet();
                return DropdownButtonFormField<String>(
                  key: ValueKey('category-${_categoryId ?? 'none'}'),
                  initialValue: _categoryId != null && ids.contains(_categoryId)
                      ? _categoryId!
                      : '',
                  decoration: const InputDecoration(labelText: 'الفئة'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('بدون فئة')),
                    for (final category in available)
                      DropdownMenuItem(
                        value: category.id,
                        child: Text(
                          category.isActive
                              ? category.name
                              : '${category.name} (مؤرشفة)',
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(
                    () => _categoryId = value == null || value.isEmpty
                        ? null
                        : value,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            _moneyField(_cost, 'سعر الشراء'),
            const SizedBox(height: 12),
            _moneyField(_price, 'سعر البيع'),
            const SizedBox(height: 12),
            _quantityField(_stock, 'الكمية في المخزون'),
            const SizedBox(height: 12),
            _quantityField(_reorder, 'حد إعادة الطلب'),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: const Icon(Icons.calculate_outlined),
                title: const Text('ربح الوحدة'),
                subtitle: Text(MoneyFormatter.format((price - cost).units)),
                trailing: Text(
                  price.isZero
                      ? '—'
                      : '${FinanceCalculator.percentOf(price, price - cost).units}%',
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  /// Money input restricted to non-negative whole Rials.
  Widget _moneyField(TextEditingController controller, String label) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
      ],
      decoration: InputDecoration(labelText: label, suffixText: 'ر.ي'),
      textInputAction: TextInputAction.next,
      onChanged: (_) => setState(() {}),
      validator: (String? value) {
        final amount = Money.tryParse(value ?? '');
        if (amount == null) return 'أدخل مبلغاً صحيحاً';
        if (amount.isNegative) return 'المبلغ لا يمكن أن يكون سالباً';
        return null;
      },
    );
  }

  /// Quantity input restricted to non-negative whole numbers.
  Widget _quantityField(TextEditingController controller, String label) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
      ],
      decoration: InputDecoration(labelText: label),
      textInputAction: TextInputAction.next,
      validator: (String? value) {
        final quantity = int.tryParse((value ?? '').trim());
        if (quantity == null) return 'أدخل كمية صحيحة';
        if (quantity > QuantityGuard.maxQuantity) return 'الكمية كبيرة جداً';
        return null;
      },
    );
  }
}
