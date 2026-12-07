import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_badge.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../application/category_providers.dart';
import '../application/product_providers.dart';
import '../data/product_repository.dart';
import '../domain/product.dart';

/// Product list with search, filtering and sorting.
class ProductListScreen extends ConsumerStatefulWidget {
  const ProductListScreen({super.key});

  @override
  ConsumerState<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends ConsumerState<ProductListScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsProvider);
    final query = ref.watch(productQueryProvider);
    final categories = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('المنتجات'),
        actions: [
          IconButton(
            tooltip: 'إدارة الفئات',
            icon: const Icon(Icons.category_outlined),
            onPressed: () => context.push('/categories'),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'تحديث',
            onPressed: () => ref.read(productRevisionProvider.notifier).bump(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/products/add'),
        icon: const Icon(Icons.add),
        label: const Text('منتج جديد'),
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
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'ابحث بالاسم أو الباركود أو الرمز',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: query.search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح البحث',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(productQueryProvider.notifier)
                              .set(query.copyWith(search: ''));
                        },
                      ),
              ),
              onChanged: (String value) => ref
                  .read(productQueryProvider.notifier)
                  .set(query.copyWith(search: value)),
            ),
          ),
          _FilterBar(query: query),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.screenPadding,
            ),
            child: categories.when(
              loading: () => const LinearProgressIndicator(),
              error: (error, _) => Row(
                children: [
                  const Expanded(child: Text('تعذر تحميل فئات المنتجات')),
                  IconButton(
                    tooltip: 'إعادة المحاولة',
                    onPressed: () => ref.invalidate(categoriesProvider),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              data: (items) => DropdownButtonFormField<String>(
                initialValue:
                    items.any(
                      (item) => item.id == query.categoryId && item.isActive,
                    )
                    ? query.categoryId!
                    : '',
                decoration: const InputDecoration(
                  labelText: 'تصفية حسب الفئة',
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('كل الفئات')),
                  for (final category in items.where((item) => item.isActive))
                    DropdownMenuItem(
                      value: category.id,
                      child: Text(category.name),
                    ),
                ],
                onChanged: (value) => ref
                    .read(productQueryProvider.notifier)
                    .set(
                      query.copyWith(
                        categoryId: value,
                        clearCategory: value == null || value.isEmpty,
                      ),
                    ),
              ),
            ),
          ),
          Expanded(
            child: products.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) => ErrorState(
                message: '$error',
                onRetry: () => ref.invalidate(productsProvider),
              ),
              data: (List<Product> items) {
                if (items.isEmpty) {
                  final hasFilters =
                      query.search.isNotEmpty ||
                      query.filter != ProductFilter.active ||
                      query.categoryId != null;
                  return EmptyState(
                    title: hasFilters ? 'لا توجد نتائج' : 'ابدأ بإضافة منتجاتك',
                    message: hasFilters
                        ? 'غيّر البحث أو أعد ضبط عوامل التصفية.'
                        : 'ستظهر المنتجات هنا لتسهيل متابعة الأسعار والمخزون.',
                    icon: hasFilters
                        ? Icons.search_off
                        : Icons.inventory_2_outlined,
                    action: hasFilters
                        ? TextButton(
                            onPressed: () {
                              _searchController.clear();
                              ref
                                  .read(productQueryProvider.notifier)
                                  .set(const ProductQuery());
                            },
                            child: const Text('إعادة ضبط البحث والتصفية'),
                          )
                        : FilledButton.icon(
                            onPressed: () => context.push('/products/add'),
                            icon: const Icon(Icons.add),
                            label: const Text('إضافة منتج'),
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
                  itemCount: items.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int index) =>
                      _ProductTile(product: items[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Filter and sort controls.
class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.query});

  final ProductQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.screenPadding,
        vertical: 4,
      ),
      child: Row(
        children: [
          for (final MapEntry<ProductFilter, String> entry
              in const <ProductFilter, String>{
                ProductFilter.active: 'النشطة',
                ProductFilter.lowStock: 'قارب على النفاد',
                ProductFilter.outOfStock: 'نفد',
                ProductFilter.archived: 'المؤرشفة',
                ProductFilter.all: 'الكل',
              }.entries) ...[
            ChoiceChip(
              label: Text(entry.value),
              selected: query.filter == entry.key,
              onSelected: (_) => ref
                  .read(productQueryProvider.notifier)
                  .set(query.copyWith(filter: entry.key)),
            ),
            const SizedBox(width: 8),
          ],
          PopupMenuButton<ProductSort>(
            tooltip: 'ترتيب',
            initialValue: query.sort,
            onSelected: (ProductSort value) => ref
                .read(productQueryProvider.notifier)
                .set(query.copyWith(sort: value)),
            itemBuilder: (BuildContext context) =>
                const <PopupMenuEntry<ProductSort>>[
                  PopupMenuItem(value: ProductSort.name, child: Text('الاسم')),
                  PopupMenuItem(
                    value: ProductSort.stockAscending,
                    child: Text('الأقل مخزوناً'),
                  ),
                  PopupMenuItem(
                    value: ProductSort.stockDescending,
                    child: Text('الأكثر مخزوناً'),
                  ),
                  PopupMenuItem(
                    value: ProductSort.priceDescending,
                    child: Text('الأعلى سعراً'),
                  ),
                  PopupMenuItem(
                    value: ProductSort.priceAscending,
                    child: Text('الأقل سعراً'),
                  ),
                  PopupMenuItem(
                    value: ProductSort.newest,
                    child: Text('الأحدث'),
                  ),
                ],
            child: const Chip(
              avatar: Icon(Icons.sort, size: 18),
              label: Text('ترتيب'),
            ),
          ),
        ],
      ),
    );
  }
}

/// One product row.
class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);
    final outOfStock = product.stockQuantity <= 0;
    final stockColor = outOfStock
        ? semantic.outOfStock
        : product.isLowStock
        ? semantic.lowStock
        : semantic.success;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minVerticalPadding: 12,
        onTap: () => context.push('/products/${product.id}'),
        leading: CircleAvatar(
          backgroundColor: outOfStock
              ? semantic.errorContainer
              : product.isLowStock
              ? semantic.warningContainer
              : semantic.successContainer,
          foregroundColor: stockColor,
          child: Text(product.name.characters.first),
        ),
        title: Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(
              [
                'المخزون ${product.stockQuantity} ${product.unit.arabicLabel}',
                if (product.barcode != null) 'باركود ${product.barcode}',
                if (product.sku != null) 'رمز ${product.sku}',
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            StatusBadge(
              label: outOfStock
                  ? 'نفد المخزون'
                  : product.isLowStock
                  ? 'مخزون منخفض'
                  : 'متوفر',
              icon: outOfStock
                  ? Icons.remove_shopping_cart_outlined
                  : product.isLowStock
                  ? Icons.warning_amber_rounded
                  : Icons.check_circle_outline,
              tone: outOfStock
                  ? StatusTone.error
                  : product.isLowStock
                  ? StatusTone.warning
                  : StatusTone.success,
            ),
          ],
        ),
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              MoneyFormatter.format(product.salePrice.units),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (product.isLowStock)
              Text(
                'حد التنبيه ${product.reorderLevel}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
