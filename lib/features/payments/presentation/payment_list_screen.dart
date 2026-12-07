import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/money.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/local_id.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../../customers/application/customer_providers.dart';
import '../../customers/domain/customer.dart';
import '../../purchases/application/purchase_providers.dart';
import '../../purchases/domain/purchase.dart';
import '../../sales/application/sales_list_providers.dart';
import '../../sales/domain/sale.dart';
import '../../suppliers/application/supplier_providers.dart';
import '../../suppliers/domain/supplier.dart';
import '../application/payment_balance.dart';
import '../application/payment_providers.dart';
import '../domain/payment.dart';

/// Offline-first payment register for customer collections and supplier payouts.
class PaymentListScreen extends ConsumerStatefulWidget {
  const PaymentListScreen({super.key});

  @override
  ConsumerState<PaymentListScreen> createState() => _PaymentListScreenState();
}

class _PaymentListScreenState extends ConsumerState<PaymentListScreen> {
  final _search = TextEditingController();
  String _query = '';
  PaymentPartyType? _partyFilter;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _addPayment() async {
    final result = await Navigator.of(context).push<Payment>(
      MaterialPageRoute<Payment>(builder: (_) => const PaymentFormScreen()),
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('حُفظت الدفعة محليًا؛ حالة المزامنة ظاهرة في السجل.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final payments = ref.watch(allPaymentsProvider);
    final pending = ref.watch(pendingPaymentIdsProvider);
    final customers = ref.watch(customersProvider(''));
    final suppliers = ref.watch(suppliersProvider(''));
    final sales = ref.watch(allSalesProvider);
    final purchases = ref.watch(purchasesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('الدفعات والتحصيلات'),
        actions: [
          IconButton(
            tooltip: 'مزامنة الآن',
            onPressed: () =>
                unawaited(ref.read(syncControllerProvider.notifier).syncNow()),
            icon: const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: 'تحديث السجل',
            onPressed: () {
              ref.invalidate(allPaymentsProvider);
              ref.invalidate(pendingPaymentIdsProvider);
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addPayment,
        icon: const Icon(Icons.add),
        label: const Text('تسجيل دفعة'),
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
                hintText: 'ابحث عن طرف أو فاتورة أو ملاحظة',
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
                _filterChip('الكل', null),
                _filterChip('تحصيلات العملاء', PaymentPartyType.customer),
                _filterChip('مدفوعات الموردين', PaymentPartyType.supplier),
              ],
            ),
          ),
          Expanded(
            child: payments.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _FailureState(
                message: '$error',
                onRetry: () => ref.invalidate(allPaymentsProvider),
              ),
              data: (items) {
                final customerNames = {
                  for (final item
                      in customers.asData?.value ?? const <Customer>[])
                    item.id: item.name,
                };
                final supplierNames = {
                  for (final item
                      in suppliers.asData?.value ?? const <Supplier>[])
                    item.id: item.name,
                };
                final invoiceNames = <String, String>{
                  for (final sale in sales.asData?.value ?? const <Sale>[])
                    sale.id: sale.displayInvoiceNumber,
                  for (final purchase
                      in purchases.asData?.value ?? const <Purchase>[])
                    purchase.id: purchase.displayInvoiceNumber,
                };
                final filtered = items.where((payment) {
                  if (_partyFilter != null &&
                      payment.partyType != _partyFilter) {
                    return false;
                  }
                  if (_query.isEmpty) return true;
                  final party = payment.partyType == PaymentPartyType.customer
                      ? customerNames[payment.partyId]
                      : supplierNames[payment.partyId];
                  final invoiceId = payment.saleId ?? payment.purchaseId;
                  final haystack = <String?>[
                    party,
                    invoiceId == null ? null : invoiceNames[invoiceId],
                    payment.notes,
                    payment.method.arabicLabel,
                    payment.id,
                  ].whereType<String>().join(' ').toLowerCase();
                  return haystack.contains(_query);
                }).toList();
                if (filtered.isEmpty) {
                  return EmptyState(
                    title: items.isEmpty
                        ? 'لا توجد دفعات مسجلة'
                        : 'لا توجد نتائج',
                    message: items.isEmpty
                        ? 'سجّل تحصيلًا من عميل أو دفعة لمورد لتظهر هنا.'
                        : 'عدّل البحث أو مرشح نوع الدفعة.',
                    icon: Icons.payments_outlined,
                    action: items.isEmpty
                        ? FilledButton.icon(
                            onPressed: _addPayment,
                            icon: const Icon(Icons.add),
                            label: const Text('تسجيل دفعة'),
                          )
                        : null,
                  );
                }
                final pendingIds = pending.asData?.value ?? const <String>{};
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppTheme.screenPadding,
                    8,
                    AppTheme.screenPadding,
                    96,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final payment = filtered[index];
                    final isCustomer =
                        payment.partyType == PaymentPartyType.customer;
                    final party = isCustomer
                        ? customerNames[payment.partyId]
                        : supplierNames[payment.partyId];
                    final invoiceId = payment.saleId ?? payment.purchaseId;
                    final invoice = invoiceId == null
                        ? null
                        : invoiceNames[invoiceId];
                    final syncLabel = pending.hasError
                        ? 'تعذر التحقق من حالة المزامنة'
                        : pending.isLoading
                        ? 'جارٍ التحقق من حالة المزامنة'
                        : pendingIds.contains(payment.id)
                        ? 'محفوظة محليًا · بانتظار المزامنة'
                        : 'تم تأكيد المزامنة';
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Icon(
                            isCustomer ? Icons.call_received : Icons.call_made,
                          ),
                        ),
                        title: Text(party ?? 'طرف ${payment.partyId}'),
                        subtitle: Text(
                          [
                            isCustomer ? 'تحصيل عميل' : 'سداد مورد',
                            if (invoice != null) 'فاتورة $invoice',
                            payment.method.arabicLabel,
                            _date(payment.createdAt),
                            if (payment.notes?.isNotEmpty == true)
                              payment.notes!,
                            syncLabel,
                          ].join(' · '),
                        ),
                        isThreeLine: true,
                        trailing: Text(
                          MoneyFormatter.format(payment.amount.units),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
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

  Widget _filterChip(String label, PaymentPartyType? value) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: _partyFilter == value,
      onSelected: (_) => setState(() => _partyFilter = value),
    ),
  );
}

/// Payment registration form bound to the existing local repository and queue.
class PaymentFormScreen extends ConsumerStatefulWidget {
  const PaymentFormScreen({
    super.key,
    this.initialPartyType,
    this.initialPartyId,
  });

  final PaymentPartyType? initialPartyType;
  final String? initialPartyId;

  @override
  ConsumerState<PaymentFormScreen> createState() => _PaymentFormScreenState();
}

class _PaymentFormScreenState extends ConsumerState<PaymentFormScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  late PaymentPartyType _partyType;
  PaymentMethod _method = PaymentMethod.cash;
  String? _partyId;
  String _invoiceId = '';
  DateTime _date = DateTime.now();
  bool _saving = false;
  String? _error;
  String? _candidateId;

  @override
  void initState() {
    super.initState();
    _partyType = widget.initialPartyType ?? PaymentPartyType.customer;
    _partyId = widget.initialPartyId;
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _changed() => _candidateId = null;

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customersProvider(''));
    final suppliers = ref.watch(suppliersProvider(''));
    final sales = ref.watch(allSalesProvider);
    final purchases = ref.watch(purchasesProvider);
    final payments = ref.watch(allPaymentsProvider);
    final balanceDataFailed =
        sales.hasError || purchases.hasError || payments.hasError;
    final balanceDataReady =
        !balanceDataFailed &&
        sales.hasValue &&
        purchases.hasValue &&
        payments.hasValue;
    final partyAsync = _partyType == PaymentPartyType.customer
        ? customers
        : suppliers;
    final saleRows = sales.asData?.value ?? const <Sale>[];
    final purchaseRows = purchases.asData?.value ?? const <Purchase>[];
    final paymentRows = payments.asData?.value ?? const <Payment>[];
    final invoiceOptions = _invoiceOptions(
      sales: saleRows,
      purchases: purchaseRows,
      payments: paymentRows,
    );
    if (!invoiceOptions.any((option) => option.id == _invoiceId)) {
      _invoiceId = '';
    }
    final maxAmount = _maximumAllowed(
      sales: saleRows,
      purchases: purchaseRows,
      payments: paymentRows,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('تسجيل دفعة')),
      body: ListView(
        padding: const EdgeInsets.all(AppTheme.screenPadding),
        children: [
          const Card(
            child: ListTile(
              leading: Icon(Icons.offline_pin_outlined),
              title: Text('حفظ محلي مع مزامنة لاحقة'),
              subtitle: Text('لن تتغير الدفعة الأولية المسجلة في الفاتورة.'),
            ),
          ),
          if (!balanceDataReady)
            Card(
              child: ListTile(
                leading: balanceDataFailed
                    ? const Icon(Icons.error_outline)
                    : const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                title: Text(
                  balanceDataFailed
                      ? 'تعذر تحميل الأرصدة المحلية'
                      : 'جارٍ تحميل الأرصدة المحلية',
                ),
                subtitle: Text(
                  balanceDataFailed
                      ? 'أعد المحاولة قبل تسجيل الدفعة حتى لا يعتمد التحقق على بيانات ناقصة.'
                      : 'سيتاح الحفظ بعد قراءة الفواتير والدفعات السابقة.',
                ),
                trailing: balanceDataFailed
                    ? IconButton(
                        tooltip: 'إعادة المحاولة',
                        onPressed: () {
                          ref.invalidate(allSalesProvider);
                          ref.invalidate(purchasesProvider);
                          ref.invalidate(allPaymentsProvider);
                        },
                        icon: const Icon(Icons.refresh),
                      )
                    : null,
              ),
            ),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(_error!),
              ),
            ),
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<PaymentPartyType>(
                  initialValue: _partyType,
                  decoration: const InputDecoration(labelText: 'نوع الدفعة'),
                  items: [
                    for (final type in PaymentPartyType.values)
                      DropdownMenuItem(
                        value: type,
                        child: Text(
                          type == PaymentPartyType.customer
                              ? 'تحصيل من عميل'
                              : 'سداد لمورد',
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() {
                            _partyType = value;
                            _partyId = null;
                            _invoiceId = '';
                            _changed();
                          });
                        },
                ),
                const SizedBox(height: 12),
                partyAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) => _FailureState(
                    message: 'تعذر تحميل الأطراف: $error',
                    onRetry: () => _partyType == PaymentPartyType.customer
                        ? ref.invalidate(customersProvider(''))
                        : ref.invalidate(suppliersProvider('')),
                  ),
                  data: (parties) {
                    final partyItems = _partyType == PaymentPartyType.customer
                        ? parties
                              .where((item) => (item as Customer).isActive)
                              .map((item) => (item as Customer).id)
                              .toList()
                        : parties
                              .where((item) => (item as Supplier).isActive)
                              .map((item) => (item as Supplier).id)
                              .toList();
                    final selection = partyItems.contains(_partyId)
                        ? _partyId
                        : null;
                    return DropdownButtonFormField<String>(
                      key: ValueKey(
                        'party-${_partyType.name}-${partyItems.length}',
                      ),
                      initialValue: selection,
                      decoration: InputDecoration(
                        labelText: _partyType == PaymentPartyType.customer
                            ? 'العميل'
                            : 'المورد',
                      ),
                      items: [
                        for (final item in parties)
                          if (_partyType == PaymentPartyType.customer &&
                              (item as Customer).isActive)
                            DropdownMenuItem(
                              value: item.id,
                              child: Text(item.name),
                            )
                          else if (_partyType == PaymentPartyType.supplier &&
                              (item as Supplier).isActive)
                            DropdownMenuItem(
                              value: item.id,
                              child: Text(item.name),
                            ),
                      ],
                      validator: (value) => value == null ? 'اختر الطرف' : null,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                              _partyId = value;
                              _invoiceId = '';
                              _changed();
                            }),
                    );
                  },
                ),
                const SizedBox(height: 12),
                if (_partyId != null)
                  DropdownButtonFormField<String>(
                    initialValue: _invoiceId,
                    decoration: const InputDecoration(
                      labelText: 'الفاتورة (اختياري)',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('دفعة على حساب الطرف'),
                      ),
                      for (final invoice in invoiceOptions)
                        DropdownMenuItem(
                          value: invoice.id,
                          child: Text(
                            '${invoice.number} · المتبقي ${MoneyFormatter.format(invoice.outstanding.units)}',
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() {
                            _invoiceId = value ?? '';
                            _changed();
                          }),
                  ),
                if (_partyId != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'الحد المتاح حسب البيانات المحلية: ${MoneyFormatter.format(maxAmount.units)}',
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'المبلغ',
                    suffixText: 'ر.ي',
                  ),
                  onChanged: (_) => _changed(),
                  validator: (value) {
                    final amount = Money.tryParse(value ?? '');
                    if (amount == null || amount.isZero || amount.isNegative) {
                      return 'أدخل مبلغًا موجبًا';
                    }
                    if (amount > maxAmount) {
                      return 'المبلغ يتجاوز الرصيد المتاح محليًا';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<PaymentMethod>(
                  initialValue: _method,
                  decoration: const InputDecoration(labelText: 'وسيلة الدفع'),
                  items: [
                    for (final method in PaymentMethod.values)
                      DropdownMenuItem(
                        value: method,
                        child: Text(method.arabicLabel),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() {
                          _method = value ?? PaymentMethod.cash;
                          _changed();
                        }),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: const Text('تاريخ الدفعة'),
                  subtitle: Text(_dateLabel(_date)),
                  trailing: const Icon(Icons.edit_calendar_outlined),
                  onTap: _saving ? null : _pickDate,
                ),
                TextFormField(
                  controller: _notes,
                  maxLength: 240,
                  decoration: const InputDecoration(labelText: 'ملاحظات'),
                  onChanged: (_) => _changed(),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed:
                      _saving ||
                          !HiveDataSource.hasActiveTenant ||
                          !balanceDataReady
                      ? null
                      : () => _save(maxAmount),
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الدفعة'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<_InvoiceOption> _invoiceOptions({
    required List<Sale> sales,
    required List<Purchase> purchases,
    required List<Payment> payments,
  }) {
    if (_partyId == null) return const [];
    if (_partyType == PaymentPartyType.customer) {
      return sales
          .where((sale) => sale.customerId == _partyId)
          .map(
            (sale) => _InvoiceOption(
              sale.id,
              sale.displayInvoiceNumber,
              outstandingOnSale(sale, payments),
            ),
          )
          .where((item) => item.outstanding.isPositive)
          .toList();
    }
    return purchases
        .where((purchase) => purchase.supplierId == _partyId)
        .map(
          (purchase) => _InvoiceOption(
            purchase.id,
            purchase.displayInvoiceNumber,
            outstandingOnPurchase(purchase, payments),
          ),
        )
        .where((item) => item.outstanding.isPositive)
        .toList();
  }

  Money _maximumAllowed({
    required List<Sale> sales,
    required List<Purchase> purchases,
    required List<Payment> payments,
  }) {
    if (_partyId == null) return Money.zero;
    if (_invoiceId.isNotEmpty) {
      for (final option in _invoiceOptions(
        sales: sales,
        purchases: purchases,
        payments: payments,
      )) {
        if (option.id == _invoiceId) return option.outstanding;
      }
      return Money.zero;
    }
    final balance = _partyType == PaymentPartyType.customer
        ? customerOutstanding(
            customerId: _partyId!,
            sales: sales,
            payments: payments,
          )
        : supplierOutstanding(
            supplierId: _partyId!,
            purchases: purchases,
            payments: payments,
          );
    return balance.isPositive ? balance : Money.zero;
  }

  Future<void> _pickDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _date = DateTime(selected.year, selected.month, selected.day);
      _changed();
    });
  }

