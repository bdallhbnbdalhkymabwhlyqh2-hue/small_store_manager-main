import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../documents/document_actions.dart';
import '../../documents/purchase_invoice_document.dart';
import '../../settings/application/print_settings_providers.dart';
import '../../settings/application/store_profile_providers.dart';
import '../../settings/domain/print_settings.dart';
import '../../suppliers/application/supplier_providers.dart';
import '../../suppliers/domain/supplier.dart';
import '../application/purchase_providers.dart';
import '../domain/purchase.dart';
import '../domain/purchase_item.dart';
import 'purchase_return_screen.dart';

/// Read-only, mobile-first invoice view for a saved purchase.
class PurchaseDetailScreen extends ConsumerWidget {
  const PurchaseDetailScreen({required this.purchaseId, super.key});

  final String purchaseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final purchaseAsync = ref.watch(purchaseByIdProvider(purchaseId));
    return Scaffold(
      appBar: AppBar(title: const Text('فاتورة الشراء')),
      body: purchaseAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('تعذر تحميل الفاتورة المحفوظة.'),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () =>
                      ref.invalidate(purchaseByIdProvider(purchaseId)),
                  icon: const Icon(Icons.refresh),
                  label: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          ),
        ),
        data: (Purchase? purchase) {
          if (purchase == null) {
            return const EmptyState(
              message: 'الفاتورة غير موجودة في البيانات المحفوظة على الجهاز',
              icon: Icons.receipt_long_outlined,
            );
          }
          final hasCompleteFinancialData = purchase.hasCompleteFinancialData;
          final lineDiscounts = hasCompleteFinancialData
              ? purchase.items.fold(
                  Money.zero,
                  (Money sum, PurchaseItem item) => sum + item.appliedDiscount,
                )
              : Money.zero;
          return ListView(
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            children: [
              _InvoiceHeader(purchase: purchase),
              const SizedBox(height: 12),
              _PurchaseInvoiceActions(purchase: purchase),
              if (purchase.status.isEffective) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final saved = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) =>
                            PurchaseReturnScreen(purchaseId: purchase.id),
                      ),
                    );
                    if (saved == true) {
                      ref.invalidate(purchaseByIdProvider(purchaseId));
                      ref.invalidate(purchasesProvider);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'حُفظ المرتجع محليًا، ويُعتمد بعد مزامنته مع الخادم.',
                            ),
                          ),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.assignment_return_outlined),
                  label: const Text('تسجيل مرتجع للمورد'),
                ),
              ],
              const SizedBox(height: 16),
              _SupplierDetails(purchase: purchase),
              const SizedBox(height: 20),
              Text('الأصناف', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              if (purchase.items.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد تفاصيل أصناف محفوظة لهذه الفاتورة.'),
                  ),
                )
              else
                for (final item in purchase.items)
                  _PurchaseItemCard(item: item),
              const SizedBox(height: 12),
              if (!hasCompleteFinancialData)
                _UnavailableTotals(
                  message: purchase.items.isEmpty
                      ? 'تعذر عرض الإجمالي وحالة السداد لعدم توفر تفاصيل الأصناف المحفوظة.'
                      : 'تعذر عرض الإجمالي وحالة السداد لعدم اكتمال بيانات الأصناف المحفوظة.',
                )
              else
                _InvoiceTotals(
                  purchase: purchase,
                  lineDiscounts: lineDiscounts,
                ),
              if (purchase.notes?.trim().isNotEmpty ?? false) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ملاحظات',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        SelectableText(purchase.notes!.trim()),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _InvoiceHeader extends StatelessWidget {
  const _InvoiceHeader({required this.purchase});

  final Purchase purchase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فاتورة مشتريات', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText(
              purchase.displayInvoiceNumber,
              textDirection: TextDirection.ltr,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('التاريخ: ${_date(purchase.createdAt)}')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SupplierDetails extends ConsumerWidget {
  const _SupplierDetails({required this.purchase});

  final Purchase purchase;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supplierId = purchase.supplierId;
    if (supplierId == null || supplierId.isEmpty) {
      return _SupplierCard(name: purchase.supplierName ?? 'غير محدد');
    }

    final supplier = ref.watch(supplierByIdProvider(supplierId));
    return supplier.when(
      loading: () => _SupplierCard(
        name: purchase.supplierName ?? 'غير محدد',
        detailsMessage: 'جارٍ تحميل بيانات التواصل المحفوظة',
      ),
      error: (Object error, StackTrace stack) => _SupplierCard(
        name: purchase.supplierName ?? 'غير محدد',
        detailsMessage: 'تعذر تحميل بيانات التواصل المحفوظة',
      ),
      data: (Supplier? value) => _SupplierCard(
        name: value?.name ?? purchase.supplierName ?? 'غير محدد',
        phone: value?.phone,
        address: value?.address,
      ),
    );
  }
}

class _SupplierCard extends StatelessWidget {
  const _SupplierCard({
    required this.name,
    this.phone,
    this.address,
    this.detailsMessage,
  });

  final String name;
  final String? phone;
  final String? address;
  final String? detailsMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('المورد', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(name, style: theme.textTheme.titleMedium),
            if (phone != null && phone!.isNotEmpty) ...[
              const SizedBox(height: 8),
              _ContactLine(icon: Icons.phone_outlined, text: phone!),
            ],
            if (address != null && address!.isNotEmpty) ...[
              const SizedBox(height: 6),
              _ContactLine(icon: Icons.location_on_outlined, text: address!),
            ],
            if (detailsMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                detailsMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContactLine extends StatelessWidget {
  const _ContactLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 8),
        Expanded(child: SelectableText(text)),
      ],
    );
  }
}

