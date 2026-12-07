import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../../auth/application/auth_state_provider.dart';
import '../../inventory/presentation/product_list_screen.dart';
import '../../pos/presentation/pos_screen.dart';
import '../../reports/presentation/reports_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).user;
    final binding = HiveDataSource.activeTenantBinding;
    final hasAuthorizedTenant =
        user != null && binding != null && binding.userId == user.id;
    return Scaffold(
      appBar: _index == 0
          ? AppBar(
              title: const Text('مدير المتجر'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.logout),
                  tooltip: 'تسجيل الخروج',
                  onPressed: () =>
                      ref.read(authStateProvider.notifier).logout(),
                ),
              ],
            )
          : null,
      body: switch (_index) {
        0 => const _MenuGrid(),
        1 => const PosScreen(),
        2 => const ProductListScreen(),
        3 => const ReportsScreen(),
        _ => const _MenuGrid(),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (int value) {
          if (value != 0 && !hasAuthorizedTenant) {
            final route = switch (value) {
              1 => '/pos',
              2 => '/products',
              3 => '/reports',
              _ => '/',
            };
            // Let the router distinguish a pending membership lookup, a
            // genuine missing selection, and a temporary backend failure.
            context.push(route);
            return;
          }
          setState(() => _index = value);
        },
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: Icon(Icons.point_of_sale_outlined),
            label: 'نقطة البيع',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'المنتجات',
          ),
          NavigationDestination(
            icon: Icon(Icons.assessment_outlined),
            label: 'التقارير',
          ),
        ],
      ),
    );
  }
}

class _MenuGrid extends StatelessWidget {
  const _MenuGrid();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);
    final entries =
        <({String label, IconData icon, String route, Color color})>[
          (
            label: 'لوحة التحكم',
            icon: Icons.dashboard_rounded,
            route: '/dashboard',
            color: theme.colorScheme.primary,
          ),
          (
            label: 'نقطة البيع',
            icon: Icons.point_of_sale_rounded,
            route: '/pos',
            color: theme.colorScheme.secondary,
          ),
          (
            label: 'المنتجات',
            icon: Icons.inventory_2_rounded,
            route: '/products',
            color: theme.colorScheme.primary,
          ),
          (
            label: 'الفئات',
            icon: Icons.category_rounded,
            route: '/categories',
            color: theme.colorScheme.secondary,
          ),
          (
            label: 'العملاء',
            icon: Icons.people_alt_rounded,
            route: '/customers',
            color: theme.colorScheme.secondary,
          ),
          (
            label: 'الموردون',
            icon: Icons.local_shipping_rounded,
            route: '/suppliers',
            color: theme.colorScheme.primary,
          ),
          (
            label: 'المشتريات',
            icon: Icons.shopping_cart_rounded,
            route: '/purchases',
            color: theme.colorScheme.tertiary,
          ),
          (
            label: 'المصروفات',
            icon: Icons.receipt_long_rounded,
            route: '/expenses',
            color: semantic.warning,
          ),
          (
            label: 'الدفعات والتحصيلات',
            icon: Icons.payments_rounded,
            route: '/payments',
            color: theme.colorScheme.tertiary,
          ),
          (
            label: 'سجل المبيعات',
            icon: Icons.receipt_long_rounded,
            route: '/sales',
            color: theme.colorScheme.primary,
          ),
          (
            label: 'التقارير',
            icon: Icons.assessment_rounded,
            route: '/reports',
            color: theme.colorScheme.secondary,
          ),
          (
            label: 'الإعدادات',
            icon: Icons.settings_rounded,
            route: '/settings',
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ];

    return ListView(
      padding: const EdgeInsets.all(AppTheme.screenPadding),
      children: [
        const SyncStatusBanner(),
        const SizedBox(height: AppTheme.space8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    Icons.storefront_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'مرحبًا بك',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'إدارة المبيعات والمخزون اليوم',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppTheme.space24),
        const SectionHeader(
          title: 'عمليات المتجر',
          subtitle: 'اختر القسم الذي تريد إدارته',
        ),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final columns = constraints.maxWidth >= 760
                ? 4
                : constraints.maxWidth >= 520
                ? 3
                : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: constraints.maxWidth < 360 ? 1.12 : 1.25,
              ),
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final item = entries[index];
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    onTap: () => context.push(item.route),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: item.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(item.icon, color: item.color),
                          ),
                          const Spacer(),
                          Text(
                            item.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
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
      ],
    );
  }
}
