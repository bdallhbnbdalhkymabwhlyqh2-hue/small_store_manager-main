import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/finance/inventory_calculator.dart'
    show CalculationException;
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../application/product_providers.dart';
import '../domain/product.dart';
import 'product_form_screen.dart';

/// Full detail for a single product, with inline stock adjustment.
class ProductDetailScreen extends ConsumerWidget {
  const ProductDetailScreen({super.key, required this.productId});

  /// Identifier of the product to display.
  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final product = ref.watch(productByIdProvider(productId));

    return Scaffold(
      appBar: AppBar(title: const Text('تفاصيل المنتج')),
      body: product.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) =>
            ErrorState(message: '$error'),
        data: (Product? value) {
          if (value == null) {
            return const EmptyState(message: 'المنتج غير موجود');
          }
          return _ProductDetails(product: value);
        },
      ),
      floatingActionButton: product.maybeWhen(
        data: (Product? value) => value == null
            ? null
            : FloatingActionButton.extended(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProductFormScreen(product: value),
                  ),
                ),
                icon: const Icon(Icons.edit),
                label: const Text('تعديل'),
              ),
        orElse: () => null,
      ),
    );
  }
}

/// Read-only view of a product plus a stock adjuster.
class _ProductDetails extends ConsumerStatefulWidget {
  const _ProductDetails({required this.product});

  final Product product;

  @override
  ConsumerState<_ProductDetails> createState() => _ProductDetailsState();
}

class _ProductDetailsState extends ConsumerState<_ProductDetails> {
  final _amountController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  /// Applies a positive or negative stock adjustment.
  Future<void> _adjust(int sign) async {
    final amount = int.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(productRepositoryProvider)
          .adjustStock(widget.product.id, sign * amount);
      ref.read(productRevisionProvider.notifier).bump();
    } on CalculationException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final product = widget.product;

    return ListView(
      padding: const EdgeInsets.all(AppTheme.screenPadding),
      children: [
        Text(product.name, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 16),
        if (product.isLowStock)
          Card(
            color: theme.colorScheme.errorContainer,
            child: const ListTile(
              leading: Icon(Icons.warning_amber),
              title: Text('الكمية عند حد إعادة الطلب'),
            ),
          ),
        Card(
          child: Column(
            children: [
              _row(
                context,
                'المخزون',
                '${product.stockQuantity} ${product.unit.arabicLabel}',
              ),
              const Divider(height: 1),
              _row(
                context,
                'سعر الشراء',
                MoneyFormatter.format(product.unitCost.units),
              ),
              const Divider(height: 1),
              _row(
                context,
                'سعر البيع',
                MoneyFormatter.format(product.salePrice.units),
              ),
              const Divider(height: 1),
              _row(
                context,
                'ربح الوحدة',
                MoneyFormatter.format(
                  (product.salePrice - product.unitCost).units,
                ),
              ),
              const Divider(height: 1),
              _row(
                context,
                'قيمة المخزون',
                MoneyFormatter.format(product.stockValue.units),
              ),
              const Divider(height: 1),
              _row(context, 'حد إعادة الطلب', '${product.reorderLevel}'),
              if (product.barcode != null) ...[
                const Divider(height: 1),
                _row(context, 'الباركود', product.barcode!),
              ],
              if (product.sku != null) ...[
                const Divider(height: 1),
                _row(context, 'الرمز', product.sku!),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text('تعديل المخزون', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'الكمية'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _busy ? null : () => _adjust(-1),
              icon: const Icon(Icons.remove),
              tooltip: 'إنقاص',
            ),
            IconButton.filled(
              onPressed: _busy ? null : () => _adjust(1),
              icon: const Icon(Icons.add),
              tooltip: 'زيادة',
            ),
          ],
        ),
      ],
    );
  }

  Widget _row(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return ListTile(
      title: Text(label, style: theme.textTheme.bodyMedium),
      trailing: Text(value, style: theme.textTheme.titleSmall),
    );
  }
}
