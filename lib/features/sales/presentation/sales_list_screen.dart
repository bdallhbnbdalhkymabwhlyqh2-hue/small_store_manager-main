import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../../payments/application/payment_providers.dart';
import '../../payments/application/payment_balance.dart';
import '../../payments/domain/payment.dart';
import '../../pos/presentation/receipt_screen.dart';
import '../application/sales_list_providers.dart';
import '../domain/sale.dart';

/// Searchable local sales register.
class SalesListScreen extends ConsumerStatefulWidget {
  const SalesListScreen({super.key});

  @override
  ConsumerState<SalesListScreen> createState() => _SalesListScreenState();
}

class _SalesListScreenState extends ConsumerState<SalesListScreen> {
  final _search = TextEditingController();
  String _query = '';
  SaleStatus? _status;
  DateTimeRange? _range;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sales = ref.watch(allSalesProvider);
    final pending = ref.watch(pendingSaleIdsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل المبيعات'),
        actions: [
          IconButton(
            tooltip: 'تحديث السجل',
            onPressed: () {
              ref.invalidate(allSalesProvider);
              ref.invalidate(pendingSaleIdsProvider);
            },
            icon: const Icon(Icons.refresh),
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
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: 'ابحث برقم الفاتورة أو العميل أو الصنف',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح البحث',
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.clear),
                      ),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.screenPadding,
            ),
            child: Row(
              children: [
                _statusChip('كل الحالات', null),
                _statusChip('مكتملة', SaleStatus.completed),
                _statusChip('مسودة', SaleStatus.draft),
                _statusChip('ملغاة', SaleStatus.cancelled),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _pickRange,
                  icon: const Icon(Icons.date_range),
                  label: Text(
                    _range == null
                        ? 'الفترة'
                        : '${_day(_range!.start)} – ${_day(_range!.end)}',
                  ),
                ),
                if (_range != null)
                  IconButton(
                    tooltip: 'مسح الفترة',
                    onPressed: () => setState(() => _range = null),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
          Expanded(
            child: sales.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _LoadError(
                message: '$error',
                onRetry: () => ref.invalidate(allSalesProvider),
              ),
              data: (items) {
                final filtered = items.where((sale) {
                  if (_status != null && sale.status != _status) return false;
                  if (_range != null) {
                    final day = DateTime(
                      sale.createdAt.year,
                      sale.createdAt.month,
                      sale.createdAt.day,
                    );
                    final start = DateTime(
                      _range!.start.year,
                      _range!.start.month,
                      _range!.start.day,
                    );
                    final end = DateTime(
                      _range!.end.year,
                      _range!.end.month,
                      _range!.end.day,
                    );
                    if (day.isBefore(start) || day.isAfter(end)) return false;
                  }
                  if (_query.isEmpty) return true;
                  final fields = <String>[
                    sale.invoiceNumber,
                    sale.displayInvoiceNumber,
                    sale.customerName ?? '',
                    sale.notes ?? '',
                    for (final item in sale.items) item.productName,
                  ];
                  return fields.any(
                    (value) => value.toLowerCase().contains(_query),
                  );
                }).toList();
                if (filtered.isEmpty) {
                  final hasAny = items.isNotEmpty;
                  return EmptyState(
                    title: hasAny ? 'لا توجد نتائج' : 'لا توجد فواتير مبيعات',
                    message: hasAny
                        ? 'غيّر عبارة البحث أو الحالة أو الفترة.'
                        : 'تظهر فواتير نقطة البيع هنا بعد حفظها محليًا.',
                    icon: Icons.receipt_long_outlined,
                    action: hasAny
                        ? TextButton(
                            onPressed: () => setState(() {
                              _search.clear();
                              _query = '';
                              _status = null;
                              _range = null;
                            }),
                            child: const Text('مسح عوامل التصفية'),
                          )
                        : null,
                  );
                }
                final pendingIds = pending.asData?.value;
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppTheme.screenPadding,
                    8,
                    AppTheme.screenPadding,
                    20,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final sale = filtered[index];
                    final isPending = pendingIds?.contains(sale.id) ?? false;
                    final syncLabel = pending.isLoading
                        ? 'جارٍ التحقق من المزامنة'
                        : pending.hasError
                        ? 'تعذر التحقق من حالة المزامنة'
                        : isPending
                        ? 'محلية · بانتظار المزامنة'
                        : 'مزامنتها مؤكدة';
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Icon(_statusIcon(sale.status)),
                        ),
                        title: Text(sale.displayInvoiceNumber),
                        subtitle: Text(
                          '${sale.customerName ?? 'عميل نقدي'} · ${_day(sale.createdAt)} · $syncLabel',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              MoneyFormatter.format(sale.total.units),
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            Text(
                              _statusLabel(sale.status),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                        onTap: () => context.push(
                          '/sales/${Uri.encodeComponent(sale.id)}',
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
    );
  }

  Widget _statusChip(String label, SaleStatus? value) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: _status == value,
      onSelected: (_) => setState(() => _status = value),
    ),
  );

  Future<void> _pickRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: _range,
    );
    if (range != null && mounted) setState(() => _range = range);
  }
}

