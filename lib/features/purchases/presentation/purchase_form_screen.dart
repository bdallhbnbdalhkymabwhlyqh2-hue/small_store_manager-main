import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../inventory/application/product_providers.dart';
import '../../inventory/domain/product.dart';
import '../../suppliers/application/supplier_providers.dart';
import '../../suppliers/domain/supplier.dart';
import '../application/purchase_providers.dart';
import '../application/purchase_service.dart';
import '../domain/purchase_line.dart';

/// Build a purchase invoice; receiving goods increases stock.
class PurchaseFormScreen extends ConsumerStatefulWidget {
  const PurchaseFormScreen({super.key});

  @override
  ConsumerState<PurchaseFormScreen> createState() => _PurchaseFormScreenState();
}

class _PurchaseFormScreenState extends ConsumerState<PurchaseFormScreen> {
  final _searchController = TextEditingController();
  final _quantityController = TextEditingController(text: '1');
  final _costController = TextEditingController();
  final _paidController = TextEditingController();
  final List<PurchaseLine> _lines = <PurchaseLine>[];
  String _search = '';
  String? _supplierId;
  String? _supplierName;
  bool _busy = false;

  @override
  void dispose() {
    _searchController.dispose();
    _quantityController.dispose();
    _costController.dispose();
    _paidController.dispose();
    super.dispose();
  }

  void _addLine(Product product) {
    final quantity = int.tryParse(_quantityController.text.trim());
    final cost = int.tryParse(_costController.text.trim());
    if (quantity == null || quantity <= 0 || cost == null || cost < 0) {
      _error('أدخل كمية وتكلفة صحيحتين');
      return;
    }
    setState(() {
      _lines.add(
        PurchaseLine.fromProduct(
          product,
          quantity: quantity,
          unitCost: Money(cost),
        ),
      );
    });
  }

  void _error(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_lines.isEmpty) {
      _error('أضف صنفاً واحداً على الأقل');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(purchaseServiceProvider)
          .receive(
            supplierId: _supplierId,
            supplierName: _supplierName,
            lines: [
              for (final line in _lines)
                PurchaseLineInput(
                  productId: line.productId,
                  quantity: line.quantity,
                  unitCost: line.unitCost.units,
                ),
            ],
            paid: Money.tryParse(_paidController.text) ?? Money.zero,
          );
      ref.read(productRevisionProvider.notifier).bump();
      ref.invalidate(purchasesProvider);
      ref.invalidate(supplierBalancesProvider);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error, stackTrace) {
      debugPrint('Could not save purchase: $error\n$stackTrace');
      if (mounted) {
        _error('تعذر حفظ الفاتورة. بقيت البيانات كما هي؛ حاول مرة أخرى.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(allProductsProvider);
    final suppliers = ref.watch(suppliersProvider(''));
    final total = _lines.fold(
      Money.zero,
      (Money sum, PurchaseLine l) => sum + l.total,
    );
    final term = _search.trim().toLowerCase();

    return Scaffold(
      appBar: AppBar(title: const Text('فاتورة شراء')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.screenPadding,
              12,
              AppTheme.screenPadding,
              0,
            ),
            child: suppliers.when(
              loading: () => const LinearProgressIndicator(),
              error: (Object error, StackTrace stack) =>
                  Text('تعذر تحميل الموردين: $error'),
              data: (List<Supplier> all) {
                final active = all.where((Supplier s) => s.isActive).toList();
                final selectedIsAvailable = active.any(
                  (Supplier supplier) => supplier.id == _supplierId,
                );
                return DropdownButtonFormField<String>(
                  initialValue: selectedIsAvailable ? _supplierId : null,
                  decoration: const InputDecoration(
                    labelText: 'المورد (اختياري)',
                    prefixIcon: Icon(Icons.storefront_outlined),
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('بدون مورد'),
                    ),
                    for (final supplier in active)
                      DropdownMenuItem<String>(
                        value: supplier.id,
                        child: Text(supplier.name),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (String? id) {
                          final selectedId = id == null || id.isEmpty
                              ? null
                              : id;
                          setState(() {
                            _supplierId = selectedId;
                            _supplierName = selectedId == null
                                ? null
                                : active
                                      .where((Supplier s) => s.id == selectedId)
                                      .first
                                      .name;
                          });
                        },
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            child: TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: 'ابحث عن منتج',
                prefixIcon: Icon(Icons.search),
              ),
              enabled: !_busy,
              onChanged: (String v) => setState(() => _search = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.screenPadding,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _quantityController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    enabled: !_busy,
                    decoration: const InputDecoration(labelText: 'الكمية'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _costController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    enabled: !_busy,
                    decoration: const InputDecoration(
                      labelText: 'سعر الشراء',
                      suffixText: 'ر.ي',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: products.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) => ErrorState(
                message: '$error',
                onRetry: () => ref.invalidate(allProductsProvider),
              ),
              data: (List<Product> all) {
                final visible = term.isEmpty
                    ? all
                    : all
                          .where(
                            (Product p) => p.name.toLowerCase().contains(term),
                          )
                          .toList();
                if (visible.isEmpty) {
                  return EmptyState(
                    message: all.isEmpty
                        ? 'أضف المنتجات إلى المخزون أولاً'
                        : 'لا توجد منتجات تطابق البحث',
                    icon: Icons.inventory_2_outlined,
                  );
                }
                return ListView(
                  children: [
                    for (final product in visible)
                      ListTile(
                        dense: true,
                        title: Text(product.name),
                        subtitle: Text('المخزون ${product.stockQuantity}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.add),
                          onPressed: _busy ? null : () => _addLine(product),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.screenPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_lines.isNotEmpty)
                    SizedBox(
                      height: 88,
                      child: ListView(
                        children: [
                          for (final line in _lines)
                            ListTile(
                              dense: true,
                              title: Text(
                                '${line.productName} × ${line.quantity}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(MoneyFormatter.format(line.total.units)),
                                  IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: _busy
                                        ? null
                                        : () => setState(
                                            () => _lines.remove(line),
                                          ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  const Divider(),
                  ListTile(
                    title: const Text('الإجمالي'),
                    trailing: Text(MoneyFormatter.format(total.units)),
                  ),
                  TextField(
                    controller: _paidController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    enabled: !_busy,
                    decoration: const InputDecoration(
                      labelText: 'المدفوع',
                      suffixText: 'ر.ي',
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy || _lines.isEmpty ? null : _save,
                    child: _busy
                        ? const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text('جارٍ الحفظ...'),
                            ],
                          )
                        : const Text('حفظ الفاتورة'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
