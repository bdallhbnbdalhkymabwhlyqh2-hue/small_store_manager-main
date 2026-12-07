import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/tenant/tenant_scope.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/local_id.dart';
import '../../../core/utils/json_parsing.dart';
import '../../auth/application/auth_providers.dart';

/// Branch-level cash balance and auditable cash movements.
class CashManagementScreen extends ConsumerStatefulWidget {
  const CashManagementScreen({super.key});

  @override
  ConsumerState<CashManagementScreen> createState() =>
      _CashManagementScreenState();
}

class _CashManagementScreenState extends ConsumerState<CashManagementScreen> {
  TenantScope? _scope;
  Map<String, dynamic>? _account;
  List<Map<String, dynamic>> _transactions = <Map<String, dynamic>>[];
  List<PendingOperation> _pendingAdjustments = <PendingOperation>[];
  int _pending = 0;
  bool _loading = true;
  String? _error;

  dynamic get _client => ref.read(supabaseClientProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final scope = await TenantScopeRepository(client: _client).currentScope();
      if (scope == null) throw StateError('اختر متجرًا وفرعًا أولًا.');
      if (!HiveDataSource.hasActiveTenant ||
          HiveDataSource.activeUserId != scope.userId ||
          HiveDataSource.activeStoreId != scope.storeId ||
          HiveDataSource.activeBranchId != scope.branchId) {
        throw StateError('أعد تحميل نطاق المتجر والفرع قبل فتح الصندوق.');
      }
      final accountResponse = await _client
          .from('store_cash_accounts')
          .select('id,name,balance,is_active')
          .eq('store_id', scope.storeId)
          .eq('branch_id', scope.branchId)
          .limit(1);
      final transactionResponse = await _client
          .from('cash_transactions')
          .select(
            'id,source_type,source_id,direction,amount,balance_after,notes,created_at',
          )
          .eq('store_id', scope.storeId)
          .eq('branch_id', scope.branchId)
          .order('id', ascending: false)
          .limit(50);
      final accountRows = asJsonMapList(
        accountResponse,
        context: 'store_cash_accounts',
      );
      final transactionRows = asJsonMapList(
        transactionResponse,
        context: 'cash_transactions',
      );
      final binding = TenantBinding(
        userId: scope.userId,
        storeId: scope.storeId,
        branchId: scope.branchId,
      );
      final pendingOperations = await HiveDataSource.pendingOperations(
        scope: binding,
      );
      if (!mounted) return;
      setState(() {
        _scope = scope;
        _account = accountRows.isEmpty ? null : accountRows.first;
        _transactions = transactionRows;
        _pending = pendingOperations.length;
        _pendingAdjustments = pendingOperations
            .where(
              (PendingOperation operation) =>
                  operation.entity == 'cash_adjustments',
            )
            .toList();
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

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    ref.listen<int>(syncDataRevisionProvider, (int? previous, int next) {
      if (previous != null && previous != next) unawaited(_load());
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text('الصندوق والحركات النقدية'),
        actions: <Widget>[
          IconButton(
            onPressed: _loading ? null : _load,
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: _scope == null || _account == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _loading ? null : _addAdjustment,
              icon: const Icon(Icons.add),
              label: const Text('إيداع أو سحب'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _errorPanel()
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.screenPadding,
                AppTheme.screenPadding,
                AppTheme.screenPadding,
                96,
              ),
              children: <Widget>[
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: Text(
                      _account?['name']?.toString() ?? 'الصندوق الرئيسي',
                    ),
                    subtitle: Text(
                      '${_scope?.storeName ?? ''} • ${_scope?.branchName ?? ''}',
                    ),
                    trailing: Text(
                      _formatAmount(_account?['balance']),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                if (_account == null)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.lock_outline),
                      title: Text(
                        'لم يعرض الخادم صندوقًا لهذا الفرع. تحقق من صلاحية cash.manage ووجود حساب الصندوق.',
                      ),
                    ),
                  ),
                if (_pending > 0 || sync.lastError != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.cloud_upload_outlined),
                      title: Text('$_pending عملية بانتظار المزامنة'),
                      subtitle: Text(
                        sync.lastError ??
                            'تُحفظ الحركات محليًا حتى يقبلها الخادم.',
                      ),
                      trailing: IconButton(
                        tooltip: 'مزامنة الآن',
                        onPressed: () async {
                          await ref
                              .read(syncControllerProvider.notifier)
                              .syncNow();
                          await _load();
                        },
                        icon: const Icon(Icons.sync),
                      ),
                    ),
                  ),
                if (_pendingAdjustments.isNotEmpty)
                  Card(
                    child: Column(
                      children: <Widget>[
                        const ListTile(
                          leading: Icon(Icons.cloud_upload_outlined),
                          title: Text('حركات محلية لم يؤكدها الخادم'),
                          subtitle: Text(
                            'لا تدخل هذه الحركات في رصيد الصندوق حتى يقبلها الخادم.',
                          ),
                        ),
                        for (final operation in _pendingAdjustments)
                          _pendingAdjustmentTile(operation, sync.lastError),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  'آخر الحركات',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_transactions.isEmpty)
                  const Card(
                    child: ListTile(title: Text('لا توجد حركات نقدية مسجلة.')),
                  ),
                for (final transaction in _transactions)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        child: Icon(
                          transaction['direction'] == 1
                              ? Icons.south_west
                              : Icons.north_east,
                        ),
                      ),
                      title: Text(_sourceName(transaction['source_type'])),
                      subtitle: Text(
                        '${transaction['notes'] ?? transaction['source_id']} • ${_date(transaction['created_at'])}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Text(
                            '${transaction['direction'] == 1 ? '+' : '−'}${_formatAmount(transaction['amount'])}',
                          ),
                          Text(
                            'الرصيد: ${_formatAmount(transaction['balance_after'])}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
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
          const Icon(Icons.cloud_off_outlined, size: 40),
          const SizedBox(height: 12),
          const Text('تعذر تحميل بيانات الصندوق من الخادم.'),
          const SizedBox(height: 8),
          Text(_error!, textAlign: TextAlign.center),
          TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
        ],
      ),
    ),
  );

  Widget _pendingAdjustmentTile(PendingOperation operation, String? syncError) {
    final change = asIntOrNull(operation.payload['amountChange']) ?? 0;
    final details = <String>[
      operation.payload['notes']?.toString() ?? '',
      _date(operation.createdAt.toIso8601String()),
      if (syncError != null) 'آخر خطأ في المزامنة العامة: $syncError',
    ].where((String value) => value.isNotEmpty).join(' • ');
    return ListTile(
      leading: const Icon(Icons.schedule_outlined),
      title: Text(change >= 0 ? 'إيداع معلّق' : 'سحب معلّق'),
      subtitle: Text(details),
      trailing: Text(
        '${change >= 0 ? '+' : '−'}${_formatAmount(change.abs())}',
      ),
    );
  }

  Future<void> _addAdjustment() async {
    if (_scope == null ||
        !HiveDataSource.hasActiveTenant ||
        HiveDataSource.activeUserId != _scope!.userId ||
        HiveDataSource.activeStoreId != _scope!.storeId ||
        HiveDataSource.activeBranchId != _scope!.branchId) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('أعد تحميل نطاق المتجر والفرع قبل تسجيل الحركة.'),
          ),
        );
      }
      return;
    }
    final scope = TenantBinding(
      userId: _scope!.userId,
      storeId: _scope!.storeId,
      branchId: _scope!.branchId,
    );
    final draft = await showDialog<_CashAdjustmentDraft>(
      context: context,
      builder: (BuildContext context) => const _CashAdjustmentDialog(),
    );
    if (draft == null) return;
    final adjustmentId = newLocalId('cash-adjustment');
    late final bool queued;
    try {
      queued = await HiveDataSource.enqueue(
        entity: 'cash_adjustments',
        entityId: adjustmentId,
        type: PendingOperationType.create,
        payload: <String, dynamic>{
          'amountChange': draft.amountChange,
          'notes': draft.notes,
        },
        scope: scope,
      );
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
      return;
    }
    if (!queued) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر حفظ الحركة محليًا. لم تُرسل إلى الخادم.'),
          ),
        );
      }
      return;
    }
    await _load();
    try {
      await ref.read(syncControllerProvider.notifier).syncNow();
      if (!mounted) return;
      final sameScope = HiveDataSource.isCurrentTenant(scope);
      final remaining = sameScope
          ? await HiveDataSource.pendingOperations(scope: scope)
          : <PendingOperation>[];
      final stillPending = remaining.any(
        (PendingOperation operation) =>
            operation.entity == 'cash_adjustments' &&
            operation.entityId == adjustmentId,
      );
      await _load();
      if (!mounted) return;
      final syncError = ref.read(syncControllerProvider).lastError;
      final message = !sameScope
          ? 'تغير المتجر أو الفرع؛ بقيت الحركة مرتبطة بنطاقها الأصلي ولم يُعلن قبولها.'
          : !stillPending
          ? _error == null
                ? 'أكدت المزامنة قبول الحركة من الخادم، وأُعيد تحميل الصندوق.'
                : 'أكدت المزامنة قبول الحركة من الخادم، لكن تعذر تحديث بيانات الصندوق: $_error'
          : syncError != null
          ? 'لم يؤكد الخادم الحركة. بقيت محفوظة محليًا؛ آخر خطأ مزامنة: $syncError'
          : 'الحركة محفوظة محليًا وتنتظر الاتصال أو دورها في طابور المزامنة.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('لم يتأكد قبول الحركة من الخادم: $error')),
      );
    }
  }

  String _sourceName(Object? source) => switch (source?.toString()) {
    'sale' => 'مقبوضات بيع',
    'purchase' => 'مدفوعات شراء',
    'payment' => 'دفعة عميل أو مورد',
    'expense' => 'مصروف',
    'adjustment' => 'تسوية نقدية',
    _ => 'حركة نقدية',
  };

  String _formatAmount(Object? value) {
    final amount = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    final digits = amount.abs().toString();
    final grouped = digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '$grouped ر.ي';
  }

  String _date(Object? raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '');
    if (date == null) return '';
    final local = date.toLocal();
    return '${local.year}/${local.month}/${local.day} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}

