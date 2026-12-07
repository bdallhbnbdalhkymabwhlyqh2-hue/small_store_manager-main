import 'package:pdf/widgets.dart' as pw;

import '../settings/domain/store_profile.dart';
import '../settings/domain/print_settings.dart';
import '../purchases/domain/purchase.dart';
import 'document_builder.dart';
import 'document_theme.dart';

/// Builds a professional, print-ready purchase invoice PDF from a saved
/// [Purchase].
///
/// Supplier-oriented: the amount owed is to the supplier, never a customer
/// receivable. All figures come from the purchase's own derived getters so the
/// printed document always matches the screen. Printing is read-only and never
/// touches stock, supplier balances, or any accounting record.
class PurchaseInvoiceDocument {
  const PurchaseInvoiceDocument._();

  /// Renders [purchase] to a PDF document.
  static Future<pw.Document> build({
    required Purchase purchase,
    required DateTime generatedAt,
    StoreProfile? store,
    PrintSettings settings = PrintSettings.defaults,
  }) async {
    final theme = await DocumentTheme.loadTheme();
    final doc = pw.Document(theme: theme);
    final isThermal = DocumentTheme.isThermal(settings);

    final itemRows = <List<String>>[
      for (final item in purchase.items)
        <String>[
          item.productName,
          '${item.quantity}',
          DocumentTheme.yer(item.unitCost.units),
          if (settings.showDiscountDetails)
            item.appliedDiscount.isZero
                ? '—'
                : DocumentTheme.yer(item.appliedDiscount.units),
          DocumentTheme.yer(item.total.units),
        ],
    ];
    final totals = <(String, String)>[
      ('الإجمالي قبل الخصم', DocumentTheme.yer(purchase.subtotal.units)),
      if (settings.showDiscountDetails) ...[
        ('خصم الأصناف', DocumentTheme.yer(_lineDiscounts(purchase))),
        ('خصم الفاتورة', DocumentTheme.yer(purchase.appliedDiscount.units)),
      ],
      ('الإجمالي النهائي', DocumentTheme.yer(purchase.total.units)),
      ('المدفوع للمورد', DocumentTheme.yer(purchase.paid.units)),
      ('المتبقي للمورد', DocumentTheme.yer(purchase.remaining.units)),
    ];
    final finalIndex = totals.indexWhere((row) => row.$1 == 'الإجمالي النهائي');
    final paidIndex = totals.indexWhere((row) => row.$1 == 'المدفوع للمورد');
    final remainingIndex = totals.indexWhere(
      (row) => row.$1 == 'المتبقي للمورد',
    );
    final emphasizedIndices = <int>{
      if (settings.emphasizeFinalTotal) finalIndex,
      if (settings.emphasizePaidAmount) paidIndex,
      if (settings.emphasizeRemainingBalance) remainingIndex,
    };
    final itemWidgets = isThermal
        ? <pw.Widget>[
            for (final item in purchase.items)
              DocumentBuilder.stackedRecord([
                ('المنتج', item.productName),
                ('الكمية', '${item.quantity}'),
                ('تكلفة الوحدة', DocumentTheme.yer(item.unitCost.units)),
                if (settings.showDiscountDetails)
                  ('الخصم', DocumentTheme.yer(item.appliedDiscount.units)),
                ('الإجمالي', DocumentTheme.yer(item.total.units)),
              ], settings: settings),
          ]
        : <pw.Widget>[
            DocumentBuilder.itemsTable(
              headers: [
                'المنتج',
                'الكمية',
                'تكلفة الوحدة',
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
          'فاتورة شراء ${purchase.displayInvoiceNumber}',
          pageNumber: context.pageNumber,
          pageCount: context.pagesCount,
          settings: settings,
        ),
        build: (context) => <pw.Widget>[
          DocumentBuilder.titleBlock(
            title: 'فاتورة شراء',
            store: store,
            settings: settings,
          ),
          DocumentBuilder.metadata([
            ('رقم الفاتورة', purchase.displayInvoiceNumber),
            ('التاريخ', DocumentTheme.dateTime(purchase.createdAt)),
            if (settings.showSupplierInformation)
              ('المورد', purchase.supplierName ?? 'غير محدد'),
            ('حالة السداد', _statusLabel(purchase)),
          ], settings: settings),
          pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
          DocumentBuilder.sectionHeading('الأصناف', settings: settings),
          if (purchase.items.isEmpty)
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
          DocumentBuilder.notes(purchase.notes, settings: settings),
          pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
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
  static String fileName(Purchase purchase) =>
      'purchase_invoice_${_safe(purchase.displayInvoiceNumber)}.pdf';

  static int _lineDiscounts(Purchase purchase) => purchase.items.fold(
    0,
    (int sum, item) => sum + item.appliedDiscount.units,
  );

  static String _statusLabel(Purchase purchase) {
    if (purchase.isSettled) return 'مدفوعة';
    if (purchase.paid.isPositive) return 'مدفوعة جزئياً';
    return 'غير مدفوعة';
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
}