  Future<void> _save(Money available) async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final partyId = _partyId;
    if (partyId == null) return;
    final amount = Money.tryParse(_amount.text.trim());
    if (amount == null || amount.isZero || amount > available) return;
    if (!HiveDataSource.hasActiveTenant) {
      setState(() => _error = 'اختر متجرًا وفرعًا قبل تسجيل الدفعة.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final payment = Payment(
      id: _candidateId ??= newLocalId('payment'),
      amount: amount,
      partyId: partyId,
      partyType: _partyType,
      method: _method,
      saleId: _partyType == PaymentPartyType.customer && _invoiceId.isNotEmpty
          ? _invoiceId
          : null,
      purchaseId:
          _partyType == PaymentPartyType.supplier && _invoiceId.isNotEmpty
          ? _invoiceId
          : null,
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      createdAt: _date,
    );
    try {
      await ref.read(paymentRepositoryProvider).save(payment);
      ref.read(syncDataRevisionProvider.notifier).bump();
      await ref.read(syncControllerProvider.notifier).refresh();
      if (!mounted) return;
      Navigator.of(context).pop(payment);
      unawaited(ref.read(syncControllerProvider.notifier).syncNow());
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error = 'تعذر حفظ الدفعة محليًا أو إضافتها للمزامنة: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _InvoiceOption {
  const _InvoiceOption(this.id, this.number, this.outstanding);
  final String id;
  final String number;
  final Money outstanding;
}

class _FailureState extends StatelessWidget {
  const _FailureState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          TextButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
        ],
      ),
    ),
  );
}

String _date(DateTime value) => _dateLabel(value);

String _dateLabel(DateTime value) =>
    '${value.year}/${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}';