class _CashAdjustmentDraft {
  const _CashAdjustmentDraft({required this.amountChange, required this.notes});

  final int amountChange;
  final String notes;
}

class _CashAdjustmentDialog extends StatefulWidget {
  const _CashAdjustmentDialog();

  @override
  State<_CashAdjustmentDialog> createState() => _CashAdjustmentDialogState();
}

class _CashAdjustmentDialogState extends State<_CashAdjustmentDialog> {
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  bool _deposit = true;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('إيداع أو سحب نقدي'),
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SegmentedButton<bool>(
            segments: const <ButtonSegment<bool>>[
              ButtonSegment(
                value: true,
                icon: Icon(Icons.south_west),
                label: Text('إيداع'),
              ),
              ButtonSegment(
                value: false,
                icon: Icon(Icons.north_east),
                label: Text('سحب'),
              ),
            ],
            selected: <bool>{_deposit},
            onSelectionChanged: (Set<bool> selected) =>
                setState(() => _deposit = selected.single),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'المبلغ بالريال اليمني',
            ),
          ),
          TextField(
            controller: _notes,
            maxLength: 240,
            decoration: const InputDecoration(labelText: 'سبب الحركة'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: () {
          final amount = int.tryParse(_amount.text.replaceAll(',', '').trim());
          if (amount == null || amount <= 0 || amount > 1000000000000) {
            setState(() => _error = 'أدخل مبلغًا صحيحًا أكبر من صفر.');
            return;
          }
          final notes = _notes.text.trim();
          if (notes.isEmpty) {
            setState(() => _error = 'اكتب سبب الحركة.');
            return;
          }
          Navigator.of(context).pop(
            _CashAdjustmentDraft(
              amountChange: _deposit ? amount : -amount,
              notes: notes,
            ),
          );
        },
        child: const Text('حفظ الحركة'),
      ),
    ],
  );
}
