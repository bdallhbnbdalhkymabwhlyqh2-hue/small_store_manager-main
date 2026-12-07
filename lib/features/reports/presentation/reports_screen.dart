import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../../customers/application/customer_providers.dart';
import '../../customers/domain/customer.dart';
import '../../documents/document_actions.dart';
import '../../documents/report_document.dart';
import '../../expenses/application/expense_providers.dart';
import '../../expenses/domain/expense.dart';
import '../../inventory/application/category_providers.dart';
import '../../inventory/application/product_providers.dart';
import '../../inventory/domain/product.dart';
import '../../payments/domain/payment.dart';
import '../../payments/application/payment_balance.dart';
import '../../purchases/application/purchase_providers.dart';
import '../../purchases/domain/purchase.dart';
import '../../sales/application/sales_list_providers.dart';
import '../../sales/domain/sale.dart';
import '../../sales/domain/sale_return_report_entry.dart';
import '../../settings/application/store_profile_providers.dart';
import '../../settings/application/print_settings_providers.dart';
import '../../settings/domain/print_settings.dart';
import '../../suppliers/application/supplier_providers.dart';
import '../../suppliers/domain/supplier.dart';
import '../application/filtered_report_data.dart';
import '../application/report_filter_providers.dart';
import '../application/report_payments_provider.dart';
import '../application/sale_return_report_provider.dart';
import '../domain/report_filter.dart';
import '../domain/report_series.dart';
import '../domain/report_summary.dart';
import 'report_filter_sheet.dart';

