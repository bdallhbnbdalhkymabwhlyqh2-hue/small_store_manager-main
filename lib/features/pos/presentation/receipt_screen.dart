import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/finance/money.dart';
import '../../../core/utils/money_formatter.dart';
import '../../documents/document_actions.dart';
import '../../documents/sales_invoice_document.dart';
import '../../settings/application/print_settings_providers.dart';
import '../../settings/application/store_profile_providers.dart';
import '../../settings/domain/print_settings.dart';
import '../../sales/domain/sale.dart';

/// Printable receipt for a completed sale.
class ReceiptScreen extends ConsumerWidget {
  const ReceiptScreen({super.key, required this.sale});

  /// The sale that was just completed.
  final Sale sale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('الفاتورة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SelectableText(
            sale.displayInvoiceNumber,
            textDirection: TextDirection.ltr,
            maxLines: 1,
            style: theme.textTheme.titleLarge,
          ),
          Text(
            '${sale.createdAt.year}-${sale.createdAt.month.toString().padLeft(2, '0')}-'
            '${sale.createdAt.day.toString().padLeft(2, '0')}',
            style: theme.textTheme.bodySmall,
          ),
          if (sale.customerName != null) ...[
            const SizedBox(height: 8),
            Text('العميل: ${sale.customerName}'),
          ],
          const Divider(height: 24),
          for (final item in sale.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text('${item.productName} × ${item.quantity}'),
                  ),
                  Text(MoneyFormatter.format(item.total.units)),
                ],
              ),
            ),
          const Divider(height: 24),
          _row(theme, 'المجموع', sale.subtotal),
          _row(theme, 'الخصم', sale.appliedDiscount),
          _row(theme, 'الإجمالي', sale.total, bold: true),
          _row(theme, 'المدفوع', sale.paid),
          _row(theme, 'المتبقي', sale.remaining, bold: true),
          const SizedBox(height: 16),
          _SalesInvoiceActions(sale: sale),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () =>
                Navigator.of(context).popUntil((Route<void> r) => r.isFirst),
            child: const Text('بيع جديد'),
          ),
        ),
      ),
    );
  }

  Widget _row(ThemeData theme, String label, Money value, {bool bold = false}) {
    final style = bold
        ? theme.textTheme.titleMedium
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(MoneyFormatter.format(value.units), style: style),
        ],
      ),
    );
  }
}

/// Builds the printable sales invoice for the just-completed sale and exposes
/// the preview/print/share actions. Read-only: it never mutates the sale.
class _SalesInvoiceActions extends ConsumerStatefulWidget {
  const _SalesInvoiceActions({required this.sale});

  final Sale sale;

  @override
  ConsumerState<_SalesInvoiceActions> createState() =>
      _SalesInvoiceActionsState();
}

class _SalesInvoiceActionsState extends ConsumerState<_SalesInvoiceActions> {
  late Future<pw.Document> _docFuture;
  late String _fileName;

  @override
  void initState() {
    super.initState();
    _fileName = SalesInvoiceDocument.fileName(widget.sale);
    _docFuture = _buildDocument();
  }

  Future<pw.Document> _buildDocument() async {
    final storeFuture = ref.read(storeProfileProvider.notifier).whenReady();
    final settingsFuture = ref.read(printSettingsProvider.notifier).whenReady();
    final store = await storeFuture;
    final printSettings = (await settingsFuture).settingsFor(
      PrintSettingsScope.salesInvoices,
    );
    return SalesInvoiceDocument.build(
      sale: widget.sale,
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
