import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../application/customer_providers.dart';
import '../domain/customer.dart';

/// Customer list with search.
class CustomerListScreen extends ConsumerStatefulWidget {
  const CustomerListScreen({super.key});

  @override
  ConsumerState<CustomerListScreen> createState() => _CustomerListScreenState();
}

class _CustomerListScreenState extends ConsumerState<CustomerListScreen> {
  final _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customersProvider(_search));
    final balances = ref.watch(customerBalancesProvider);
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('العملاء')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/customers/add'),
        icon: const Icon(Icons.person_add),
        label: const Text('عميل جديد'),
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
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'ابحث بالاسم أو الجوال',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح البحث',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _search = '');
                        },
                      ),
              ),
              onChanged: (String value) => setState(() => _search = value),
            ),
          ),
          Expanded(
            child: customers.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) => ErrorState(
                message: '$error',
                onRetry: () => ref.invalidate(customersProvider(_search)),
              ),
              data: (List<Customer> items) {
                final owed = balances.asData?.value ?? const <String, Money>{};
                if (items.isEmpty) {
                  return EmptyState(
                    title: _search.isEmpty
                        ? 'لا يوجد عملاء بعد'
                        : 'لا توجد نتائج',
                    message: _search.isEmpty
                        ? 'أضف عملاء لمتابعة بياناتهم وأرصدتهم.'
                        : 'جرّب اسماً أو رقم جوال آخر.',
                    icon: Icons.people_outline,
                    action: _search.isEmpty
                        ? FilledButton.icon(
                            onPressed: () => context.push('/customers/add'),
                            icon: const Icon(Icons.person_add_alt_1),
                            label: const Text('إضافة عميل'),
                          )
                        : TextButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _search = '');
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
                  itemCount: items.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int index) {
                    final customer = items[index];
                    final balance = owed[customer.id];
                    final balanceLabel = balance != null && !balance.isZero
                        ? MoneyFormatter.format(balance.units.abs())
                        : balances.isLoading
                        ? 'جارٍ التحميل'
                        : balances.hasError
                        ? 'تعذر التحميل'
                        : 'لا يوجد دين';
                    final balanceStatus = balance?.isPositive == true
                        ? 'مستحق من العميل'
                        : balance?.isNegative == true
                        ? 'رصيد للعميل'
                        : balance == null && balances.isLoading
                        ? 'جارٍ تحميل الرصيد'
                        : balance == null && balances.hasError
                        ? 'تعذر تحميل الرصيد'
                        : 'لا يوجد دين';
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        minVerticalPadding: 12,
                        leading: CircleAvatar(
                          backgroundColor: theme.colorScheme.primaryContainer,
                          foregroundColor: theme.colorScheme.onPrimaryContainer,
                          child: Text(customer.name.characters.first),
                        ),
                        title: Text(
                          customer.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          customer.phone == null
                              ? 'بدون رقم جوال'
                              : customer.phone!,
                          textDirection: TextDirection.ltr,
                        ),
                        trailing: SizedBox(
                          width: 112,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                balanceLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: balance?.isPositive == true
                                      ? semantic.debt
                                      : balance?.isNegative == true
                                      ? semantic.info
                                      : theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                balanceStatus,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        onTap: () => context.push('/customers/${customer.id}'),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