/// Reports backed by the app's local, authorized repositories.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  Future<pw.Document>? _docFuture;
  String _fileName = 'report.pdf';

  @override
  Widget build(BuildContext context) {
    ref.listen<ReportFilter>(reportFilterProvider, (previous, next) {
      if (previous != null && previous != next && mounted) {
        setState(() => _docFuture = null);
      }
    });
    final filter = ref.watch(reportFilterProvider);
    final sales = ref.watch(allSalesProvider);
    final purchases = ref.watch(purchasesProvider);
    final expenses = ref.watch(expensesProvider);
    final products = ref.watch(allProductsProvider);
    final categories = ref.watch(categoriesProvider);
    final lowStock = filter.type == ReportType.inventory
        ? ref.watch(lowStockProductsProvider)
        : const AsyncData<List<Product>>(<Product>[]);
    final payments = ref.watch(reportPaymentsProvider);
    final saleReturns = ref.watch(saleReturnReportEntriesProvider);
    final customers = ref.watch(customersProvider(''));
    final suppliers = ref.watch(suppliersProvider(''));
    final now = DateTime.now();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('التقارير'),
          actions: [
            IconButton(
              tooltip: 'فلاتر التقرير',
              icon: Badge(
                isLabelVisible: filter.isActive,
                child: const Icon(Icons.filter_list),
              ),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => const ReportFilterSheet(),
              ),
            ),
            IconButton(
              tooltip: 'تحديث التقارير',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                ref.invalidate(allSalesProvider);
                ref.invalidate(purchasesProvider);
                ref.invalidate(expensesProvider);
                ref.invalidate(reportPaymentsProvider);
                ref.invalidate(saleReturnReportEntriesProvider);
                ref.invalidate(customersProvider(''));
                ref.invalidate(suppliersProvider(''));
                ref.invalidate(allProductsProvider);
                ref.invalidate(lowStockProductsProvider);
              },
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppTheme.screenPadding),
          children: [
            const SyncStatusBanner(),
            const SizedBox(height: 12),
            _ActiveFilterBar(
              filter: filter,
              now: now,
              customers: customers.asData?.value ?? const [],
              suppliers: suppliers.asData?.value ?? const [],
              products: products.asData?.value ?? const [],
              categoryChoices: categories.asData?.value ?? const [],
            ),
            const SizedBox(height: 16),
            _ReportSections(
              selected: filter.type,
              onSelected: (type) => ref
                  .read(reportFilterProvider.notifier)
                  .update((current) => current.copyWith(type: type)),
            ),
            const SizedBox(height: 12),
            if (sales.hasError ||
                purchases.hasError ||
                expenses.hasError ||
                payments.hasError ||
                saleReturns.hasError)
              _ReportState(
                label:
                    'تعذر تحميل بيانات التقرير. تحقق من البيانات المحلية ثم أعد المحاولة.',
                isLoading: false,
              )
            else if (!sales.hasValue ||
                !purchases.hasValue ||
                !expenses.hasValue ||
                !payments.hasValue ||
                !saleReturns.hasValue)
              const _ReportState(
                label: 'جارٍ تحميل بيانات التقرير',
                isLoading: true,
              )
            else if (filter.categoryId != null && products.hasError)
              _ReportState(
                label:
                    'تعذر تحميل فئات المنتجات؛ لا يمكن تطبيق هذا الفلتر الآن.',
                isLoading: false,
              )
            else if (filter.categoryId != null && !products.hasValue)
              const _ReportState(
                label: 'جارٍ تحميل فئات المنتجات',
                isLoading: true,
              )
            else if (filter.type == ReportType.inventory && lowStock.hasError)
              _ReportState(
                label: 'تعذر تحميل بيانات المخزون. أعد المحاولة.',
                isLoading: false,
              )
            else if (filter.type == ReportType.inventory && !lowStock.hasValue)
              const _ReportState(
                label: 'جارٍ تحميل بيانات المخزون',
                isLoading: true,
              )
            else
              _content(
                filter: filter,
                now: now,
                sales: sales.asData!.value,
                purchases: purchases.asData!.value,
                expenses: expenses.asData!.value,
                payments: payments.asData?.value ?? const <Payment>[],
                saleReturns: saleReturns.asData?.value ?? const [],
                categoryProducts: products.asData?.value ?? const <Product>[],
                lowStock: lowStock.asData?.value ?? const <Product>[],
                customers: customers.asData?.value ?? const <Customer>[],
                suppliers: suppliers.asData?.value ?? const <Supplier>[],
                paymentsUnavailable: payments.hasError,
              ),
            if (_docFuture != null) ...[
              const SizedBox(height: 16),
              _DocumentActionsRow(docFuture: _docFuture!, fileName: _fileName),
            ],
          ],
        ),
      ),
    );
  }

  Widget _content({
    required ReportFilter filter,
    required DateTime now,
    required List<Sale> sales,
    required List<Purchase> purchases,
    required List<Expense> expenses,
    required List<Payment> payments,
    required List<SaleReturnReportEntry> saleReturns,
    required List<Product> categoryProducts,
    required List<Product> lowStock,
    required List<Customer> customers,
    required List<Supplier> suppliers,
    required bool paymentsUnavailable,
  }) {
    final categories = <String, String?>{
      for (final product in categoryProducts) product.id: product.categoryId,
    };
    final filtered = ReportFilterApplier.apply(
      filter: filter,
      sales: sales,
      purchases: purchases,
      expenses: expenses,
      payments: payments,
      saleReturns: saleReturns,
      categoryByProductId: categories,
      now: now,
    );
    final filteredLowStock = lowStock.where((product) {
      if (filter.productId != null && product.id != filter.productId) {
        return false;
      }
      if (filter.categoryId != null &&
          product.categoryId != filter.categoryId) {
        return false;
      }
      return true;
    }).toList();
    final summary = ReportSummary(
      sales: filtered.sales,
      purchases: filtered.purchases,
      expenses: filtered.expenses,
      lowStock: filteredLowStock,
      payments: filtered.payments,
      allPayments: payments,
      saleReturns: filtered.saleReturns,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReportSectionContent(
          filter: filter,
          summary: summary,
          filtered: filtered,
          categories: categories,
          partyNames: {
            for (final customer in customers) customer.id: customer.name,
            for (final supplier in suppliers) supplier.id: supplier.name,
          },
          now: now,
          paymentsUnavailable: paymentsUnavailable,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => _export(
            filter: filter,
            now: now,
            summary: summary,
            customers: customers,
            suppliers: suppliers,
            products: categoryProducts,
            sales: sales,
            purchases: purchases,
          ),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('إنشاء ملف التقرير PDF'),
        ),
      ],
    );
  }

  void _export({
    required ReportFilter filter,
    required DateTime now,
    required ReportSummary summary,
    required List<Customer> customers,
    required List<Supplier> suppliers,
    required List<Product> products,
    required List<Sale> sales,
    required List<Purchase> purchases,
  }) {
    final labels = <String, String>{};
    // Names are resolved from local providers without issuing another request.
    for (final customer in customers) {
      labels['customer:${customer.id}'] = customer.name;
    }
    for (final supplier in suppliers) {
      labels['supplier:${supplier.id}'] = supplier.name;
    }
    for (final sale in sales) {
      labels['sale:${sale.id}'] = sale.displayInvoiceNumber;
    }
    for (final purchase in purchases) {
      labels['purchase:${purchase.id}'] = purchase.displayInvoiceNumber;
    }
    for (final product in products) {
      labels['product:${product.id}'] = product.name;
      if (product.categoryId != null) {
        labels.putIfAbsent(
          'category:${product.categoryId}',
          () => product.categoryId!,
        );
      }
    }
    _fileName = ReportDocument.fileName(filter, now);
    setState(() {
      _docFuture = _buildReportDocument(
        summary: summary,
        filter: filter,
        now: now,
        labels: labels,
      );
    });
  }

  Future<pw.Document> _buildReportDocument({
    required ReportSummary summary,
    required ReportFilter filter,
    required DateTime now,
    required Map<String, String> labels,
  }) async {
    final storeFuture = ref.read(storeProfileProvider.notifier).whenReady();
    final settingsFuture = ref.read(printSettingsProvider.notifier).whenReady();
    final store = await storeFuture;
    final printSettings = (await settingsFuture).settingsFor(
      PrintSettingsScope.reports,
    );
    return ReportDocument.build(
      summary: summary,
      filter: filter,
      now: now,
      store: store,
      filterLabels: labels,
      settings: printSettings,
    );
  }
}

