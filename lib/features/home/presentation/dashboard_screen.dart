import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/status_badge.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../../customers/application/customer_providers.dart';
import '../../customers/domain/customer.dart';
import '../../expenses/application/expense_providers.dart';
import '../../expenses/domain/expense.dart';
import '../../inventory/application/product_providers.dart';
import '../../inventory/domain/product.dart';
import '../../purchases/application/purchase_service.dart';
import '../../purchases/data/purchase_repository.dart';
import '../../purchases/domain/purchase.dart';
import '../../sales/application/sale_providers.dart';
import '../../sales/data/sale_repository.dart';
import '../../sales/domain/sale.dart';

/// Today's trading summary, attention items, and recent activity.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salesRepository = ref.watch(saleRepositoryProvider);
    final purchasesRepository = ref.watch(purchaseRepositoryProvider);
    final expenses = ref.watch(expensesOnDayProvider);
    final lowStock = ref.watch(lowStockProductsProvider);
    final owing = ref.watch(customersWithDebtProvider);
    final today = DateTime.now();
    final todaySales = salesRepository.salesOnDay(today);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('لوحة التحكم')),
      body: ListView(
        padding: const EdgeInsets.all(AppTheme.screenPadding),
        children: [
          const SyncStatusBanner(),
          const SizedBox(height: AppTheme.space24),
          SectionHeader(
            title: 'ملخص اليوم',
            subtitle: '${today.day}/${today.month}/${today.year}',
          ),
          FutureBuilder<List<Sale>>(
            future: todaySales,
            builder:
                (BuildContext context, AsyncSnapshot<List<Sale>> snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const _MetricState(label: 'جارٍ تحميل المبيعات');
                  }
                  if (snapshot.hasError) {
                    return const _MetricState(label: 'تعذر تحميل المبيعات');
                  }
                  final items = snapshot.data ?? const <Sale>[];
                  return _SalesHero(sales: items);
                },
          ),
          const SizedBox(height: AppTheme.space8),
          FutureBuilder<List<Purchase>>(
            future: purchasesRepository.purchasesOnDay(today),
            builder:
                (BuildContext context, AsyncSnapshot<List<Purchase>> snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const _MetricState(label: 'جارٍ تحميل المشتريات');
                  }
                  if (snapshot.hasError) {
                    return const _MetricState(label: 'تعذر تحميل المشتريات');
                  }
                  final items = snapshot.data ?? const <Purchase>[];
                  return _MoneyCard(
                    title: 'مشتريات اليوم',
                    amount: PurchaseRepository.totalSpend(items),
                    icon: Icons.shopping_bag_outlined,
                  );
                },
          ),
          const SizedBox(height: AppTheme.space8),
          expenses.when(
            loading: () => const _MetricState(label: 'جارٍ تحميل المصروفات'),
            error: (Object error, StackTrace stack) =>
                const _MetricState(label: 'تعذر تحميل المصروفات'),
            data: (List<Expense> items) {
              var total = Money.zero;
              for (final expense in items) {
                total += expense.amount;
              }
              return _MoneyCard(
                title: 'مصروفات اليوم',
                amount: total,
                icon: Icons.receipt_long_outlined,
              );
            },
          ),
          const SizedBox(height: AppTheme.space24),
          SectionHeader(title: 'يحتاج انتباهك'),
          lowStock.when(
            loading: () => const _MetricState(label: 'جارٍ تحميل المخزون'),
            error: (Object error, StackTrace stack) => _MetricState(
              label: 'تعذر تحميل المخزون',
              onRetry: () => ref.invalidate(lowStockProductsProvider),
            ),
            data: (List<Product> items) => _AttentionTile(
              icon: items.isEmpty
                  ? Icons.inventory_2_outlined
                  : Icons.warning_amber_rounded,
              title: items.isEmpty ? 'المخزون جيد' : 'منتجات منخفضة المخزون',
              detail: items.isEmpty
                  ? 'لا توجد منتجات تحتاج إعادة طلب الآن.'
                  : '${items.length} منتج',
              tone: items.isEmpty ? StatusTone.success : StatusTone.warning,
              onTap: () => context.push('/products'),
            ),
          ),
          const SizedBox(height: AppTheme.space8),
          owing.when(
            loading: () =>
                const _MetricState(label: 'جارٍ تحميل أرصدة العملاء'),
            error: (Object error, StackTrace stack) => _MetricState(
              label: 'تعذر تحميل أرصدة العملاء',
              onRetry: () => ref.invalidate(customersWithDebtProvider),
            ),
            data: (List<Customer> items) {
              var debt = Money.zero;
              for (final customer in items) {
                debt += customer.balance;
              }
              return _MoneyCard(
                title: 'المستحق من العملاء',
                amount: debt,
                icon: Icons.account_balance_wallet_outlined,
                tone: debt.isPositive ? StatusTone.error : StatusTone.success,
                onTap: () => context.push('/customers'),
              );
            },
          ),
          const SizedBox(height: AppTheme.space24),
          SectionHeader(title: 'عمليات سريعة'),
          Wrap(
            spacing: AppTheme.space8,
            runSpacing: AppTheme.space8,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.push('/pos'),
                icon: const Icon(Icons.point_of_sale_outlined),
                label: const Text('بيع جديد'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('/products/add'),
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('إضافة منتج'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('/customers/add'),
                icon: const Icon(Icons.person_add_alt_outlined),
                label: const Text('إضافة عميل'),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.space24),
          SectionHeader(title: 'آخر مبيعات اليوم'),
          FutureBuilder<List<Sale>>(
            future: todaySales,
            builder:
                (BuildContext context, AsyncSnapshot<List<Sale>> snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const _MetricState(label: 'جارٍ تحميل الحركات');
                  }
                  if (snapshot.hasError) {
                    return const _MetricState(label: 'تعذر تحميل الحركات');
                  }
                  final items = snapshot.data ?? const <Sale>[];
                  final recent = items.take(4).toList();
                  if (recent.isEmpty) {
                    return const EmptyState(
                      message: 'ستظهر مبيعات اليوم هنا بعد إتمام أول عملية.',
                      icon: Icons.receipt_long_outlined,
                    );
                  }
                  return Column(
                    children: [
                      for (final sale in recent) _RecentSaleTile(sale: sale),
                    ],
                  );
                },
          ),
          const SizedBox(height: AppTheme.space24),
          Text(
            'القيم بالريال اليمني',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _SalesHero extends StatelessWidget {
  const _SalesHero({required this.sales});

  final List<Sale> sales;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppTheme.space20),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.point_of_sale_outlined,
                color: scheme.onPrimaryContainer,
              ),
              const SizedBox(width: AppTheme.space8),
              Text(
                'مبيعات اليوم',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.space12),
          Text(
            MoneyFormatter.format(SaleRepository.totalRevenue(sales).units),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: scheme.onPrimaryContainer,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppTheme.space4),
          Text(
            '${sales.where((Sale sale) => sale.status.isEffective).length} فاتورة',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricState extends StatelessWidget {
  const _MetricState({required this.label, this.onRetry});

  final String label;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loading = label.startsWith('جارٍ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.space16,
          vertical: AppTheme.space12,
        ),
        child: Row(
          children: [
            if (loading)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.secondary,
                ),
              )
            else
              Icon(
                Icons.info_outline,
                size: 18,
                color: theme.colorScheme.error,
              ),
            const SizedBox(width: AppTheme.space12),
            Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
            if (onRetry != null)
              IconButton(
                tooltip: 'إعادة المحاولة',
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
      ),
    );
  }
}

