import 'package:pdf/widgets.dart' as pw;

import '../../core/finance/money.dart';
import '../expenses/domain/expense.dart';
import '../inventory/domain/product.dart';
import '../purchases/domain/purchase.dart';
import '../reports/domain/report_filter.dart';
import '../reports/domain/report_summary.dart';
import '../sales/domain/sale.dart';
import '../sales/domain/sale_return_report_entry.dart';
import '../payments/domain/payment.dart';
import '../settings/domain/store_profile.dart';
import '../settings/domain/print_settings.dart';
import 'document_builder.dart';
import 'document_theme.dart';

/// Builds a report PDF from the exact filtered summary displayed on screen.
/// PDF creation only reads supplied models and never mutates transactions.
class ReportDocument {
  const ReportDocument._();

  static Future<pw.Document> build({
    required ReportSummary summary,
    required ReportFilter filter,
    required DateTime now,
    StoreProfile? store,
    Map<String, String> filterLabels = const <String, String>{},
    PrintSettings settings = PrintSettings.defaults,
  }) async {
    final theme = await DocumentTheme.loadTheme();
    final doc = pw.Document(theme: theme);
    final range = filter.resolveRange(now);
    final filters = _describeFilters(filter, filterLabels);
    final body = <pw.Widget>[
      DocumentBuilder.titleBlock(
        title: _reportTitle(filter.type),
        store: store,
        settings: settings,
      ),
      DocumentBuilder.metadata([
        (
          'الفترة',
          '${DocumentTheme.date(range.start)} — ${DocumentTheme.date(range.end)}',
        ),
        ('تاريخ الإصدار', DocumentTheme.dateTime(now)),
      ], settings: settings),
      if (filters.isNotEmpty) ...[
        pw.SizedBox(height: DocumentTheme.spacing(settings, 6)),
        pw.Text(
          'الفلاتر المطبقة: ${filters.join('، ')}',
          style: DocumentTheme.smallFor(settings),
        ),
      ],
      if ((filter.productId != null || filter.categoryId != null) &&
          filter.type != ReportType.inventory) ...[
        pw.SizedBox(height: DocumentTheme.spacing(settings, 6)),
        pw.Text(
          'المجاميع المالية تشمل إجمالي كل فاتورة احتوت على المنتج أو الفئة المحددة.',
          style: DocumentTheme.smallFor(settings),
        ),
      ],
      if (filter.type == ReportType.inventory) ...[
        pw.SizedBox(height: DocumentTheme.spacing(settings, 6)),
        pw.Text(
          'المخزون لقطة حالية؛ الفترة المحددة لا تغير أرصدة المخزون.',
          style: DocumentTheme.smallFor(settings),
        ),
      ],
      pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
      DocumentBuilder.sectionHeading('الملخص', settings: settings),
      DocumentBuilder.totals(
        _summaryRows(summary, filter.type),
        emphasizedIndices: _emphasizedIndices(filter.type, settings),
        settings: settings,
      ),
      pw.SizedBox(height: DocumentTheme.spacing(settings, 14)),
      ..._detailSections(summary, filter.type, settings, filterLabels),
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
          'تقرير ${_reportTitle(filter.type)}',
          pageNumber: context.pageNumber,
          pageCount: context.pagesCount,
          settings: settings,
        ),
        build: (context) => body,
      ),
    );
    return doc;
  }

  static String fileName(ReportFilter filter, DateTime now) {
    final range = filter.resolveRange(now);
    final start =
        '${range.start.year}-${range.start.month.toString().padLeft(2, '0')}';
    return 'report_${filter.type.name}_$start.pdf';
  }

  static List<(String, String)> _summaryRows(
    ReportSummary summary,
    ReportType type,
  ) => switch (type) {
    ReportType.overview => [
      ('إجمالي المبيعات', DocumentTheme.yer(summary.salesRevenue.units)),
      (
        'مردودات البيع المؤكدة',
        DocumentTheme.yer(summary.returnedSalesRevenue.units),
      ),
      ('صافي المبيعات', DocumentTheme.yer(summary.netSalesRevenue.units)),
      ('عدد فواتير البيع', '${summary.salesCount}'),
      ('إجمالي المشتريات', DocumentTheme.yer(summary.purchasesTotal.units)),
      ('عدد فواتير الشراء', '${summary.purchasesCount}'),
      ('إجمالي المصروفات', DocumentTheme.yer(summary.expensesTotal.units)),
      ('صافي الربح', DocumentTheme.yer(summary.netProfit.units)),
      ('التحصيلات خلال الفترة', DocumentTheme.yer(summary.collected.units)),
      (
        'المتبقي على العملاء في فواتير الفترة',
        DocumentTheme.yer(summary.customerRemaining.units),
      ),
      (
        'المتبقي للموردين في فواتير الفترة',
        DocumentTheme.yer(summary.supplierRemaining.units),
      ),
    ],
    ReportType.sales => [
      ('إجمالي المبيعات', DocumentTheme.yer(summary.salesRevenue.units)),
      (
        'مردودات البيع المؤكدة',
        DocumentTheme.yer(summary.returnedSalesRevenue.units),
      ),
      ('صافي المبيعات', DocumentTheme.yer(summary.netSalesRevenue.units)),
      ('عدد فواتير البيع', '${summary.salesCount}'),
      ('المبالغ المحصلة', DocumentTheme.yer(summary.collected.units)),
      (
        'المتبقي على العملاء',
        DocumentTheme.yer(summary.customerRemaining.units),
      ),
    ],
    ReportType.purchases => [
      ('إجمالي المشتريات', DocumentTheme.yer(summary.purchasesTotal.units)),
      ('عدد فواتير الشراء', '${summary.purchasesCount}'),
      ('المدفوع للموردين', DocumentTheme.yer(summary.supplierPaid.units)),
      ('المتبقي للموردين', DocumentTheme.yer(summary.supplierRemaining.units)),
    ],
    ReportType.expenses => [
      ('إجمالي المصروفات', DocumentTheme.yer(summary.expensesTotal.units)),
      ('عدد المصروفات', '${summary.expenses.length}'),
    ],
    ReportType.profit => [
      (
        'صافي المبيعات بعد المرتجعات المؤكدة',
        DocumentTheme.yer(summary.netSalesRevenue.units),
      ),
      (
        'تكلفة البضاعة المباعة',
        DocumentTheme.yer(summary.costOfGoodsSold.units),
      ),
      ('إجمالي الربح', DocumentTheme.yer(summary.grossProfit.units)),
      ('المصروفات', DocumentTheme.yer(summary.expensesTotal.units)),
      ('صافي الربح', DocumentTheme.yer(summary.netProfit.units)),
      ('هامش الربح الإجمالي', '${summary.grossMarginPercent}%'),
    ],
    ReportType.inventory => [
      ('عدد المنتجات منخفضة المخزون', '${summary.lowStock.length}'),
    ],
    ReportType.customerDebt => [
      (
        'المتبقي على العملاء في فواتير الفترة',
        DocumentTheme.yer(summary.customerRemaining.units),
      ),
      ('عدد فواتير البيع المطابقة', '${summary.salesCount}'),
    ],
    ReportType.supplierBalance => [
      (
        'المتبقي للموردين في فواتير الفترة',
        DocumentTheme.yer(summary.supplierRemaining.units),
      ),
      ('عدد فواتير الشراء المطابقة', '${summary.purchasesCount}'),
    ],
  };

  static List<pw.Widget> _detailSections(
    ReportSummary summary,
    ReportType type,
    PrintSettings settings,
    Map<String, String> filterLabels,
  ) => switch (type) {
    ReportType.overview => [
      ..._salesTable(summary.sales, settings, summary.allPayments),
      ..._saleReturnTable(summary.saleReturns, settings),
      ..._paymentTable(summary, filterLabels, settings),
      pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
      ..._purchaseTable(summary.purchases, settings, summary.allPayments),
      pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
      ..._expenseTable(summary.expenses, settings),
    ],
    ReportType.sales || ReportType.profit || ReportType.customerDebt => [
      ..._salesTable(summary.sales, settings, summary.allPayments),
      ..._saleReturnTable(summary.saleReturns, settings),
      ..._paymentTable(summary, filterLabels, settings),
    ],
    ReportType.purchases || ReportType.supplierBalance => [
      ..._purchaseTable(summary.purchases, settings, summary.allPayments),
      ..._paymentTable(summary, filterLabels, settings),
    ],
    ReportType.expenses => [..._expenseTable(summary.expenses, settings)],
    ReportType.inventory => [..._inventoryTable(summary.lowStock, settings)],
  };

  static List<pw.Widget> _saleReturnTable(
    List<SaleReturnReportEntry> entries,
    PrintSettings settings,
  ) {
    if (entries.isEmpty) return const <pw.Widget>[];
    final rows = <List<String>>[
      for (final entry in entries)
        <String>[
          DocumentTheme.date(entry.createdAt),
          entry.invoiceNumber,
          DocumentTheme.yer(entry.refundAmount.units),
          entry.isPending ? 'تقدير غير مؤكد' : 'مؤكد',
        ],
    ];
    final thermalRows = <List<(String, String)>>[
      for (final entry in entries)
        <(String, String)>[
          ('التاريخ', DocumentTheme.date(entry.createdAt)),
          ('الفاتورة', entry.invoiceNumber),
          ('المبلغ', DocumentTheme.yer(entry.refundAmount.units)),
          ('الحالة', entry.isPending ? 'تقدير غير مؤكد' : 'مؤكد'),
        ],
    ];
    return _tableSection(
      'مردودات المبيعات',
      rows,
      const ['التاريخ', 'الفاتورة', 'المبلغ', 'الحالة'],
      const [2, 3, 2, 2],
      'لا توجد مردودات ضمن الفترة.',
      settings,
      thermalRows: thermalRows,
    );
  }

  static List<pw.Widget> _paymentTable(
    ReportSummary summary,
    Map<String, String> labels,
    PrintSettings settings,
  ) {
    if (summary.payments.isEmpty) return const <pw.Widget>[];
    final sales = {for (final item in summary.sales) item.id: item};
    final purchases = {for (final item in summary.purchases) item.id: item};
    final rows = <List<String>>[
      for (final payment in summary.payments)
        <String>[
          DocumentTheme.date(payment.createdAt),
          labels['${payment.partyType == PaymentPartyType.customer ? 'customer' : 'supplier'}:${payment.partyId}'] ??
              payment.partyId,
          payment.partyType == PaymentPartyType.customer ? 'تحصيل' : 'سداد',
          payment.method.arabicLabel,
          payment.saleId == null
              ? (payment.purchaseId == null
                    ? 'على الحساب'
                    : labels['purchase:${payment.purchaseId}'] ??
                          purchases[payment.purchaseId]?.displayInvoiceNumber ??
                          payment.purchaseId!)
              : labels['sale:${payment.saleId}'] ??
                    sales[payment.saleId]?.displayInvoiceNumber ??
                    payment.saleId!,
          DocumentTheme.yer(payment.amount.units),
        ],
    ];
    final thermalRows = <List<(String, String)>>[
      for (final payment in summary.payments)
        <(String, String)>[
          ('التاريخ', DocumentTheme.date(payment.createdAt)),
          (
            'الطرف',
            labels['${payment.partyType == PaymentPartyType.customer ? 'customer' : 'supplier'}:${payment.partyId}'] ??
                payment.partyId,
          ),
          (
            'النوع',
            payment.partyType == PaymentPartyType.customer ? 'تحصيل' : 'سداد',
          ),
          ('الوسيلة', payment.method.arabicLabel),
          (
            'الفاتورة',
            payment.saleId == null
                ? (payment.purchaseId == null
                      ? 'على الحساب'
                      : labels['purchase:${payment.purchaseId}'] ??
                            purchases[payment.purchaseId]
                                ?.displayInvoiceNumber ??
                            payment.purchaseId!)
                : labels['sale:${payment.saleId}'] ??
                      sales[payment.saleId]?.displayInvoiceNumber ??
                      payment.saleId!,
          ),
          ('المبلغ', DocumentTheme.yer(payment.amount.units)),
        ],
    ];
    return _tableSection(
      'الدفعات اللاحقة خلال الفترة',
      rows,
      const ['التاريخ', 'الطرف', 'النوع', 'الوسيلة', 'الفاتورة', 'المبلغ'],
      const [2, 3, 2, 3, 3, 2],
      'لا توجد دفعات لاحقة ضمن الفترة.',
      settings,
      thermalRows: thermalRows,
    );
  }

  static Money _saleCollected(Sale sale, List<Payment> payments) =>
      sale.paid +
      payments
          .where(
            (payment) =>
                payment.partyType == PaymentPartyType.customer &&
                payment.saleId == sale.id,
          )
          .fold(Money.zero, (sum, payment) => sum + payment.amount);

  static Money _saleRemaining(Sale sale, List<Payment> payments) => Money(
    (sale.total.units - _saleCollected(sale, payments).units).clamp(
      0,
      sale.total.units,
    ),
  );

  static Money _purchasePaid(Purchase purchase, List<Payment> payments) =>
      purchase.paid +
      payments
          .where(
            (payment) =>
                payment.partyType == PaymentPartyType.supplier &&
                payment.purchaseId == purchase.id,
          )
          .fold(Money.zero, (sum, payment) => sum + payment.amount);

  static Money _purchaseRemaining(Purchase purchase, List<Payment> payments) =>
      Money(
        (purchase.netTotal.units - _purchasePaid(purchase, payments).units)
            .clamp(0, purchase.netTotal.units),
      );

  static List<pw.Widget> _salesTable(
    List<Sale> sales,
    PrintSettings settings,
    List<Payment> payments,
  ) {
    final showCustomer = settings.showCustomerInformation;
    final rows = <List<String>>[
      for (final sale in sales)
        <String>[
          sale.displayInvoiceNumber,
          DocumentTheme.date(sale.createdAt),
          if (showCustomer) sale.customerName ?? 'عميل نقدي',
          DocumentTheme.yer(sale.total.units),
          DocumentTheme.yer(_saleCollected(sale, payments).units),
          DocumentTheme.yer(_saleRemaining(sale, payments).units),
        ],
    ];
    final thermalRows = <List<(String, String)>>[
      for (final sale in sales)
        <(String, String)>[
          ('رقم الفاتورة', sale.displayInvoiceNumber),
          ('التاريخ', DocumentTheme.date(sale.createdAt)),
          if (showCustomer) ('العميل', sale.customerName ?? 'عميل نقدي'),
          ('الإجمالي', DocumentTheme.yer(sale.total.units)),
          ('المدفوع', DocumentTheme.yer(_saleCollected(sale, payments).units)),
          ('المتبقي', DocumentTheme.yer(_saleRemaining(sale, payments).units)),
        ],
    ];
    return _tableSection(
      'تفاصيل فواتير البيع',
      rows,
      [
        'رقم الفاتورة',
        'التاريخ',
        if (showCustomer) 'العميل',
        'الإجمالي',
        'المدفوع',
        'المتبقي',
      ],
      showCustomer ? const [3, 2, 3, 2, 2, 2] : const [3, 2, 2, 2, 2],
      'لا توجد فواتير بيع مطابقة.',
      settings,
      thermalRows: thermalRows,
    );
  }

  static List<pw.Widget> _purchaseTable(
    List<Purchase> purchases,
    PrintSettings settings,
    List<Payment> payments,
  ) {
    final showSupplier = settings.showSupplierInformation;
    final rows = <List<String>>[
      for (final purchase in purchases)
        <String>[
          purchase.displayInvoiceNumber,
          DocumentTheme.date(purchase.createdAt),
          if (showSupplier) purchase.supplierName ?? 'مورد غير محدد',
          DocumentTheme.yer(purchase.total.units),
          DocumentTheme.yer(_purchasePaid(purchase, payments).units),
          DocumentTheme.yer(_purchaseRemaining(purchase, payments).units),
        ],
    ];
    final thermalRows = <List<(String, String)>>[
      for (final purchase in purchases)
        <(String, String)>[
          ('رقم الفاتورة', purchase.displayInvoiceNumber),
          ('التاريخ', DocumentTheme.date(purchase.createdAt)),
          if (showSupplier) ('المورد', purchase.supplierName ?? 'غير محدد'),
          ('الإجمالي', DocumentTheme.yer(purchase.total.units)),
          (
            'المدفوع',
            DocumentTheme.yer(_purchasePaid(purchase, payments).units),
          ),
          (
            'المتبقي',
            DocumentTheme.yer(_purchaseRemaining(purchase, payments).units),
          ),
        ],
    ];
    return _tableSection(
      'تفاصيل فواتير الشراء',
      rows,
      [
        'رقم الفاتورة',
        'التاريخ',
        if (showSupplier) 'المورد',
        'الإجمالي',
        'المدفوع',
        'المتبقي',
      ],
      showSupplier ? const [3, 2, 3, 2, 2, 2] : const [3, 2, 2, 2, 2],
      'لا توجد فواتير شراء مطابقة.',
      settings,
      thermalRows: thermalRows,
    );
  }

  static List<pw.Widget> _expenseTable(
    List<Expense> expenses,
    PrintSettings settings,
  ) {
    final rows = <List<String>>[
      for (final expense in expenses)
        <String>[
          DocumentTheme.date(expense.createdAt),
          expense.description ?? expense.category.arabicLabel,
          expense.category.arabicLabel,
          DocumentTheme.yer(expense.amount.units),
        ],
    ];
    final thermalRows = <List<(String, String)>>[
      for (final expense in expenses)
        <(String, String)>[
          ('التاريخ', DocumentTheme.date(expense.createdAt)),
          ('البيان', expense.description ?? expense.category.arabicLabel),
          ('الفئة', expense.category.arabicLabel),
          ('المبلغ', DocumentTheme.yer(expense.amount.units)),
        ],
    ];
    return _tableSection(
      'تفاصيل المصروفات',
      rows,
      const ['التاريخ', 'البيان', 'الفئة', 'المبلغ'],
      const [2, 5, 3, 2],
      'لا توجد مصروفات مطابقة.',
      settings,
      thermalRows: thermalRows,
    );
  }

  static List<pw.Widget> _inventoryTable(
    List<Product> products,
    PrintSettings settings,
  ) {
    final rows = <List<String>>[
      for (final product in products)
        <String>[
          product.name,
          product.sku ?? product.barcode ?? '—',
          '${product.stockQuantity} ${product.unit.arabicLabel}',
          '${product.reorderLevel}',
        ],
    ];
    final thermalRows = <List<(String, String)>>[
      for (final product in products)
        <(String, String)>[
          ('المنتج', product.name),
          ('SKU / باركود', product.sku ?? product.barcode ?? '—'),
          ('المتوفر', '${product.stockQuantity} ${product.unit.arabicLabel}'),
          ('حد إعادة الطلب', '${product.reorderLevel}'),
        ],
    ];
    return _tableSection(
      'منتجات منخفضة المخزون',
      rows,
      const ['المنتج', 'SKU / باركود', 'المتوفر', 'حد إعادة الطلب'],
      const [5, 3, 2, 2],
      'لا توجد منتجات منخفضة المخزون مطابقة.',
      settings,
      thermalRows: thermalRows,
    );
  }

  static List<pw.Widget> _tableSection(
    String title,
    List<List<String>> rows,
    List<String> headers,
    List<int> widths,
    String emptyLabel,
    PrintSettings settings, {
    required List<List<(String, String)>> thermalRows,
  }) => <pw.Widget>[
    DocumentBuilder.sectionHeading(title, settings: settings),
    if (rows.isEmpty)
      pw.Text(emptyLabel, style: DocumentTheme.baseFor(settings))
    else if (DocumentTheme.isThermal(settings))
      for (final record in thermalRows)
        DocumentBuilder.stackedRecord(record, settings: settings)
    else
      DocumentBuilder.itemsTable(
        headers: headers,
        rows: rows,
        widths: widths,
        aligns: List<pw.Alignment>.filled(
          headers.length,
          pw.Alignment.centerRight,
        ),
        settings: settings,
      ),
    pw.SizedBox(height: DocumentTheme.spacing(settings, 12)),
  ];

  static Set<int> _emphasizedIndices(ReportType type, PrintSettings settings) {
    final indices = <int>{};
    final finalTotalIndex = switch (type) {
      ReportType.overview => 5,
      ReportType.sales ||
      ReportType.purchases ||
      ReportType.expenses ||
      ReportType.customerDebt ||
      ReportType.supplierBalance => 0,
      ReportType.profit => 4,
      ReportType.inventory => null,
    };
    if (settings.emphasizeFinalTotal && finalTotalIndex != null) {
      indices.add(finalTotalIndex);
    }
    if (settings.emphasizePaidAmount) {
      if (type == ReportType.sales) indices.add(2);
      if (type == ReportType.purchases) indices.add(2);
    }
    if (settings.emphasizeRemainingBalance) {
      final remainingIndices = switch (type) {
        ReportType.overview => [6, 7],
        ReportType.sales || ReportType.purchases => [3],
        ReportType.customerDebt || ReportType.supplierBalance => [0],
        ReportType.expenses ||
        ReportType.profit ||
        ReportType.inventory => const <int>[],
      };
      indices.addAll(remainingIndices);
    }
    return indices;
  }

  static List<String> _describeFilters(
    ReportFilter filter,
    Map<String, String> labels,
  ) => [
    if (filter.saleStatus != null)
      'حالة البيع: ${_saleStatus(filter.saleStatus!)}',
    if (filter.purchaseStatus != null)
      'حالة الشراء: ${_purchaseStatus(filter.purchaseStatus!)}',
    if (filter.paymentState != null)
      'السداد: ${_payment(filter.paymentState!)}',
    if (filter.customerId != null)
      'العميل: ${labels['customer:${filter.customerId}'] ?? 'محدد'}',
    if (filter.supplierId != null)
      'المورد: ${labels['supplier:${filter.supplierId}'] ?? 'محدد'}',
    if (filter.productId != null)
      'المنتج: ${labels['product:${filter.productId}'] ?? 'محدد'}',
    if (filter.categoryId != null)
      'الفئة: ${labels['category:${filter.categoryId}'] ?? 'محددة'}',
  ];

  static String _reportTitle(ReportType type) => switch (type) {
    ReportType.overview => 'نظرة عامة',
    ReportType.sales => 'المبيعات',
    ReportType.purchases => 'المشتريات',
    ReportType.expenses => 'المصروفات',
    ReportType.profit => 'الأرباح',
    ReportType.inventory => 'المخزون',
    ReportType.customerDebt => 'ديون العملاء',
    ReportType.supplierBalance => 'مستحقات الموردين',
  };

  static String _saleStatus(SaleStatus status) => switch (status) {
    SaleStatus.draft => 'مسودة',
    SaleStatus.completed => 'مكتملة',
    SaleStatus.cancelled => 'ملغاة',
  };

  static String _purchaseStatus(PurchaseStatus status) => switch (status) {
    PurchaseStatus.draft => 'مسودة',
    PurchaseStatus.received => 'مستلمة',
    PurchaseStatus.cancelled => 'ملغاة',
  };

  static String _payment(PaymentState state) => switch (state) {
    PaymentState.paid => 'مدفوعة',
    PaymentState.partial => 'جزئية',
    PaymentState.unpaid => 'غير مدفوعة',
  };
}
