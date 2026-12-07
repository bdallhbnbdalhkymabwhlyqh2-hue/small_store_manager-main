import 'package:pdf/widgets.dart' as pw;

import '../settings/domain/store_profile.dart';
import '../settings/domain/print_settings.dart';
import '../sales/domain/sale.dart';
import 'document_builder.dart';
import 'document_theme.dart';

/// Builds a professional, print-ready sales invoice PDF from a saved [Sale].
///
/// Every figure comes from the invoice's own derived getters ([Sale.subtotal],
/// [Sale.total], [Sale.paid], [Sale.remaining]) so the printed document can
/// never disagree with the screen. Optional fields (customer, notes, store
/// identity) are omitted when absent rather than fabricated.
class SalesInvoiceDocument {
  const SalesInvoiceDocument._();

  /// Renders [sale] to a PDF document. [generatedAt] stamps the print time;
  /// [store] supplies optional header identity.
  static Future<pw.Document> build({
    required Sale sale,
    required DateTime generatedAt,
    StoreProfile? store,
    PrintSettings settings = PrintSettings.defaults,
  }) async {
    final theme = await DocumentTheme.loadTheme();
    final doc = pw.Document(theme: theme);
    final isThermal = DocumentTheme.isThermal(settings);

    final itemRows = <List<String>>[
      for (final item in sale.items)
        <String>[
          item.productName,
          '${item.quantity}',
          DocumentTheme.yer(item.unitPrice.units),
          if (settings.showDiscountDetails)
            item.appliedDiscount.isZero
                ? '—'
                : DocumentTheme.yer(item.appliedDiscount.units),
          DocumentTheme.yer(item.total.units),
        ],
    ];
    final totals = <(String, String)>[
      ('المجموع قبل الخصم', DocumentTheme.yer(sale.subtotal.units)),
      if (settings.showDiscountDetails) ...[
        ('خصم الأصناف', DocumentTheme.yer(_lineDiscounts(sale))),
        ('خصم الفاتورة', DocumentTheme.yer(sale.appliedDiscount.units)),
      ],
      ('الإجمالي النهائي', DocumentTheme.yer(sale.total.units)),
      ('المدفوع', DocumentTheme.yer(sale.paid.units)),
      ('المتبقي', DocumentTheme.yer(sale.remaining.units)),
    ];
    final finalIndex = totals.indexWhere((row) => row.$1 == 'الإجمالي النهائي');
    final paidIndex = totals.indexWhere((row) => row.$1 == 'المدفوع');
    final remainingIndex = totals.indexWhere((row) => row.$1 == 'المتبقي');
    final emphasizedIndices = <int>{
      if (settings.emphasizeFinalTotal) finalIndex,
      if (settings.emphasizePaidAmount) paidIndex,
      if (settings.emphasizeRemainingBalance) remainingIndex,
    };
    final itemWidgets = isThermal
        ? <pw.Widget>[
            for (final item in sale.items)
              DocumentBuilder.stackedRecord([
                ('الصنف', item.productName),
                ('الكمية', '${item.quantity}'),
                ('سعر الوحدة', DocumentTheme.yer(item.unitPrice.units)),
                if (settings.showDiscountDetails)
                  ('الخصم', DocumentTheme.yer(item.appliedDiscount.units)),
                ('الإجمالي', DocumentTheme.yer(item.total.units)),
              ], settings: settings),
          ]
        : <pw.Widget>[
            DocumentBuilder.itemsTable(
              headers: [
                'الصنف',
                'الكمية',
                'سعر الوحدة',
                if (settings.showDiscountDetails) 'الخصم',
                'الإجمالي',
              ],
              rows: itemRows,
              widths: settings.showDiscountDetails
                  ? const [5, 1, 2, 2, 2]
                  : const [6, 1, 2, 2],
              aligns: List<pw.Alignment>.generate(
                settings.showDiscountDetails ? 5 : 4,
                (index) => index == 1
                    ? pw.Alignment.center
                    : index == 0
                    ? pw.Alignment.centerRight
                    : pw.Alignment.centerLeft,
              ),
              settings: settings,
            ),
          ];

    doc.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: DocumentTheme.pageFormat(settings),
          margin: pw.EdgeInsets.all(DocumentTheme.marginFor(settings)),
          textDirection: pw.TextDirection.rtl,
          theme: theme,
        ),
        footer: (context) => DocumentBuilder.footer(
          'فاتورة بيع ${sale.displayInvoiceNumber}',
          pageNumber: context.pageNumber,
          pageCount: context.pagesCount,
          settings: settings,
        ),
        build: (context) => <pw.Widget>[
          DocumentBuilder.titleBlock(
            title: 'فاتورة بيع',
            store: store,
            settings: settings,
          ),
          DocumentBuilder.metadata([
            ('رقم الفاتورة', sale.displayInvoiceNumber),
            ('التاريخ', DocumentTheme.dateTime(sale.createdAt)),
            if (settings.showCustomerInformation)
              ('العميل', sale.customerName ?? 'عميل نقدي'),
            ('حالة السداد', _statusLabel(sale)),
          ], settings: settings),
          pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
          DocumentBuilder.sectionHeading('الأصناف', settings: settings),
          if (sale.items.isEmpty)
            pw.Text(
              'لا توجد أصناف محفوظة على هذه الفاتورة.',
              style: DocumentTheme.baseFor(settings),
            )
          else
            ...itemWidgets,
          pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
          DocumentBuilder.sectionHeading('الملخص المالي', settings: settings),
          DocumentBuilder.totals(
            totals,
            emphasizedIndices: emphasizedIndices,
            settings: settings,
          ),
          DocumentBuilder.notes(sale.notes, settings: settings),
          pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
          pw.Center(
            child: pw.Text(
              'شكراً لتعاملكم معنا',
              style: DocumentTheme.smallFor(settings),
            ),
          ),
          pw.SizedBox(height: DocumentTheme.spacing(settings, 4)),
          pw.Center(
            child: pw.Text(
              'تاريخ الطباعة: ${DocumentTheme.dateTime(generatedAt)}',
              style: DocumentTheme.smallFor(settings),
            ),
          ),
        ],
      ),
    );

    return doc;
  }

  /// Safe, descriptive filename that reuses the invoice identifier.
  static String fileName(Sale sale) =>
      'sales_invoice_${_safe(sale.displayInvoiceNumber)}.pdf';

  static int _lineDiscounts(Sale sale) =>
      sale.items.fold(0, (int sum, item) => sum + item.appliedDiscount.units);

  static String _statusLabel(Sale sale) {
    if (sale.isSettled) return 'مدفوعة';
    if (sale.paid.isPositive) return 'مدفوعة جزئياً';
    return 'غير مدفوعة';
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
}
