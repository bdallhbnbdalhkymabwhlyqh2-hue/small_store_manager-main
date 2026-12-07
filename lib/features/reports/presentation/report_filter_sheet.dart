import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../customers/application/customer_providers.dart';
import '../../inventory/application/category_providers.dart';
import '../../inventory/application/product_providers.dart';
import '../../purchases/domain/purchase.dart';
import '../../sales/domain/sale.dart';
import '../../suppliers/application/supplier_providers.dart';
import '../application/report_filter_providers.dart';
import '../domain/report_filter.dart';

/// Staged editor for date, invoice, payment, and record filters.
class ReportFilterSheet extends ConsumerStatefulWidget {
  const ReportFilterSheet({super.key});

  @override
  ConsumerState<ReportFilterSheet> createState() => _ReportFilterSheetState();
}

class _ReportFilterSheetState extends ConsumerState<ReportFilterSheet> {
  late ReportFilter _draft;
  DateTime? _start;
  DateTime? _end;
  String? _rangeError;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(reportFilterProvider);
    _start = _draft.startDate;
    _end = _draft.endDate;
  }

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customersProvider(''));
    final suppliers = ref.watch(suppliersProvider(''));
    final products = ref.watch(allProductsProvider);
    final categories = ref.watch(categoriesProvider);
    final productOptions = products.whenData(
      (items) => [
        for (final product in items)
          if (product.id.isNotEmpty)
            _PickerChoice(id: product.id, label: product.name),
      ]..sort((a, b) => a.label.compareTo(b.label)),
    );
    final categoryOptions = categories.whenData(
      (items) =>
          items
              .where((item) => item.isActive)
              .map((item) => _PickerChoice(id: item.id, label: item.name))
              .toList()
            ..sort((a, b) => a.label.compareTo(b.label)),
    );

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'فلاتر التقرير',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              Text(
                'الفترة الزمنية',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final period in ReportPeriod.values)
                    ChoiceChip(
                      label: Text(_periodLabel(period)),
                      selected: _draft.period == period,
                      onSelected: (_) => setState(() {
                        _draft = _draft.copyWith(
                          period: period,
                          clearStartDate: period != ReportPeriod.custom,
                          clearEndDate: period != ReportPeriod.custom,
                        );
                        if (period != ReportPeriod.custom) {
                          _start = null;
                          _end = null;
                          _rangeError = null;
                        }
                      }),
                    ),
                ],
              ),
              if (_draft.period == ReportPeriod.custom) _customRange(),
              const SizedBox(height: 16),
              Text(
                'حالة فواتير البيع',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              _saleStatusChips(),
              const SizedBox(height: 16),
              Text(
                'حالة فواتير الشراء',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              _purchaseStatusChips(),
              const SizedBox(height: 16),
              Text(
                'حالة السداد',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              _paymentChips(),
              const SizedBox(height: 16),
              Text(
                'تحديد السجلات',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              _FilterPicker(
                title: 'العميل',
                selectedId: _draft.customerId,
                options: customers.whenData(
                  (items) => [
                    for (final item in items)
                      _PickerChoice(id: item.id, label: item.name),
                  ],
                ),
                onSelected: (id) =>
                    setState(() => _draft = _draft.copyWith(customerId: id)),
                onClear: () => setState(
                  () => _draft = _draft.copyWith(clearCustomer: true),
                ),
                onRetry: () => ref.invalidate(customersProvider('')),
              ),
              _FilterPicker(
                title: 'المورد',
                selectedId: _draft.supplierId,
                options: suppliers.whenData(
                  (items) => [
                    for (final item in items)
                      _PickerChoice(id: item.id, label: item.name),
                  ],
                ),
                onSelected: (id) =>
                    setState(() => _draft = _draft.copyWith(supplierId: id)),
                onClear: () => setState(
                  () => _draft = _draft.copyWith(clearSupplier: true),
                ),
                onRetry: () => ref.invalidate(suppliersProvider('')),
              ),
              _FilterPicker(
                title: 'المنتج',
                selectedId: _draft.productId,
                options: productOptions,
                onSelected: (id) =>
                    setState(() => _draft = _draft.copyWith(productId: id)),
                onClear: () => setState(
                  () => _draft = _draft.copyWith(clearProduct: true),
                ),
                onRetry: () => ref.invalidate(allProductsProvider),
              ),
              _FilterPicker(
                title: 'فئة المنتج',
                selectedId: _draft.categoryId,
                options: categoryOptions,
                onSelected: (id) =>
                    setState(() => _draft = _draft.copyWith(categoryId: id)),
                onClear: () => setState(
                  () => _draft = _draft.copyWith(clearCategory: true),
                ),
                onRetry: () => ref.invalidate(categoriesProvider),
              ),
              const SizedBox(height: 20),
              _actions(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _customRange() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _pickStart,
              child: Text(_start == null ? 'تاريخ البداية' : _fmt(_start!)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: _pickEnd,
              child: Text(_end == null ? 'تاريخ النهاية' : _fmt(_end!)),
            ),
          ),
        ],
      ),
      if (_rangeError != null) ...[
        const SizedBox(height: 6),
        Text(
          _rangeError!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
    ],
  );

  Widget _saleStatusChips() => Wrap(
    spacing: 8,
    children: [
      ChoiceChip(
        label: const Text('الكل'),
        selected: _draft.saleStatus == null,
        onSelected: (_) =>
            setState(() => _draft = _draft.copyWith(clearSaleStatus: true)),
      ),
      for (final status in SaleStatus.values)
        ChoiceChip(
          label: Text(_saleStatusLabel(status)),
          selected: _draft.saleStatus == status,
          onSelected: (_) =>
              setState(() => _draft = _draft.copyWith(saleStatus: status)),
        ),
    ],
  );

  Widget _purchaseStatusChips() => Wrap(
    spacing: 8,
    children: [
      ChoiceChip(
        label: const Text('الكل'),
        selected: _draft.purchaseStatus == null,
        onSelected: (_) =>
            setState(() => _draft = _draft.copyWith(clearPurchaseStatus: true)),
      ),
      for (final status in PurchaseStatus.values)
        ChoiceChip(
          label: Text(_purchaseStatusLabel(status)),
          selected: _draft.purchaseStatus == status,
          onSelected: (_) =>
              setState(() => _draft = _draft.copyWith(purchaseStatus: status)),
        ),
    ],
  );

  Widget _paymentChips() => Wrap(
    spacing: 8,
    children: [
      ChoiceChip(
        label: const Text('الكل'),
        selected: _draft.paymentState == null,
        onSelected: (_) =>
            setState(() => _draft = _draft.copyWith(clearPaymentState: true)),
      ),
      for (final state in PaymentState.values)
        ChoiceChip(
          label: Text(_paymentLabel(state)),
          selected: _draft.paymentState == state,
          onSelected: (_) =>
              setState(() => _draft = _draft.copyWith(paymentState: state)),
        ),
    ],
  );

  Widget _actions() => Row(
    children: [
      Expanded(
        child: OutlinedButton(
          onPressed: () => setState(() {
            _draft = ReportFilter.defaults;
            _start = null;
            _end = null;
            _rangeError = null;
          }),
          child: const Text('إعادة تعيين'),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: FilledButton(
          onPressed: _apply,
          child: const Text('تطبيق الفلاتر'),
        ),
      ),
    ],
  );

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _start ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _start = picked);
  }

  Future<void> _pickEnd() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _end ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _end = picked);
  }

  void _apply() {
    if (_draft.period == ReportPeriod.custom) {
      if (_start == null || _end == null) {
        setState(() => _rangeError = 'اختر تاريخ البداية والنهاية.');
        return;
      }
      if (DateTime(
        _end!.year,
        _end!.month,
        _end!.day,
      ).isBefore(DateTime(_start!.year, _start!.month, _start!.day))) {
        setState(() => _rangeError = 'تاريخ النهاية يسبق تاريخ البداية.');
        return;
      }
      _draft = _draft.copyWith(startDate: _start, endDate: _end);
    }
    ref.read(reportFilterProvider.notifier).set(_draft);
    Navigator.of(context).pop();
  }

  String _fmt(DateTime value) =>
      '${value.year}/${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}';

  static String _periodLabel(ReportPeriod period) => switch (period) {
    ReportPeriod.today => 'اليوم',
    ReportPeriod.yesterday => 'أمس',
    ReportPeriod.last7Days => 'آخر ٧ أيام',
    ReportPeriod.last30Days => 'آخر ٣٠ يوماً',
    ReportPeriod.thisMonth => 'هذا الشهر',
    ReportPeriod.lastMonth => 'الشهر السابق',
    ReportPeriod.custom => 'فترة مخصصة',
  };

  static String _saleStatusLabel(SaleStatus status) => switch (status) {
    SaleStatus.draft => 'مسودة',
    SaleStatus.completed => 'مكتملة',
    SaleStatus.cancelled => 'ملغاة',
  };

  static String _purchaseStatusLabel(PurchaseStatus status) => switch (status) {
    PurchaseStatus.draft => 'مسودة',
    PurchaseStatus.received => 'مستلمة',
    PurchaseStatus.cancelled => 'ملغاة',
  };

  static String _paymentLabel(PaymentState state) => switch (state) {
    PaymentState.paid => 'مدفوعة',
    PaymentState.partial => 'جزئية',
    PaymentState.unpaid => 'غير مدفوعة',
  };
}