class _MoneyCard extends StatelessWidget {
  const _MoneyCard({
    required this.title,
    required this.amount,
    required this.icon,
    this.tone = StatusTone.neutral,
    this.onTap,
  });

  final String title;
  final Money amount;
  final IconData icon;
  final StatusTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);
    final amountColor = switch (tone) {
      StatusTone.error => semantic.debt,
      StatusTone.success => semantic.success,
      _ => theme.colorScheme.onSurface,
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(icon, color: theme.colorScheme.secondary),
        title: Text(title),
        trailing: Text(
          MoneyFormatter.format(amount.units),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            color: amountColor,
            fontWeight: FontWeight.w700,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}

class _AttentionTile extends StatelessWidget {
  const _AttentionTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final StatusTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(
          icon,
          color: tone == StatusTone.success
              ? AppSemanticColors.of(context).success
              : AppSemanticColors.of(context).lowStock,
        ),
        title: Text(title),
        subtitle: Text(detail),
        trailing: const Icon(Icons.chevron_left),
        onTap: onTap,
      ),
    );
  }
}

class _RecentSaleTile extends StatelessWidget {
  const _RecentSaleTile({required this.sale});

  final Sale sale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusLabel = switch (sale.status) {
      SaleStatus.completed => sale.isSettled ? 'مدفوعة' : 'متبقي',
      SaleStatus.cancelled => 'ملغاة',
      SaleStatus.draft => 'مسودة',
    };
    final tone = switch (sale.status) {
      SaleStatus.completed =>
        sale.isSettled ? StatusTone.success : StatusTone.warning,
      SaleStatus.cancelled => StatusTone.error,
      SaleStatus.draft => StatusTone.neutral,
    };
    return Card(
      child: ListTile(
        leading: const Icon(Icons.receipt_outlined),
        title: Text(
          sale.displayInvoiceNumber,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.ltr,
        ),
        subtitle: Text(sale.customerName ?? 'عميل نقدي'),
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              MoneyFormatter.format(sale.total.units),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            StatusBadge(
              label: statusLabel,
              icon: switch (tone) {
                StatusTone.success => Icons.check_circle_outline,
                StatusTone.warning => Icons.schedule_outlined,
                StatusTone.error => Icons.cancel_outlined,
                _ => Icons.edit_note_outlined,
              },
              tone: tone,
            ),
          ],
        ),
      ),
    );
  }
}
