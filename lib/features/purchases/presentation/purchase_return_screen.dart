import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/money.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/local_id.dart';
import '../data/purchase_repository.dart';
import '../domain/purchase.dart';
import '../domain/purchase_item.dart';

/// Supplier return against a synchronized purchase, queued safely offline.
class PurchaseReturnScreen extends ConsumerStatefulWidget {
  const PurchaseReturnScreen({required this.purchaseId, super.key});

  final String purchaseId;

  @override
  ConsumerState<PurchaseReturnScreen> createState() =>
      _PurchaseReturnScreenState();
}

class _PurchaseReturnScreenState extends ConsumerState<PurchaseReturnScreen> {
  final _notes = TextEditingController();
  final Map<int, TextEditingController> _quantities =
      <int, TextEditingController>{};
  Purchase? _purchase;
  TenantBinding? _loadedScope;
  Map<int, int> _returned = <int, int>{};
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _notes.dispose();
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final scope = HiveDataSource.activeTenantBinding;
      if (scope == null) {
        throw StateError('اختر متجرًا وفرعًا قبل تسجيل المرتجع.');
      }
      final purchase = await PurchaseRepository().getById(
        widget.purchaseId,
        scope: scope,
      );
      if (purchase == null || !purchase.status.isEffective) {
        throw StateError('الفاتورة المستلمة غير موجودة في هذا الفرع.');
      }
      final source = HiveDataSource<Map<String, dynamic>>(
        boxName: 'purchase_return_items',
        collection: 'purchase_return_items',
        decode: (Object? raw) =>
            raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
      final returned = <int, int>{};
      for (final row in await source.getAll(scope: scope)) {
        final itemId = _asInt(row['purchase_item_id']);
        final quantity = _asInt(row['quantity']);
        if (itemId != null && quantity != null) {
          returned.update(
            itemId,
            (int value) => value + quantity,
            ifAbsent: () => quantity,
          );
        }
      }
      for (final operation in await HiveDataSource.pendingOperations(
        scope: scope,
      )) {
        if (operation.entity != 'purchase_returns' ||
            operation.payload['purchaseId']?.toString() != purchase.id) {
          continue;
        }
        final items = operation.payload['items'];
        if (items is! List) continue;
        for (final raw in items.whereType<Map>()) {
          final itemId = _asInt(raw['purchaseItemId']);
          final quantity = _asInt(raw['quantity']);
          if (itemId != null && quantity != null) {
            returned.update(
              itemId,
              (int value) => value + quantity,
              ifAbsent: () => quantity,
            );
          }
        }
      }
      if (!HiveDataSource.isCurrentTenant(scope)) {
        throw StateError('تغير المتجر أو الفرع؛ أعد تحميل بيانات المرتجعات.');
      }
      if (!mounted) return;
      for (final controller in _quantities.values) {
        controller.dispose();
      }
      _quantities.clear();
      for (final item in purchase.items) {
        final id = item.serverItemId;
        if (id != null) _quantities[id] = TextEditingController();
      }
      setState(() {
        _loadedScope = scope;
        _purchase = purchase;
        _returned = returned;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  int? _asInt(Object? value) => value is int ? value : int.tryParse('$value');

  int _alreadyReturned(PurchaseItem item) =>
      item.serverItemId == null ? 0 : _returned[item.serverItemId] ?? 0;

  int _available(PurchaseItem item) => item.quantity - _alreadyReturned(item);

  int _estimateRefund(List<Map<String, dynamic>> selected) {
    final purchase = _purchase!;
    final lineSubtotal = purchase.subtotalAfterLineDiscounts.units;
    if (lineSubtotal <= 0) return 0;
    final invoiceDiscount = purchase.appliedDiscount.units;
    final lineFloors = <int, int>{};
    var floorTotal = 0;
    var lastItemId = -1;
    for (final item in purchase.items) {
      final id = item.serverItemId;
      if (id == null || item.total.units <= 0) continue;
      final floor = invoiceDiscount * item.total.units ~/ lineSubtotal;
      lineFloors[id] = floor;
      floorTotal += floor;
      if (id > lastItemId) lastItemId = id;
    }
    var result = 0;
    for (final selectedItem in selected) {
      final id = selectedItem['purchaseItemId']! as int;
      final quantity = selectedItem['quantity']! as int;
      final item = purchase.items.firstWhere(
        (PurchaseItem value) => value.serverItemId == id,
      );
      final floor = lineFloors[id] ?? 0;
      final allocatedInvoiceDiscount = id == lastItemId
          ? invoiceDiscount - (floorTotal - floor)
          : floor;
      final netLine = item.total.units - allocatedInvoiceDiscount;
      final before = _alreadyReturned(item);
      result +=
          netLine * (before + quantity) ~/ item.quantity -
          netLine * before ~/ item.quantity;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    final purchase = _purchase;
    return Scaffold(
      appBar: AppBar(
        title: const Text('مرتجع مشتريات'),
        actions: <Widget>[
          IconButton(
            onPressed: _loading ? null : _load,
            tooltip: 'تحديث السجل المحلي',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : purchase == null
          ? _errorPanel()
          : ListView(
              padding: const EdgeInsets.all(AppTheme.screenPadding),
              children: <Widget>[
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(purchase.displayInvoiceNumber),
                    subtitle: Text(
                      'المورد: ${purchase.supplierName ?? 'غير محدد'} • المدفوع: ${purchase.paid.units} ر.ي',
                    ),
                    trailing: Text('الصافي: ${purchase.netTotal.units} ر.ي'),
                  ),
                ),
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
                for (final item in purchase.items) _itemCard(item),
                if (!purchase.hasCompleteFinancialData)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text(
                        'بيانات تكلفة بعض الأصناف غير مكتملة؛ أكمل المزامنة قبل المرتجع.',
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _notes,
                  maxLength: 240,
                  decoration: const InputDecoration(
                    labelText: 'سبب الإرجاع',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _submitting || !purchase.hasCompleteFinancialData
                      ? null
                      : _submit,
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
                const SizedBox(height: 8),
                const Text(
                  'يُعاد النقد بحد أقصى لما دُفع للمورد. يتحقق الخادم من الكمية والمخزون قبل قبول الحركة.',
                ),
              ],
            ),
    );
  }

  Widget _errorPanel() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.cloud_off_outlined, size: 36),
          const SizedBox(height: 8),
          Text(_error ?? 'تعذر تحميل الفاتورة.'),
          TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
        ],
      ),
    ),
  );

  Widget _itemCard(PurchaseItem item) {
    final id = item.serverItemId;
    final available = _available(item);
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
                    'المشترى: ${item.quantity} • المرتجع: ${item.quantity - available} • المتاح: $available',
                  ),
                  Text('تكلفة الوحدة: ${item.unitCost.units} ر.ي'),
                ],
              ),
            ),
            SizedBox(
              width: 100,
              child: TextField(
                controller: id == null ? null : _quantities[id],
                enabled: id != null && available > 0,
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

  Future<void> _submit() async {
    final purchase = _purchase;
    final scope = _loadedScope;
    if (purchase == null || scope == null) return;
    if (!HiveDataSource.isCurrentTenant(scope)) {
      setState(
        () => _error = 'تغير المتجر أو الفرع؛ أعد تحميل بيانات المرتجعات.',
      );
      return;
    }
    final items = <Map<String, dynamic>>[];
    for (final item in purchase.items) {
      final id = item.serverItemId;
      if (id == null) continue;
      final raw = _quantities[id]?.text.trim() ?? '';
      if (raw.isEmpty) continue;
      final quantity = int.tryParse(raw);
      if (quantity == null || quantity < 1 || quantity > _available(item)) {
        setState(
          () => _error = 'كمية الإرجاع يجب أن تكون بين 1 والكمية المتاحة.',
        );
        return;
      }
      items.add(<String, dynamic>{'purchaseItemId': id, 'quantity': quantity});
    }
    if (items.isEmpty) {
      setState(() => _error = 'أدخل كمية لصنف واحد على الأقل.');
      return;
    }
    final estimatedRefund = _estimateRefund(items);
    setState(() {
      _submitting = true;
      _error = null;
    });
    final payload = <String, dynamic>{
      'id': newLocalId('purchase-return'),
      'purchaseId': purchase.id,
      'items': items,
      'notes': _notes.text.trim(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      // Used only for the optimistic local payable; the server recalculates it.
      'estimatedRefundAmount': estimatedRefund,
    };
    try {
      final source = HiveDataSource<Purchase>(
        boxName: 'purchases',
        collection: 'purchases',
        decode: (Object? raw) => raw is Purchase ? raw : null,
      );
      await source.putAndEnqueue(
        id: purchase.id,
        scope: scope,
        value: purchase.copyWith(
          returnedAmount: purchase.returnedAmount + Money(estimatedRefund),
        ),
        operations: <PendingWrite>[
          PendingWrite(
            entity: 'purchase_returns',
            entityId: payload['id']! as String,
            type: PendingOperationType.create,
            payload: payload,
          ),
        ],
      );
      await ref.read(syncControllerProvider.notifier).syncNow();
      await _load();
      if (!mounted) return;
      _notes.clear();
      Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = 'حُفظ محليًا وينتظر المزامنة: $error');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}