class _PickerChoice {
  const _PickerChoice({required this.id, required this.label});

  final String id;
  final String label;
}

class _FilterPicker extends StatelessWidget {
  const _FilterPicker({
    required this.title,
    required this.selectedId,
    required this.options,
    required this.onSelected,
    required this.onClear,
    required this.onRetry,
  });

  final String title;
  final String? selectedId;
  final AsyncValue<List<_PickerChoice>> options;
  final ValueChanged<String> onSelected;
  final VoidCallback onClear;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final values = options.asData?.value ?? const <_PickerChoice>[];
    final selectedItems = values
        .where((item) => item.id == selectedId)
        .toList();
    final selected = selectedItems.isEmpty ? null : selectedItems.first;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(
        selectedId == null ? 'الكل' : (selected?.label ?? selectedId!),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Wrap(
        spacing: 0,
        children: [
          if (selectedId != null)
            IconButton(
              tooltip: 'إزالة فلتر $title',
              onPressed: onClear,
              icon: const Icon(Icons.close),
            ),
          IconButton(
            tooltip: 'اختيار $title',
            onPressed: () => _openPicker(context),
            icon: const Icon(Icons.search),
          ),
        ],
      ),
    );
  }

  Future<void> _openPicker(BuildContext context) async {
    if (options.isLoading) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('جارٍ تحميل الخيارات')));
      return;
    }
    if (options.hasError) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('تعذر تحميل $title'),
          content: const Text(
            'قد تكون البيانات غير متاحة حالياً. أعد المحاولة.',
          ),
          actions: [
            TextButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      return;
    }

    final items = options.asData?.value ?? const <_PickerChoice>[];
    if (items.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('لا توجد خيارات متاحة لـ$title')));
      return;
    }
    final searchController = TextEditingController();
    try {
      final chosen = await showDialog<_PickerChoice>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) {
            final query = searchController.text.trim().toLowerCase();
            final filtered = items
                .where((item) => item.label.toLowerCase().contains(query))
                .toList();
            return AlertDialog(
              title: Text('اختيار $title'),
              content: SizedBox(
                width: 420,
                height: 420,
                child: Column(
                  children: [
                    TextField(
                      controller: searchController,
                      autofocus: true,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'بحث',
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('لا توجد نتائج'))
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final item = filtered[index];
                                return ListTile(
                                  title: Text(item.label),
                                  selected: item.id == selectedId,
                                  onTap: () => Navigator.pop(context, item),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('إلغاء'),
                ),
              ],
            );
          },
        ),
      );
      if (chosen != null) onSelected(chosen.id);
    } finally {
      searchController.dispose();
    }
  }
}