/// Invoice detail backed by the existing sale repository and receipt screen.
class SaleDetailScreen extends ConsumerWidget {
  const SaleDetailScreen({super.key, required this.saleId});
  final String saleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saleAsync = ref.watch(saleByIdProvider(saleId));
    final payments = ref.watch(allPaymentsProvider);
    final pending = ref.watch(pendingSaleIdsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('تفاصيل فاتورة البيع')),
      body: saleAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _LoadError(
          message: '$error',
          onRetry: () => ref.invalidate(saleByIdProvider(saleId)),
        ),
        data: (sale) {
          if (sale == null) {
            return const EmptyState(
              message: 'فاتورة البيع غير موجودة في بيانات هذا المتجر والفرع.',
            );
          }
          final paymentRows = payments.asData?.value ?? const <Payment>[];
          final paymentDataAvailable = payments.hasValue && !payments.hasError;
          final laterCollected = paymentsAppliedToSale(sale, paymentRows);
          final collected = sale.paid + laterCollected;
          final remaining = outstandingOnSale(sale, paymentRows);
          final isPending =
              pending.hasError ||
              pending.isLoading ||
              (pending.asData?.value.contains(sale.id) ?? false);
          final status = pending.hasError
              ? 'تعذر التحقق من حالة المزامنة'
              : pending.isLoading
              ? 'جارٍ التحقق من حالة المزامنة'
              : isPending
              ? 'محلية · بانتظار تأكيد الخادم'
              : 'لا توجد عملية معلقة؛ آخر مزامنة مؤكدة';
          final totalDiscount = sale.subtotal - sale.total;
          return ListView(
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            children: [
              Card(
                child: ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(sale.displayInvoiceNumber),
                  subtitle: Text(
                    '${sale.customerName ?? 'عميل نقدي'} · ${_day(sale.createdAt)}',
                  ),
                  trailing: Text(_statusLabel(sale.status)),
                ),
              ),
              Card(
                child: ListTile(
                  leading: Icon(
                    pending.hasError
                        ? Icons.cloud_off_outlined
                        : pending.isLoading
                        ? Icons.cloud_sync_outlined
                        : isPending
                        ? Icons.cloud_upload_outlined
                        : Icons.cloud_done_outlined,
                  ),
                  title: Text(status),
                  subtitle: const Text(
                    'هذه الحالة مبنية على طابور المزامنة المحلي.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'بنود الفاتورة',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final item in sale.items)
                Card(
                  child: ListTile(
                    title: Text(item.productName),
                    subtitle: Text(
                      '${item.quantity} × ${MoneyFormatter.format(item.unitPrice.units)}'
                      '${item.discount.isZero ? '' : ' · خصم البند ${MoneyFormatter.format((item.subtotal - item.total).units)}'}',
                    ),
                    trailing: Text(MoneyFormatter.format(item.total.units)),
                  ),
                ),
              const SizedBox(height: 8),
              _amountRow(context, 'الإجمالي قبل الخصومات', sale.subtotal),
              _amountRow(context, 'إجمالي الخصومات', totalDiscount),
              _amountRow(context, 'الصافي', sale.total, bold: true),
              _amountRow(context, 'الدفعة عند البيع', sale.paid),
              if (paymentDataAvailable) ...[
                if (!laterCollected.isZero)
                  _amountRow(context, 'تحصيلات لاحقة', laterCollected),
                _amountRow(context, 'إجمالي المحصل', collected, bold: true),
                _amountRow(context, 'المتبقي', remaining, bold: true),
              ],
              if (payments.isLoading)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: LinearProgressIndicator(),
                )
              else if (payments.hasError)
                TextButton.icon(
                  onPressed: () => ref.invalidate(allPaymentsProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text(
                    'تعذر تحميل التحصيلات اللاحقة؛ أعد المحاولة',
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => ReceiptScreen(
                      sale: sale.copyWith(
                        paid: paymentDataAvailable ? collected : sale.paid,
                      ),
                    ),
                  ),
                ),
                icon: const Icon(Icons.print_outlined),
                label: const Text('عرض الإيصال الحالي'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _amountRow(
    BuildContext context,
    String label,
    Money value, {
    bool bold = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: bold ? Theme.of(context).textTheme.titleMedium : null,
        ),
        Text(
          MoneyFormatter.format(value.units),
          style: bold ? Theme.of(context).textTheme.titleMedium : null,
        ),
      ],
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, textAlign: TextAlign.center),
        TextButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
      ],
    ),
  );
}

IconData _statusIcon(SaleStatus status) => switch (status) {
  SaleStatus.completed => Icons.receipt_long_outlined,
  SaleStatus.draft => Icons.edit_note_outlined,
  SaleStatus.cancelled => Icons.cancel_outlined,
};

String _statusLabel(SaleStatus status) => switch (status) {
  SaleStatus.completed => 'مكتملة',
  SaleStatus.draft => 'مسودة',
  SaleStatus.cancelled => 'ملغاة',
};

String _day(DateTime value) =>
    '${value.year}/${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}';
