import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_badge.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../../inventory/application/product_providers.dart';
import '../../inventory/domain/product.dart';
import '../application/cart_providers.dart';
import '../domain/cart.dart';
import 'barcode_scanner_screen.dart';
import 'cart_screen.dart';

/// Point of sale: search products, scan barcodes, and check out.
class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Adds a scanned barcode's product to the cart, reporting an unknown code.
  Future<void> _onBarcodeScanned(String code) async {
    final product = await ref
        .read(productRepositoryProvider)
        .findByBarcodeOrSku(code);
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    if (product == null) {
      messenger.showSnackBar(
        SnackBar(content: Text('لا يوجد منتج بالباركود $code')),
      );
      return;
    }
    try {
      ref.read(cartProvider.notifier).addProduct(product);
      messenger.showSnackBar(
        SnackBar(content: Text('تمت إضافة ${product.name}')),
      );
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  /// Adds [product] to the cart, surfacing a stock error if any.
  void _add(Product product) {
    final messenger = ScaffoldMessenger.of(context);
    try {
      ref.read(cartProvider.notifier).addProduct(product);
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final products = ref.watch(allProductsProvider);
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('نقطة البيع'),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_scanner),
            tooltip: 'مسح باركود',
            onPressed: () async {
              final code = await Navigator.of(context).push<String>(
                MaterialPageRoute<String>(
                  builder: (_) => const BarcodeScannerScreen(),
                ),
              );
              if (code != null) await _onBarcodeScanned(code);
            },
          ),
          IconButton(
            icon: const Icon(Icons.shopping_cart_checkout),
            tooltip: 'السلة',
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const CartScreen())),
          ),
        ],
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.screenPadding,
              8,
              AppTheme.screenPadding,
              0,
            ),
            child: SyncStatusBanner(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.screenPadding,
              AppTheme.screenPadding,
              AppTheme.screenPadding,
              8,
            ),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'الإجمالي',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            MoneyFormatter.format(cart.total.units),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.shopping_cart_outlined,
                              size: 18,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${cart.totalQuantity}',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.screenPadding,
            ),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'ابحث عن منتج أو باركود',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح البحث',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: products.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) =>
                  ErrorState(message: '$error'),
              data: (List<Product> all) {
                final term = _searchController.text.trim().toLowerCase();
                final visible = term.isEmpty
                    ? all.where((Product p) => p.isActive).toList()
                    : all
                          .where(
                            (Product p) =>
                                p.isActive &&
                                (p.name.toLowerCase().contains(term) ||
                                    (p.barcode ?? '').toLowerCase().contains(
                                      term,
                                    ) ||
                                    (p.sku ?? '').toLowerCase().contains(term)),
                          )
                          .toList();

                if (visible.isEmpty) {
                  return EmptyState(
                    title: 'لا توجد منتجات مطابقة',
                    message: term.isEmpty
                        ? 'أضف المنتجات أولاً لتبدأ البيع.'
                        : 'تحقق من الاسم أو الباركود، أو امسح البحث.',
                    icon: Icons.point_of_sale_outlined,
                    action: term.isEmpty
                        ? null
                        : TextButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            child: const Text('مسح البحث'),
                          ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppTheme.screenPadding,
                    8,
                    AppTheme.screenPadding,
                    96,
                  ),
                  itemCount: visible.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int index) {
                    final product = visible[index];
                    final inCart = cart.lineFor(product.id);
                    final outOfStock = product.stockQuantity <= 0;
                    final stockTone = outOfStock
                        ? semantic.outOfStock
                        : product.isLowStock
                        ? semantic.lowStock
                        : semantic.success;

                    return Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        onTap: outOfStock ? null : () => _add(product),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: outOfStock
                                    ? semantic.errorContainer
                                    : product.isLowStock
                                    ? semantic.warningContainer
                                    : semantic.successContainer,
                                child: Text(
                                  product.name.characters.first,
                                  style: TextStyle(
                                    color: stockTone,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      product.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      MoneyFormatter.format(
                                        product.salePrice.units,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: theme.colorScheme.primary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        StatusBadge(
                                          label: outOfStock
                                              ? 'نفد المخزون'
                                              : product.isLowStock
                                              ? 'مخزون منخفض'
                                              : 'متوفر',
                                          icon: outOfStock
                                              ? Icons
                                                    .remove_shopping_cart_outlined
                                              : product.isLowStock
                                              ? Icons.warning_amber_rounded
                                              : Icons.check_circle_outline,
                                          tone: outOfStock
                                              ? StatusTone.error
                                              : product.isLowStock
                                              ? StatusTone.warning
                                              : StatusTone.success,
                                        ),
                                        Text(
                                          '${product.stockQuantity} ${product.unit.arabicLabel}',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(color: stockTone),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              inCart == null
                                  ? FilledButton.icon(
                                      onPressed: outOfStock
                                          ? null
                                          : () => _add(product),
                                      icon: Icon(
                                        outOfStock
                                            ? Icons
                                                  .remove_shopping_cart_outlined
                                            : Icons.add,
                                      ),
                                      label: Text(outOfStock ? 'نفد' : 'أضف'),
                                    )
                                  : DecoratedBox(
                                      decoration: BoxDecoration(
                                        color:
                                            theme.colorScheme.primaryContainer,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        child: Text(
                                          '×${inCart.quantity}',
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onPrimaryContainer,
                                              ),
                                        ),
                                      ),
                                    ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: CartSummaryBar(cart: cart),
    );
  }
}

/// Sticky bar showing the cart total, with a checkout action.
class CartSummaryBar extends ConsumerWidget {
  const CartSummaryBar({super.key, required this.cart});

  /// Current basket state.
  final CartState cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        padding: const EdgeInsets.all(AppTheme.screenPadding),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${cart.totalQuantity} قطعة',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    MoneyFormatter.format(cart.total.units),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (cart.isCredit)
                    Text(
                      'المتبقي: '
                      '${MoneyFormatter.format(cart.remaining.units)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppSemanticColors.of(context).debt,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: cart.isEmpty
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CartScreen(),
                      ),
                    ),
              icon: const Icon(Icons.point_of_sale),
              label: const Text('إتمام البيع'),
            ),
          ],
        ),
      ),
    );
  }
}
