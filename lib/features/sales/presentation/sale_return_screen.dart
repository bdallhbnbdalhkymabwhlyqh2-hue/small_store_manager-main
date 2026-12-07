import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/local_id.dart';
import '../domain/sale.dart';
import '../domain/sale_item.dart';

/// Creates a return against a previously synchronized sale, including offline.
class SaleReturnScreen extends ConsumerStatefulWidget {
  const SaleReturnScreen({super.key});

  @override
  ConsumerState<SaleReturnScreen> createState() => _SaleReturnScreenState();
}

class _SaleReturnScreenState extends ConsumerState<SaleReturnScreen> {
  final _invoiceController = TextEditingController();
  final _notesController = TextEditingController();
  final Map<int, TextEditingController> _quantities =
      <int, TextEditingController>{};
  List<Sale> _sales = <Sale>[];
  Map<int, int> _returnedQuantities = <int, int>{};
  TenantBinding? _loadedScope;
  Sale? _selectedSale;
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLocalSales();
  }

  @override
  void dispose() {
    _invoiceController.dispose();
    _notesController.dispose();
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadLocalSales() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final scope = HiveDataSource.activeTenantBinding;
      if (scope == null) {
        throw StateError('اختر متجرًا وفرعًا قبل إنشاء المرتجع.');
      }
      final salesSource = HiveDataSource<Sale>(
        boxName: 'sales',
        collection: 'sales',
        decode: (Object? raw) => raw is Sale ? raw : null,
      );
      final returnsSource = HiveDataSource<Map<String, dynamic>>(
        boxName: 'sale_return_items',
        collection: 'sale_return_items',
        decode: (Object? raw) =>
            raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
      final sales = await salesSource.getAll(scope: scope);
      final returnedQuantities = <int, int>{};
      for (final row in await returnsSource.getAll(scope: scope)) {
        final itemId = _asInt(row['sale_item_id']);
        final quantity = _asInt(row['quantity']);
        if (itemId != null && quantity != null) {
          returnedQuantities.update(
            itemId,
            (int current) => current + quantity,
            ifAbsent: () => quantity,
          );
        }
      }
      for (final operation in await HiveDataSource.pendingOperations(
        scope: scope,
      )) {
        if (operation.entity != 'sale_returns') continue;
        final items = operation.payload['items'];
        if (items is! List) continue;
        for (final raw in items.whereType<Map>()) {
          final itemId = _asInt(raw['saleItemId']);
          final quantity = _asInt(raw['quantity']);
          if (itemId != null && quantity != null) {
            returnedQuantities.update(
              itemId,
              (int current) => current + quantity,
              ifAbsent: () => quantity,
            );
          }
        }
      }
      if (!HiveDataSource.isCurrentTenant(scope)) {
        throw StateError('تغير المتجر أو الفرع؛ أعد تحميل بيانات المرتجعات.');
      }
      if (!mounted) return;
      setState(() {
        _loadedScope = scope;
        _sales = sales.where((Sale sale) => sale.status.isEffective).toList();
        _returnedQuantities = returnedQuantities;
        _loading = false;
      });
      _selectMatchingSale();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  void _selectMatchingSale() {
    final invoice = _invoiceController.text.trim().toLowerCase();
    if (invoice.isEmpty) return;
    final matches = _sales
        .where((Sale sale) => sale.invoiceNumber.toLowerCase() == invoice)
        .toList();
    if (matches.isEmpty) {
      setState(() {
        _selectedSale = null;
        _error = 'لم نجد فاتورة مكتملة بهذا الرقم في بيانات هذا الفرع.';
      });
      return;
    }
    _setSelectedSale(matches.first);
  }

  void _setSelectedSale(Sale sale) {
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    _quantities.clear();
    for (final item in sale.items) {
      final id = item.serverItemId;
      if (id != null) _quantities[id] = TextEditingController();
    }
    setState(() {
      _selectedSale = sale;
      _error = null;
    });
  }

  int? _asInt(Object? value) => value is int ? value : int.tryParse('$value');

  int _returned(SaleItem item) => item.serverItemId == null
      ? 0
      : _returnedQuantities[item.serverItemId] ?? 0;

  int _remaining(SaleItem item) => item.quantity - _returned(item);

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('مرتجع مبيعات'),
        actions: <Widget>[
          IconButton(
            onPressed: _loading ? null : _loadLocalSales,
            tooltip: 'تحديث السجلات المحلية',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _selectedSale == null
          ? _searchView()
          : ListView(
              padding: const EdgeInsets.all(AppTheme.screenPadding),
              children: <Widget>[
                _searchCard(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (_selectedSale != null) ...<Widget>[
                  const SizedBox(height: 12),
                  _saleCard(_selectedSale!),
                  const SizedBox(height: 8),
                  for (final item in _selectedSale!.items) _itemCard(item),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _notesController,
                    maxLength: 240,
                    decoration: const InputDecoration(
                      labelText: 'سبب الإرجاع',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _submitting ? null : _submitReturn,
                    icon: _submitting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.assignment_return_outlined),
                    label: Text(
                      sync.isSyncing ? 'جارٍ المزامنة…' : 'حفظ المرتجع',
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _searchView() => ListView(
    padding: const EdgeInsets.all(AppTheme.screenPadding),
    children: <Widget>[
      _searchCard(),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      if (_sales.isEmpty)
        const Card(
          child: ListTile(
            leading: Icon(Icons.cloud_off_outlined),
            title: Text('لا توجد فواتير مكتملة محفوظة محليًا لهذا الفرع.'),
            subtitle: Text(
              'زامن الفواتير أولًا؛ يمكن إنشاء المرتجع بعدها دون اتصال.',
            ),
          ),
        ),
    ],
  );

  Widget _searchCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: _invoiceController,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'رقم الفاتورة',
                prefixIcon: Icon(Icons.receipt_long_outlined),
              ),
              onSubmitted: (_) => _selectMatchingSale(),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _selectMatchingSale,
            child: const Text('بحث'),
          ),
        ],
      ),
    ),
  );

  Widget _saleCard(Sale sale) => Card(
    child: ListTile(
      leading: const Icon(Icons.receipt_long),
      title: Text(sale.displayInvoiceNumber),
      subtitle: Text('${sale.items.length} صنف • ${sale.createdAt.toLocal()}'),
      trailing: Text('المسدّد: ${sale.paid.units} ر.ي'),
    ),
  );

  Widget _itemCard(SaleItem item) {
    final id = item.serverItemId;
    final remaining = _remaining(item);
    final controller = id == null ? null : _quantities[id];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.productName,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    'المباع: ${item.quantity} • المرتجع: ${item.quantity - remaining} • المتاح: $remaining',
                  ),
                  Text('سعر الوحدة: ${item.unitPrice.units} ر.ي'),
                ],
              ),
            ),
            SizedBox(
              width: 100,
              child: TextField(
                controller: controller,
                enabled: id != null && remaining > 0,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: id == null ? 'زامن أولًا' : 'الكمية',
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitReturn() async {
    final scope = _loadedScope;
    if (scope == null || !HiveDataSource.isCurrentTenant(scope)) {
      setState(
        () => _error = 'تغير المتجر أو الفرع؛ أعد تحميل بيانات المرتجعات.',
      );
      return;
    }
    final sale = _selectedSale;
    if (sale == null) return;
    final items = <Map<String, dynamic>>[];
    for (final item in sale.items) {
      final id = item.serverItemId;
      if (id == null) continue;
      final rawQuantity = _quantities[id]?.text.trim() ?? '';
      if (rawQuantity.isEmpty) continue;
      final quantity = int.tryParse(rawQuantity);
      if (quantity == null || quantity < 1 || quantity > _remaining(item)) {
        setState(
          () => _error = 'كمية الإرجاع يجب أن تكون بين 1 والكمية المتاحة.',
        );
        return;
      }
      items.add(<String, dynamic>{'saleItemId': id, 'quantity': quantity});
    }
    if (items.isEmpty) {
      setState(() => _error = 'أدخل كمية لصنف واحد على الأقل.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final payload = <String, dynamic>{
      'id': newLocalId('sale-return'),
      'saleId': sale.id,
      'items': items,
      'notes': _notesController.text.trim(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      final queued = await HiveDataSource.enqueue(
        entity: 'sale_returns',
        entityId: payload['id']! as String,
        type: PendingOperationType.create,
        payload: payload,
        scope: scope,
      );
      if (!queued) throw StateError('تعذر حفظ المرتجع محليًا.');
      await ref.read(syncControllerProvider.notifier).syncNow();
      await _loadLocalSales();
      if (!mounted) return;
      _notesController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'حُفظ المرتجع في الطابور. يتحقق الخادم من الكمية والمبلغ قبل اعتماده.',
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = 'تعذر حفظ المرتجع المحلي: $error');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}