class _ReportSections extends StatelessWidget {
  const _ReportSections({required this.selected, required this.onSelected});

  final ReportType selected;
  final ValueChanged<ReportType> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final type in ReportType.values)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: ChoiceChip(
              label: Text(_reportTypeLabel(type)),
              selected: selected == type,
              onSelected: (_) => onSelected(type),
            ),
          ),
      ],
    ),
  );
}

class _ActiveFilterBar extends ConsumerWidget {
  const _ActiveFilterBar({
    required this.filter,
    required this.now,
    required this.customers,
    required this.suppliers,
    required this.products,
    required this.categoryChoices,
  });

  final ReportFilter filter;
  final DateTime now;
  final List<Customer> customers;
  final List<Supplier> suppliers;
  final List<Product> products;
  final List<Category> categoryChoices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = filter.resolveRange(now);
    final rangeText = 'الفترة: ${_fmt(range.start)} — ${_fmt(range.end)}';
    final chips = <(String, VoidCallback)>[];
    if (filter.saleStatus != null) {
      chips.add((
        _saleStatusLabel(filter.saleStatus!),
        () => _clear(ref, (value) => value.copyWith(clearSaleStatus: true)),
      ));
    }
    if (filter.purchaseStatus != null) {
      chips.add((
        _purchaseStatusLabel(filter.purchaseStatus!),
        () => _clear(ref, (value) => value.copyWith(clearPurchaseStatus: true)),
      ));
    }
    if (filter.paymentState != null) {
      chips.add((
        _paymentLabel(filter.paymentState!),
        () => _clear(ref, (value) => value.copyWith(clearPaymentState: true)),
      ));
    }
    if (filter.customerId != null) {
      final name = _nameFor(customers, filter.customerId!) ?? 'عميل غير متاح';
      chips.add((
        'العميل: $name',
        () => _clear(ref, (value) => value.copyWith(clearCustomer: true)),
      ));
    }
    if (filter.supplierId != null) {
      final name = _nameFor(suppliers, filter.supplierId!) ?? 'مورد غير متاح';
      chips.add((
        'المورد: $name',
        () => _clear(ref, (value) => value.copyWith(clearSupplier: true)),
      ));
    }
    if (filter.productId != null) {
      final matches = products.where((item) => item.id == filter.productId);
      final name = matches.isEmpty ? 'منتج غير متاح' : matches.first.name;
      chips.add((
        'المنتج: $name',
        () => _clear(ref, (value) => value.copyWith(clearProduct: true)),
      ));
    }
    if (filter.categoryId != null) {
      var categoryName = filter.categoryId!;
      for (final category in categoryChoices) {
        if (category.id == filter.categoryId) {
          categoryName = category.name;
          break;
        }
      }
      chips.add((
        'الفئة: $categoryName',
        () => _clear(ref, (value) => value.copyWith(clearCategory: true)),
      ));
    }
    if (filter.period == ReportPeriod.custom) {
      chips.add((
        'فترة مخصصة',
        () => _clear(
          ref,
          (value) => value.copyWith(
            period: ReportPeriod.today,
            clearStartDate: true,
            clearEndDate: true,
          ),
        ),
      ));
    } else if (filter.period != ReportPeriod.today) {
      chips.add((
        _periodLabel(filter.period),
        () =>
            _clear(ref, (value) => value.copyWith(period: ReportPeriod.today)),
      ));
    }
    if (filter.type != ReportType.overview) {
      chips.add((
        _reportTypeLabel(filter.type),
        () => _clear(ref, (value) => value.copyWith(type: ReportType.overview)),
      ));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                rangeText,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (filter.isActive)
              TextButton(
                onPressed: () =>
                    ref.read(reportFilterProvider.notifier).reset(),
                child: const Text('مسح الفلاتر'),
              ),
          ],
        ),
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final chip in chips)
                Chip(
                  label: Text(chip.$1),
                  visualDensity: VisualDensity.compact,
                  onDeleted: chip.$2,
                ),
            ],
          ),
        ],
      ],
    );
  }

  static void _clear(
    WidgetRef ref,
    ReportFilter Function(ReportFilter) change,
  ) => ref.read(reportFilterProvider.notifier).update(change);

  static String? _nameFor<T>(List<T> values, String id) {
    for (final value in values) {
      if (value is Customer && value.id == id) return value.name;
      if (value is Supplier && value.id == id) return value.name;
    }
    return null;
  }
}

