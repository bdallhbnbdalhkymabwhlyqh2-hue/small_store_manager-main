import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../application/purchase_providers.dart';
import '../domain/purchase.dart';
import 'purchase_detail_screen.dart';
import 'purchase_form_screen.dart';

/// Purchase history, newest first.
class PurchaseListScreen extends ConsumerStatefulWidget {
  const PurchaseListScreen({super.key});

  @override
  ConsumerState<PurchaseListScreen> createState() => _PurchaseListScreenState();
}

class _PurchaseListScreenState extends ConsumerState<PurchaseListScreen> {
  final _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      await ref.refresh(purchasesProvider.future).then<void>((_) {});
    } on Object catch (error, stackTrace) {
      debugPrint('Could not refresh purchase history: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تحديث سجل المشتريات المحفوظ.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final purchases = ref.watch(purchasesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('المشتريات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const PurchaseFormScreen()),
        ),
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('فاتورة شراء'),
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
              12,
              AppTheme.screenPadding,
              8,
            ),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'ابحث برقم الفاتورة أو المورد أو الصنف',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح البحث',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _search = '');
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
              onChanged: (String value) => setState(() => _search = value),
            ),
          ),
          Expanded(
            child: purchases.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) => ErrorState(
                message: '$error',
                onRetry: () => ref.invalidate(purchasesProvider),
              ),
              data: (List<Purchase> items) {
                final term = _search.trim().toLowerCase();
                final visible = term.isEmpty
                    ? items
                    : items.where((Purchase purchase) {
                        return purchase.displayInvoiceNumber
                                .toLowerCase()
                                .contains(term) ||
                            (purchase.supplierName?.toLowerCase().contains(
                                  term,
                                ) ??
                                false) ||
                            purchase.items.any(
                              (item) =>
                                  item.productName.toLowerCase().contains(term),
                            );
                      }).toList();
                if (items.isEmpty) {
                  return const EmptyState(
                    message: 'لا توجد فواتير شراء',
                    icon: Icons.receipt_long_outlined,
                  );
                }
                if (visible.isEmpty) {
                  return const EmptyState(
                    message: 'لا توجد فواتير تطابق البحث',
                    icon: Icons.search_off,
                  );
                }
                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(
                      left: AppTheme.screenPadding,
                      right: AppTheme.screenPadding,
                      bottom: 96,
                      top: 4,
                    ),
                    itemCount: visible.length,
                    separatorBuilder: (BuildContext context, int index) =>
                        const SizedBox(height: 8),
                    itemBuilder: (BuildContext context, int index) {
                      final purchase = visible[index];
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          title: Text(
                            purchase.displayInvoiceNumber,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${_date(purchase.createdAt)} · ${purchase.items.length} صنف'
                                  '${purchase.supplierName == null ? '' : ' · ${purchase.supplierName}'}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 2,
                                  children: purchase.hasCompleteFinancialData
                                      ? [
                                          Text(
                                            'مدفوع ${MoneyFormatter.format(purchase.paid.units)}',
                                          ),
                                          Text(
                                            purchase.isSettled
                                                ? 'مسدد'
                                                : 'متبقي ${MoneyFormatter.format(purchase.remaining.units)}',
                                            style: TextStyle(
                                              color: purchase.isSettled
                                                  ? Theme.of(
                                                      context,
                                                    ).colorScheme.primary
                                                  : Theme.of(
                                                      context,
                                                    ).colorScheme.error,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ]
                                      : const [
                                          Text(
                                            'بيانات مالية غير مكتملة',
                                            maxLines: 2,
                                          ),
                                        ],
                                ),
                              ],
                            ),
                          ),
                          trailing: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 112),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  purchase.hasCompleteFinancialData
                                      ? MoneyFormatter.format(
                                          purchase.netTotal.units,
                                        )
                                      : 'الإجمالي غير متاح',
                                  maxLines: 2,
                                  textAlign: TextAlign.end,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const Icon(Icons.chevron_left, size: 18),
                              ],
                            ),
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  PurchaseDetailScreen(purchaseId: purchase.id),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _date(DateTime value) =>
      '${value.year}/${value.month.toString().padLeft(2, '0')}/'
      '${value.day.toString().padLeft(2, '0')}';
}