class _PurchaseItemCard extends StatelessWidget {
  const _PurchaseItemCard({required this.item});

  final PurchaseItem item;

  @override
  Widget build(BuildContext context) {
    if (!item.hasUsableFinancialData) {
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.productName.isEmpty ? 'صنف غير معروف' : item.productName,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              const Text('بيانات الكمية أو تكلفة الوحدة غير مكتملة.'),
            ],
          ),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.productName.isEmpty ? 'صنف غير معروف' : item.productName,
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 10),
            _DetailRow(label: 'الكمية', value: '${item.quantity}'),
            _DetailRow(
              label: 'سعر الوحدة',
              value: MoneyFormatter.format(item.unitCost.units),
            ),
            _DetailRow(
              label: 'المجموع قبل خصم الصنف',
              value: MoneyFormatter.format(item.subtotal.units),
            ),
            if (item.discount.isPositive)
              _DetailRow(
                label: _discountLabel(item.discount, item.discountIsPercentage),
                value: MoneyFormatter.format(item.appliedDiscount.units),
              ),
            const Divider(height: 18),
            _DetailRow(
              label: 'إجمالي الصنف',
              value: MoneyFormatter.format(item.total.units),
              emphasized: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _InvoiceTotals extends StatelessWidget {
  const _InvoiceTotals({required this.purchase, required this.lineDiscounts});

  final Purchase purchase;
  final Money lineDiscounts;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            _DetailRow(
              label: 'مجموع الأصناف قبل الخصومات',
              value: MoneyFormatter.format(purchase.subtotal.units),
            ),
            if (lineDiscounts.isPositive)
              _DetailRow(
                label: 'خصومات الأصناف',
                value: '− ${MoneyFormatter.format(lineDiscounts.units)}',
              ),
            if (purchase.discount.isPositive)
              _DetailRow(
                label: _discountLabel(
                  purchase.discount,
                  purchase.discountIsPercentage,
                ),
                value:
                    '− ${MoneyFormatter.format(purchase.appliedDiscount.units)}',
              ),
            const Divider(height: 18),
            _DetailRow(
              label: 'الإجمالي النهائي',
              value: MoneyFormatter.format(purchase.total.units),
              emphasized: true,
            ),
            if (purchase.returnedAmount.isPositive)
              _DetailRow(
                label: 'المبلغ المسترد من المورد',
                value:
                    '− ${MoneyFormatter.format(purchase.returnedAmount.units)}',
              ),
            if (purchase.returnedAmount.isPositive)
              _DetailRow(
                label: 'صافي قيمة الشراء',
                value: MoneyFormatter.format(purchase.netTotal.units),
                emphasized: true,
              ),
            _DetailRow(
              label: 'المدفوع',
              value: MoneyFormatter.format(purchase.paid.units),
            ),
            _DetailRow(
              label: 'المتبقي',
              value: MoneyFormatter.format(purchase.remaining.units),
              emphasized: purchase.remaining.isPositive,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _PaymentStatus(purchase: purchase),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _UnavailableTotals extends StatelessWidget {
  const _UnavailableTotals({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(padding: const EdgeInsets.all(16), child: Text(message)),
    );
  }
}

class _PaymentStatus extends StatelessWidget {
  const _PaymentStatus({required this.purchase});

  final Purchase purchase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = purchase.isSettled
        ? 'مسدد بالكامل'
        : purchase.paid.isPositive
        ? 'مسدد جزئياً'
        : 'غير مسدد';
    final color = purchase.isSettled
        ? theme.colorScheme.primary
        : theme.colorScheme.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        'حالة السداد: $label',
        style: theme.textTheme.labelLarge?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = emphasized ? theme.textTheme.titleSmall : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              textDirection: TextDirection.ltr,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

String _discountLabel(Money discount, bool isPercentage) =>
    isPercentage ? 'الخصم (${discount.units}٪)' : 'خصم';

String _date(DateTime value) =>
    '${value.year}/${value.month.toString().padLeft(2, '0')}/'
    '${value.day.toString().padLeft(2, '0')}';

/// Builds the printable purchase invoice and exposes the action buttons.
///
/// The document is generated from the locally saved purchase, so it can be
/// printed even while the device is offline. Building is read-only and never
/// changes stock, supplier balances, or any accounting record.
class _PurchaseInvoiceActions extends ConsumerStatefulWidget {
  const _PurchaseInvoiceActions({required this.purchase});

  final Purchase purchase;

  @override
  ConsumerState<_PurchaseInvoiceActions> createState() =>
      _PurchaseInvoiceActionsState();
}

class _PurchaseInvoiceActionsState
    extends ConsumerState<_PurchaseInvoiceActions> {
  late Future<pw.Document> _docFuture;
  late String _fileName;

  @override
  void initState() {
    super.initState();
    _fileName = PurchaseInvoiceDocument.fileName(widget.purchase);
    _docFuture = _buildDocument();
  }

  Future<pw.Document> _buildDocument() async {
    final storeFuture = ref.read(storeProfileProvider.notifier).whenReady();
    final settingsFuture = ref.read(printSettingsProvider.notifier).whenReady();
    final store = await storeFuture;
    final printSettings = (await settingsFuture).settingsFor(
      PrintSettingsScope.purchaseInvoices,
    );
    return PurchaseInvoiceDocument.build(
      purchase: widget.purchase,
      generatedAt: DateTime.now(),
      store: store,
      settings: printSettings,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<pw.Document>(
      future: _docFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox(
            height: 20,
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        return DocumentActions(document: snapshot.data!, fileName: _fileName);
      },
    );
  }
}
