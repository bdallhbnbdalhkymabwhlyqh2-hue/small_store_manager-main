import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/utils/local_id.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/yemeni_phone.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../application/supplier_providers.dart';
import '../domain/supplier.dart';

/// Supplier list with search and outstanding balances.
class SupplierListScreen extends ConsumerStatefulWidget {
  const SupplierListScreen({super.key});

  @override
  ConsumerState<SupplierListScreen> createState() => _SupplierListScreenState();
}

class _SupplierListScreenState extends ConsumerState<SupplierListScreen> {
  final _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Opens the create/edit form as a bottom sheet.
  Future<void> _showForm(Supplier? supplier) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SupplierFormSheet(supplier: supplier),
    );
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = ref.watch(suppliersProvider(_search));
    final balances = ref.watch(supplierBalancesProvider);
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('الموردون')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showForm(null),
        icon: const Icon(Icons.add_business),
        label: const Text('مورد جديد'),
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
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'ابحث بالاسم أو الجوال',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح البحث',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _search = '');
                        },
                      ),
              ),
              onChanged: (String value) => setState(() => _search = value),
            ),
          ),
          Expanded(
            child: suppliers.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) => ErrorState(
                message: '$error',
                onRetry: () => ref.invalidate(suppliersProvider(_search)),
              ),
              data: (List<Supplier> items) {
                final owed = balances.asData?.value ?? const <String, Money>{};
                if (items.isEmpty) {
                  return EmptyState(
                    title: _search.isEmpty
                        ? 'لا يوجد موردون بعد'
                        : 'لا توجد نتائج',
                    message: _search.isEmpty
                        ? 'أضف الموردين لمتابعة المشتريات والأرصدة.'
                        : 'جرّب اسماً أو رقم جوال آخر.',
                    icon: Icons.local_shipping_outlined,
                    action: _search.isEmpty
                        ? FilledButton.icon(
                            onPressed: () => _showForm(null),
                            icon: const Icon(Icons.add_business),
                            label: const Text('إضافة مورد'),
                          )
                        : TextButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _search = '');
                            },
                            child: const Text('مسح البحث'),
                          ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppTheme.screenPadding,
                    8,
                    AppTheme.screenPadding,
                    96,
                  ),
                  itemCount: items.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int index) {
                    final supplier = items[index];
                    final balance = owed[supplier.id];
                    final balanceLabel = balance != null && !balance.isZero
                        ? MoneyFormatter.format(balance.units.abs())
                        : balances.isLoading
                        ? 'جارٍ التحميل'
                        : balances.hasError
                        ? 'تعذر التحميل'
                        : 'لا يوجد مستحق';
                    final balanceStatus = balance?.isPositive == true
                        ? 'مستحق للمورد'
                        : balance?.isNegative == true
                        ? 'رصيد للمحل'
                        : balance == null && balances.isLoading
                        ? 'جارٍ تحميل الرصيد'
                        : balance == null && balances.hasError
                        ? 'تعذر تحميل الرصيد'
                        : 'لا يوجد مستحق';
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        minVerticalPadding: 12,
                        leading: CircleAvatar(
                          backgroundColor: theme.colorScheme.secondaryContainer,
                          foregroundColor:
                              theme.colorScheme.onSecondaryContainer,
                          child: const Icon(Icons.store_outlined),
                        ),
                        title: Text(
                          supplier.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          supplier.phone ?? 'بدون رقم جوال',
                          textDirection: TextDirection.ltr,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 100,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    balanceLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: balance?.isPositive == true
                                          ? semantic.debt
                                          : balance?.isNegative == true
                                          ? semantic.info
                                          : theme.colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    balanceStatus,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'سداد للمورد',
                              onPressed: balance?.isPositive == true
                                  ? () => context.push(
                                      '/payments/add?partyType=supplier&partyId=${Uri.encodeComponent(supplier.id)}',
                                    )
                                  : null,
                              icon: const Icon(Icons.payments_outlined),
                            ),
                          ],
                        ),
                        onTap: () => _showForm(supplier),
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
}

/// Create/edit form for a supplier, shown as a bottom sheet.
class SupplierFormSheet extends ConsumerStatefulWidget {
  const SupplierFormSheet({super.key, this.supplier});

  /// Existing supplier to edit, or `null` to create one.
  final Supplier? supplier;

  @override
  ConsumerState<SupplierFormSheet> createState() => _SupplierFormSheetState();
}

class _SupplierFormSheetState extends ConsumerState<SupplierFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.supplier?.name ?? '');
    _phone = TextEditingController(text: widget.supplier?.phone ?? '');
    _address = TextEditingController(text: widget.supplier?.address ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  /// Persists the supplier.
  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      final existing = widget.supplier;
      await ref
          .read(supplierRepositoryProvider)
          .save(
            Supplier(
              id: existing?.id ?? newLocalId('supplier'),
              name: _name.text.trim(),
              phone: YemeniPhone.normalize(_phone.text),
              address: _address.text.trim().isEmpty
                  ? null
                  : _address.text.trim(),
              isActive: existing?.isActive ?? true,
              createdAt: existing?.createdAt ?? now,
              updatedAt: now,
            ),
          );
      ref.read(supplierRevisionProvider.notifier).bump();
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error, stackTrace) {
      debugPrint('Could not save supplier: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر حفظ المورد. بياناتك ما زالت موجودة.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppTheme.screenPadding,
          AppTheme.screenPadding,
          AppTheme.screenPadding,
          AppTheme.screenPadding + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.supplier == null ? 'إضافة مورد' : 'تعديل بيانات المورد',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'الاسم'),
                validator: (String? value) =>
                    (value == null || value.trim().isEmpty)
                    ? 'أدخل الاسم'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'رقم الجوال',
                  prefixText: '+967 ',
                ),
                validator: (String? value) {
                  if ((value ?? '').trim().isEmpty) return null;
                  return YemeniPhone.isValidInput(value!)
                      ? null
                      : 'رقم غير صحيح';
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _address,
                decoration: const InputDecoration(labelText: 'العنوان'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
