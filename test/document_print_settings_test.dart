import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/documents/document_service.dart';
import 'package:small_store_manager/features/documents/document_theme.dart';
import 'package:small_store_manager/features/documents/purchase_invoice_document.dart';
import 'package:small_store_manager/features/documents/report_document.dart';
import 'package:small_store_manager/features/documents/sales_invoice_document.dart';
import 'package:small_store_manager/features/purchases/domain/purchase.dart';
import 'package:small_store_manager/features/purchases/domain/purchase_item.dart';
import 'package:small_store_manager/features/reports/domain/report_filter.dart';
import 'package:small_store_manager/features/reports/domain/report_summary.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';
import 'package:small_store_manager/features/settings/domain/print_settings.dart';

void main() {
  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

  test('paper presets resolve to their configured page dimensions', () {
    final a4 = DocumentTheme.pageFormat(const PrintSettings());
    expect(a4.width, 210 * PdfPageFormat.mm);
    expect(a4.height, 297 * PdfPageFormat.mm);

    final a4Landscape = DocumentTheme.pageFormat(
      const PrintSettings(orientation: PrintPageOrientation.landscape),
    );
    expect(a4Landscape.width, 297 * PdfPageFormat.mm);
    expect(a4Landscape.height, 210 * PdfPageFormat.mm);

    final a5 = DocumentTheme.pageFormat(
      const PrintSettings(paperSize: PrintPaperSize.a5),
    );
    expect(a5.width, 148 * PdfPageFormat.mm);
    expect(a5.height, 210 * PdfPageFormat.mm);

    final a5Landscape = DocumentTheme.pageFormat(
      const PrintSettings(
        paperSize: PrintPaperSize.a5,
        orientation: PrintPageOrientation.landscape,
      ),
    );
    expect(a5Landscape.width, 210 * PdfPageFormat.mm);
    expect(a5Landscape.height, 148 * PdfPageFormat.mm);

    for (final size in [
      (PrintPaperSize.thermal80, 80.0),
      (PrintPaperSize.thermal58, 58.0),
    ]) {
      final format = DocumentTheme.pageFormat(
        PrintSettings(
          paperSize: size.$1,
          orientation: PrintPageOrientation.landscape,
        ),
      );
      expect(format.width, size.$2 * PdfPageFormat.mm);
      expect(format.height, 300 * PdfPageFormat.mm);
    }
  });

  test('margin, font, and density presets change document measurements', () {
    const normal = PrintSettings();
    const compact = PrintSettings(
      fontSize: PrintFontSize.large,
      margins: PrintMarginSize.narrow,
      contentDensity: PrintContentDensity.compact,
    );

    expect(
      DocumentTheme.marginFor(compact),
      lessThan(DocumentTheme.marginFor(normal)),
    );
    expect(
      DocumentTheme.baseFontSizeFor(compact),
      greaterThan(DocumentTheme.baseFontSizeFor(normal)),
    );
    expect(
      DocumentTheme.spacing(compact, 20),
      lessThan(DocumentTheme.spacing(normal, 20)),
    );
  });

  test(
    'all document types use the selected A5 landscape page format',
    () async {
      const settings = PrintSettings(
        paperSize: PrintPaperSize.a5,
        orientation: PrintPageOrientation.landscape,
      );
      final now = DateTime(2026, 10, 11, 12);
      final sale = _sale();
      final purchase = _purchase();
      final documents = [
        await SalesInvoiceDocument.build(
          sale: sale,
          generatedAt: now,
          settings: settings,
        ),
        await PurchaseInvoiceDocument.build(
          purchase: purchase,
          generatedAt: now,
          settings: settings,
        ),
        await ReportDocument.build(
          summary: ReportSummary(
            sales: [sale],
            purchases: [purchase],
            expenses: const [],
            lowStock: const [],
          ),
          filter: const ReportFilter(),
          now: now,
          settings: settings,
        ),
      ];

      for (final document in documents) {
        final bytes = await DocumentService.renderPdf(document);
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
        final format = document.document.pdfPageList.pages.first.pageFormat;
        expect(format.width, 210 * PdfPageFormat.mm);
        expect(format.height, 148 * PdfPageFormat.mm);
      }
    },
  );

  test(
    'thermal sales PDFs wrap Arabic item text and paginate at 58mm width',
    () async {
      final sale = Sale(
        id: 'thermal-sale',
        invoiceNumber: 'INV-THERMAL',
        items: List.generate(
          30,
          (index) => SaleItem(
            productId: 'p$index',
            productName:
                'منتج عربي طويل للاختبار ${index + 1} مع وصف إضافي يلتف على عدة أسطر عند الطباعة الحرارية',
            quantity: 2,
            unitPrice: const Money(1250),
          ),
        ),
        createdAt: DateTime(2026, 10, 11),
        paid: const Money(2500),
        notes: 'ملاحظة طويلة للتحقق من التفاف النص العربي.',
      );
      final document = await SalesInvoiceDocument.build(
        sale: sale,
        generatedAt: DateTime(2026, 10, 11),
        settings: const PrintSettings(
          paperSize: PrintPaperSize.thermal58,
          contentDensity: PrintContentDensity.compact,
        ),
      );

      final bytes = await document.save();
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      expect(document.document.pdfPageList.pages.length, greaterThan(1));
      for (final page in document.document.pdfPageList.pages) {
        expect(page.pageFormat.width, 58 * PdfPageFormat.mm);
        expect(page.pageFormat.height, 300 * PdfPageFormat.mm);
      }
    },
  );
}

Sale _sale() => Sale(
  id: 'settings-sale',
  invoiceNumber: 'INV-SETTINGS',
  customerName: 'عميل تجربة',
  items: const [
    SaleItem(
      productId: 'p1',
      productName: 'شاي بسمتي فاخر',
      quantity: 2,
      unitPrice: Money(250),
      discount: Money(25),
    ),
  ],
  createdAt: DateTime(2026, 10, 11),
  paid: const Money(250),
  notes: 'ملاحظة',
);

Purchase _purchase() => Purchase(
  id: 'settings-purchase',
  invoiceNumber: 'PUR-SETTINGS',
  supplierName: 'مورد تجربة',
  items: const [
    PurchaseItem(
      productId: 'p1',
      productName: 'أرز بسمتي',
      quantity: 2,
      unitCost: Money(200),
    ),
  ],
  createdAt: DateTime(2026, 10, 11),
  paid: const Money(200),
);