class _ReportSectionContent extends StatelessWidget {
  const _ReportSectionContent({
    required this.filter,
    required this.summary,
    required this.filtered,
    required this.categories,
    required this.partyNames,
    required this.now,
    required this.paymentsUnavailable,
  });

  final ReportFilter filter;
  final ReportSummary summary;
  final FilteredReportData filtered;
  final Map<String, String?> categories;
  final Map<String, String> partyNames;
  final DateTime now;
  final bool paymentsUnavailable;

  @override
  Widget build(BuildContext context) {
    final range = filter.resolveRange(now);
    final children = <Widget>[
      Text(
        _reportTypeLabel(filter.type),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      _metrics(context),
      const SizedBox(height: 16),
    ];
    if (filter.productId != null || filter.categoryId != null) {
      children.addAll([
        Text(
          'عند تحديد منتج أو فئة، تعرض المجاميع إجمالي الفواتير المطابقة كاملة.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
      ]);
    }
    switch (filter.type) {
      case ReportType.overview:
        children.addAll([
          _dailyChart(
            context,
            'المبيعات حسب الفترة',
            ReportSeries.salesByDay(filtered.sales),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _dailyChart(
            context,
            'صافي المبيعات بعد مردودات مؤكدة',
            ReportSeries.netSalesByDay(filtered.sales, filtered.saleReturns),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _dailyChart(
            context,
            'المشتريات حسب الفترة',
            ReportSeries.purchasesByDay(filtered.purchases),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _dailyChart(
            context,
            'المصروفات حسب الفترة',
            ReportSeries.expensesByDay(filtered.expenses),
            range.start,
            range.end,
          ),
          _paymentDetails(context, summary.payments, partyNames),
          _saleReturnDetails(context, filtered.saleReturns),
        ]);
        break;
      case ReportType.sales:
        children.addAll([
          _dailyChart(
            context,
            'المبيعات حسب الفترة',
            ReportSeries.salesByDay(filtered.sales),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _dailyChart(
            context,
            'صافي المبيعات بعد مردودات مؤكدة',
            ReportSeries.netSalesByDay(filtered.sales, filtered.saleReturns),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          if (paymentsUnavailable)
            const _EmptyReportData(
              label: 'بيانات دفعات العملاء غير متاحة الآن.',
            )
          else
            _categoryChart(
              context,
              'مدفوعات العملاء حسب طريقة الدفع',
              ReportSeries.customerPaymentsByMethod(filtered.payments),
            ),
          const SizedBox(height: 12),
          _categoryChart(
            context,
            'أفضل المنتجات مبيعاً حسب الإيراد',
            ReportSeries.bestSellingProducts(
              filtered.sales,
              productId: filter.productId,
              categoryId: filter.categoryId,
              categoryByProductId: categories,
            ),
          ),
          const SizedBox(height: 12),
          _saleDetails(context, filtered.sales, payments: summary.allPayments),
          _paymentDetails(context, summary.payments, partyNames),
          _saleReturnDetails(context, filtered.saleReturns),
        ]);
        break;
      case ReportType.purchases:
        children.addAll([
          _dailyChart(
            context,
            'المشتريات حسب الفترة',
            ReportSeries.purchasesByDay(filtered.purchases),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _purchaseDetails(
            context,
            filtered.purchases,
            payments: summary.allPayments,
          ),
          _paymentDetails(context, summary.payments, partyNames),
        ]);
        break;
      case ReportType.expenses:
        children.addAll([
          _dailyChart(
            context,
            'المصروفات حسب الفترة',
            ReportSeries.expensesByDay(filtered.expenses),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _expenseDetails(context, filtered.expenses),
        ]);
        break;
      case ReportType.profit:
        children.addAll([
          _dailyChart(
            context,
            'إيرادات المبيعات حسب الفترة',
            ReportSeries.salesByDay(filtered.sales),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _dailyChart(
            context,
            'صافي المبيعات بعد مردودات مؤكدة',
            ReportSeries.netSalesByDay(filtered.sales, filtered.saleReturns),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _dailyChart(
            context,
            'المصروفات حسب الفترة',
            ReportSeries.expensesByDay(filtered.expenses),
            range.start,
            range.end,
          ),
          const SizedBox(height: 12),
          _saleDetails(context, filtered.sales, payments: summary.allPayments),
          _saleReturnDetails(context, filtered.saleReturns),
        ]);
        break;
      case ReportType.inventory:
        children.addAll([
          Text(
            'المخزون المعروض لقطة حالية؛ لا تتغير أرقام المخزون باختيار فترة التقرير.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (summary.lowStock.isEmpty)
            const _EmptyReportData(
              label: 'لا توجد منتجات منخفضة المخزون ضمن الفلاتر.',
            )
          else
            for (final product in summary.lowStock.take(20))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(product.sku ?? product.barcode ?? ''),
                trailing: Text(
                  '${product.stockQuantity} ${product.unit.arabicLabel}',
                ),
              ),
        ]);
        break;
      case ReportType.customerDebt:
        children.addAll([
          Text(
            'المتبقي من فواتير البيع المطابقة للفترة والفلاتر المختارة.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          _saleDetails(
            context,
            filtered.sales,
            payments: summary.allPayments,
            showRemaining: true,
          ),
        ]);
        break;
      case ReportType.supplierBalance:
        children.addAll([
          Text(
            'المتبقي للموردين من فواتير الشراء المطابقة للفترة والفلاتر المختارة.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          _purchaseDetails(
            context,
            filtered.purchases,
            payments: summary.allPayments,
            showRemaining: true,
          ),
        ]);
        break;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _metrics(BuildContext context) {
    final values = switch (filter.type) {
      ReportType.overview => <(String, String)>[
        ('إجمالي المبيعات', _money(summary.salesRevenue)),
        ('مردودات البيع المؤكدة', _money(summary.returnedSalesRevenue)),
        ('صافي المبيعات', _money(summary.netSalesRevenue)),
        ('إجمالي المشتريات', _money(summary.purchasesTotal)),
        ('إجمالي المصروفات', _money(summary.expensesTotal)),
        ('صافي الربح', _money(summary.netProfit)),
        ('ديون العملاء على فواتير الفترة', _money(summary.customerRemaining)),
        (
          'مستحقات الموردين على فواتير الفترة',
          _money(summary.supplierRemaining),
        ),
      ],
      ReportType.sales => <(String, String)>[
        ('إجمالي المبيعات', _money(summary.salesRevenue)),
        ('مردودات البيع المؤكدة', _money(summary.returnedSalesRevenue)),
        ('صافي المبيعات', _money(summary.netSalesRevenue)),
        if (!summary.pendingReturnEstimate.isZero)
          (
            'تقدير مردودات بانتظار المزامنة',
            _money(summary.pendingReturnEstimate),
          ),
        ('عدد فواتير البيع', '${summary.salesCount}'),
        ('المبالغ المحصلة', _money(summary.collected)),
        ('المتبقي على العملاء', _money(summary.customerRemaining)),
      ],
      ReportType.purchases => <(String, String)>[
        ('إجمالي المشتريات', _money(summary.purchasesTotal)),
        ('عدد فواتير الشراء', '${summary.purchasesCount}'),
        ('المدفوع للموردين', _money(summary.supplierPaid)),
        ('المتبقي للموردين', _money(summary.supplierRemaining)),
      ],
      ReportType.expenses => <(String, String)>[
        ('إجمالي المصروفات', _money(summary.expensesTotal)),
        ('عدد المصروفات', '${summary.expenses.length}'),
      ],
      ReportType.profit => <(String, String)>[
        (
          'صافي المبيعات بعد المرتجعات المؤكدة',
          _money(summary.netSalesRevenue),
        ),
        ('تكلفة البضاعة المباعة', _money(summary.costOfGoodsSold)),
        ('إجمالي الربح', _money(summary.grossProfit)),
        ('المصروفات', _money(summary.expensesTotal)),
        ('صافي الربح', _money(summary.netProfit)),
        ('هامش الربح الإجمالي', '${summary.grossMarginPercent}%'),
      ],
      ReportType.inventory => <(String, String)>[
        ('منتجات منخفضة المخزون', '${summary.lowStock.length}'),
      ],
      ReportType.customerDebt => <(String, String)>[
        (
          'المتبقي على العملاء في فواتير الفترة',
          _money(summary.customerRemaining),
        ),
        ('عدد الفواتير المطابقة', '${summary.salesCount}'),
      ],
      ReportType.supplierBalance => <(String, String)>[
        (
          'المتبقي للموردين في فواتير الفترة',
          _money(summary.supplierRemaining),
        ),
        ('عدد الفواتير المطابقة', '${summary.purchasesCount}'),
      ],
    };
    final width = MediaQuery.sizeOf(context).width;
    final tileWidth = (width - (AppTheme.screenPadding * 2) - 8) / 2;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          SizedBox(
            width: tileWidth,
            child: _MetricCard(label: value.$1, value: value.$2),
          ),
      ],
    );
  }

  Widget _dailyChart(
    BuildContext context,
    String title,
    List<TimePoint> source,
    DateTime start,
    DateTime end,
  ) => _DailyBarChart(
    title: title,
    source: source,
    points: ReportSeries.completeRange(source, start: start, end: end),
  );

  Widget _categoryChart(
    BuildContext context,
    String title,
    List<CategoryTotal> totals,
  ) => _CategoryBarChart(title: title, totals: totals);

  Widget _saleDetails(
    BuildContext context,
    List<Sale> sales, {
    List<Payment> payments = const <Payment>[],
    bool showRemaining = false,
  }) => _RecordList(
    title: 'تفاصيل فواتير البيع',
    emptyLabel: 'لا توجد فواتير بيع مطابقة.',
    count: sales.length,
    children: [
      for (final sale in sales.take(50))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            sale.displayInvoiceNumber,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${sale.customerName ?? 'عميل نقدي'} · ${_fmt(sale.createdAt)}\n'
            'المحصل حاليًا ${_money(sale.paid + paymentsAppliedToSale(sale, payments))} · '
            'المتبقي ${_money(outstandingOnSale(sale, payments))}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(
            MoneyFormatter.format(
              (showRemaining ? outstandingOnSale(sale, payments) : sale.total)
                  .units,
            ),
            maxLines: 1,
          ),
        ),
    ],
  );

  Widget _saleReturnDetails(
    BuildContext context,
    List<SaleReturnReportEntry> returns,
  ) => _RecordList(
    title: 'مردودات المبيعات',
    emptyLabel: 'لا توجد مردودات ضمن الفترة المحددة.',
    count: returns.length,
    children: [
      for (final entry in returns.take(50))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('فاتورة ${entry.invoiceNumber}'),
          subtitle: Text(
            '${_fmt(entry.createdAt)} · ${entry.isPending ? 'تقدير محلي غير مؤكد' : 'مردود مؤكد'}',
          ),
          trailing: Text(MoneyFormatter.format(entry.refundAmount.units)),
        ),
    ],
  );

  Widget _paymentDetails(
    BuildContext context,
    List<Payment> payments,
    Map<String, String> partyNames,
  ) => _RecordList(
    title: 'الدفعات المسجلة خلال الفترة',
    emptyLabel: 'لا توجد دفعات لاحقة ضمن الفترة المحددة.',
    count: payments.length,
    children: [
      for (final payment in payments.take(50))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(partyNames[payment.partyId] ?? 'طرف ${payment.partyId}'),
          subtitle: Text(
            '${payment.partyType == PaymentPartyType.customer ? 'تحصيل عميل' : 'سداد مورد'} · '
            '${payment.method.arabicLabel} · ${_fmt(payment.createdAt)}'
            '${payment.saleId != null ? ' · فاتورة ${payment.saleId}' : ''}'
            '${payment.purchaseId != null ? ' · فاتورة ${payment.purchaseId}' : ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(MoneyFormatter.format(payment.amount.units)),
        ),
    ],
  );

  Widget _purchaseDetails(
    BuildContext context,
    List<Purchase> purchases, {
    List<Payment> payments = const <Payment>[],
    bool showRemaining = false,
  }) => _RecordList(
    title: 'تفاصيل فواتير الشراء',
    emptyLabel: 'لا توجد فواتير شراء مطابقة.',
    count: purchases.length,
    children: [
      for (final purchase in purchases.take(50))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            purchase.displayInvoiceNumber,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${purchase.supplierName ?? 'مورد غير محدد'} · ${_fmt(purchase.createdAt)}\n'
            'المدفوع حاليًا ${_money(purchase.paid + paymentsAppliedToPurchase(purchase, payments))} · '
            'المتبقي ${_money(outstandingOnPurchase(purchase, payments))}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(
            MoneyFormatter.format(
              (showRemaining
                      ? outstandingOnPurchase(purchase, payments)
                      : purchase.netTotal)
                  .units,
            ),
            maxLines: 1,
          ),
        ),
    ],
  );

  Widget _expenseDetails(BuildContext context, List<Expense> expenses) =>
      _RecordList(
        title: 'تفاصيل المصروفات',
        emptyLabel: 'لا توجد مصروفات مطابقة.',
        count: expenses.length,
        children: [
          for (final expense in expenses.take(50))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                expense.description ?? expense.category.arabicLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${expense.category.arabicLabel} · ${_fmt(expense.createdAt)}',
              ),
              trailing: Text(MoneyFormatter.format(expense.amount.units)),
            ),
        ],
      );

  static String _money(Money value) => MoneyFormatter.format(value.units);
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );
}

class _DailyBarChart extends StatelessWidget {
  const _DailyBarChart({
    required this.title,
    required this.source,
    required this.points,
  });

  final String title;
  final List<TimePoint> source;
  final List<TimePoint> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (source.isEmpty) {
      return _ChartCard(
        title: title,
        child: const _EmptyReportData(
          label: 'لا توجد بيانات ضمن الفترة المحددة.',
        ),
      );
    }
    final maximum = points.fold<int>(
      0,
      (largest, point) => math.max(largest, point.amount.units),
    );
    final minimum = points.fold<int>(
      0,
      (smallest, point) => math.min(smallest, point.amount.units),
    );
    final minY = minimum < 0 ? minimum * 1.15 : 0.0;
    final maxY = maximum <= 0 ? 1.0 : maximum * 1.15;
    final yInterval = math.max(1.0, (maxY - minY) / 4);
    final viewportWidth = MediaQuery.sizeOf(context).width - 76;
    final chartWidth = math.max(viewportWidth, points.length * 24.0);
    final interval = math.max(1, (points.length / 6).ceil());
    final barColor = theme.colorScheme.primary;
    return _ChartCard(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 220,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: chartWidth,
                child: BarChart(
                  BarChartData(
                    minY: minY,
                    maxY: maxY,
                    alignment: BarChartAlignment.spaceAround,
                    barGroups: [
                      for (var i = 0; i < points.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: points[i].amount.units.toDouble(),
                              color: barColor,
                              width: math.min(
                                15,
                                chartWidth / points.length * .55,
                              ),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ],
                        ),
                    ],
                    gridData: FlGridData(
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: theme.colorScheme.outlineVariant,
                        strokeWidth: .5,
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    barTouchData: BarTouchData(enabled: true),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 48,
                          interval: yInterval,
                          getTitlesWidget: (value, meta) => SideTitleWidget(
                            meta: meta,
                            child: Text(
                              MoneyFormatter.format(value.round()),
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 34,
                          interval: interval.toDouble(),
                          getTitlesWidget: (value, meta) {
                            final index = value.round();
                            if (index < 0 || index >= points.length) {
                              return const SizedBox.shrink();
                            }
                            final date = points[index].date;
                            final label = points.length > 92
                                ? '${date.month}/${date.year % 100}'
                                : '${date.day}/${date.month}';
                            return SideTitleWidget(
                              meta: meta,
                              child: Text(
                                label,
                                style: theme.textTheme.labelSmall,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleAvatar(radius: 4, backgroundColor: barColor),
              const SizedBox(width: 6),
              Text('القيمة بالريال اليمني', style: theme.textTheme.labelSmall),
              if (points.length > 92) ...[
                const SizedBox(width: 12),
                Text('تجميع شهري', style: theme.textTheme.labelSmall),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryBarChart extends StatelessWidget {
  const _CategoryBarChart({required this.title, required this.totals});

  final String title;
  final List<CategoryTotal> totals;

  @override
  Widget build(BuildContext context) {
    final max = totals.fold<int>(
      0,
      (largest, item) => math.max(largest, item.amount.units),
    );
    return _ChartCard(
      title: title,
      child: totals.isEmpty
          ? const _EmptyReportData(label: 'لا توجد بيانات كافية لهذا الرسم.')
          : Column(
              children: [
                for (final item in totals.take(10))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(MoneyFormatter.format(item.amount.units)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: max == 0 ? 0 : item.amount.units / max,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        if (item.count > 0)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              'العدد: ${item.count}',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          child,
        ],
      ),
    ),
  );
}

class _RecordList extends StatelessWidget {
  const _RecordList({
    required this.title,
    required this.emptyLabel,
    required this.count,
    required this.children,
  });

  final String title;
  final String emptyLabel;
  final int count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          if (count == 0)
            _EmptyReportData(label: emptyLabel)
          else ...[
            ...children,
            if (count > children.length)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'يتم عرض أول ${children.length} سجلاً من أصل $count.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ],
      ),
    ),
  );
}

class _EmptyReportData extends StatelessWidget {
  const _EmptyReportData({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(label, style: Theme.of(context).textTheme.bodySmall),
  );
}

class _DocumentActionsRow extends StatelessWidget {
  const _DocumentActionsRow({required this.docFuture, required this.fileName});

  final Future<pw.Document> docFuture;
  final String fileName;

  @override
  Widget build(BuildContext context) => FutureBuilder<pw.Document>(
    future: docFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const _ReportState(
          label: 'تعذر إنشاء ملف التقرير',
          isLoading: false,
        );
      }
      if (!snapshot.hasData) {
        return const _ReportState(
          label: 'جارٍ تجهيز ملف التقرير',
          isLoading: true,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ملف التقرير', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          DocumentActions(document: snapshot.data!, fileName: fileName),
        ],
      );
    },
  );
}

class _ReportState extends StatelessWidget {
  const _ReportState({required this.label, required this.isLoading});

  final String label;
  final bool isLoading;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Row(
        children: [
          if (isLoading)
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(
              Icons.error_outline,
              size: 20,
              color: Theme.of(context).colorScheme.error,
            ),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
        ],
      ),
    ),
  );
}

String _reportTypeLabel(ReportType type) => switch (type) {
  ReportType.overview => 'نظرة عامة',
  ReportType.sales => 'المبيعات',
  ReportType.purchases => 'المشتريات',
  ReportType.expenses => 'المصروفات',
  ReportType.profit => 'الأرباح',
  ReportType.inventory => 'المخزون',
  ReportType.customerDebt => 'ديون العملاء',
  ReportType.supplierBalance => 'مستحقات الموردين',
};

String _periodLabel(ReportPeriod period) => switch (period) {
  ReportPeriod.today => 'اليوم',
  ReportPeriod.yesterday => 'أمس',
  ReportPeriod.last7Days => 'آخر ٧ أيام',
  ReportPeriod.last30Days => 'آخر ٣٠ يوماً',
  ReportPeriod.thisMonth => 'هذا الشهر',
  ReportPeriod.lastMonth => 'الشهر السابق',
  ReportPeriod.custom => 'فترة مخصصة',
};

String _fmt(DateTime value) =>
    '${value.year}/${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}';

String _saleStatusLabel(SaleStatus status) => switch (status) {
  SaleStatus.draft => 'مسودة بيع',
  SaleStatus.completed => 'بيع مكتمل',
  SaleStatus.cancelled => 'بيع ملغى',
};

String _purchaseStatusLabel(PurchaseStatus status) => switch (status) {
  PurchaseStatus.draft => 'شراء مسودة',
  PurchaseStatus.received => 'شراء مستلم',
  PurchaseStatus.cancelled => 'شراء ملغى',
};

String _paymentLabel(PaymentState state) => switch (state) {
  PaymentState.paid => 'مدفوعة',
  PaymentState.partial => 'مدفوعة جزئياً',
  PaymentState.unpaid => 'غير مدفوعة',
};
