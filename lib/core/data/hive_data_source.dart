import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../utils/local_id.dart';
import '../offline/pending_operation.dart';

/// Immutable identity of the tenant that owns one local operation.
///
/// A binding is captured before asynchronous work begins and is passed through
/// every read/write in that work. It prevents a scope switch from redirecting
/// an in-flight operation to another user's box or queue partition.
@immutable
class TenantBinding {
  const TenantBinding({
    required this.userId,
    required this.storeId,
    required this.branchId,
  });

  final String userId;
  final String storeId;
  final String branchId;

  String boxName(String collection) =>
      '${userId}__${storeId}__${branchId}__$collection';

  bool matches(PendingOperation operation) =>
      operation.userId == userId &&
      operation.storeId == storeId &&
      operation.branchId == branchId;

  @override
  bool operator ==(Object other) =>
      other is TenantBinding &&
      userId == other.userId &&
      storeId == other.storeId &&
      branchId == other.branchId;

  @override
  int get hashCode => Object.hash(userId, storeId, branchId);
}

/// One event to add to the durable sync queue.
@immutable
class PendingWrite {
  const PendingWrite({
    required this.entity,
    required this.entityId,
    required this.type,
    required this.payload,
  });

  final String entity;
  final String entityId;
  final PendingOperationType type;
  final Map<String, dynamic> payload;
}

/// Reports a local change that could not be safely paired with a sync event.
///
/// [localWriteRetained] records whether the attempted local mutation may remain
/// applied. [queueMayContainOperation] records whether queue persistence may
/// have partially succeeded. Callers must not report a confirmed save for this
/// exception.
class SyncQueueWriteException implements Exception {
  const SyncQueueWriteException({
    required this.entity,
    required this.localWriteRetained,
    required this.queueMayContainOperation,
    required this.rollbackSucceeded,
  });

  final String entity;
  final bool localWriteRetained;
  final bool queueMayContainOperation;
  final bool rollbackSucceeded;

  @override
  String toString() {
    if (queueMayContainOperation) {
      return 'تغيير $entity محفوظ محليًا، لكن تعذر تأكيد حالة مزامنته. '
          'تحقق من حالة المزامنة قبل تكرار العملية.';
    }
    if (localWriteRetained || !rollbackSucceeded) {
      return 'تعذرت إضافة تغيير $entity إلى طابور المزامنة وفشل استرجاع '
          'البيانات المحلية. راجع السجل قبل متابعة العمل.';
    }
    return 'لم يُحفظ تغيير $entity لأن طابور المزامنة لم يُكتب.';
  }
}

class _TenantScopeChangeNotifier extends ChangeNotifier {
  void notifyScopeChanged() => notifyListeners();
}

/// Hive-backed storage for one tenant-owned entity collection.
///
/// No method falls back to a shared, unpartitioned box. Legacy boxes remain
/// on disk untouched, but repositories cannot read or write them.
class HiveDataSource<T> {
  HiveDataSource({
    required String boxName,
    required this.collection,
    required T? Function(Object? raw) decode,
  }) : _baseBoxName = boxName,
       _decode = decode;

  final String _baseBoxName;

  /// Name of this collection for the currently validated local workspace.
  String get boxName => requireActiveTenant().boxName(_baseBoxName);

  /// Logical collection name used by the sync queue, e.g. `products`.
  final String collection;

  final T? Function(Object? raw) _decode;

  /// Name of the box holding the synchronisation queue.
  static const String pendingBoxName = 'pending_operations';

  static String? _activeUserId;
  static String? _activeStoreId;
  static String? _activeBranchId;
  static final _TenantScopeChangeNotifier _tenantScopeChanges =
      _TenantScopeChangeNotifier();

  /// Listened to by navigation and other state that must react to scope swaps.
  static Listenable get tenantScopeChanges => _tenantScopeChanges;

  @visibleForTesting
  static bool failQueueWritesForTesting = false;

  static String? get activeUserId => _activeUserId;
  static String? get activeStoreId => _activeStoreId;
  static String? get activeBranchId => _activeBranchId;
  static bool get hasActiveTenant =>
      _validPart(_activeUserId) != null &&
      _validPart(_activeStoreId) != null &&
      _validPart(_activeBranchId) != null;

  /// Current immutable binding, or `null` if there is no complete scope.
  static TenantBinding? get activeTenantBinding {
    if (!hasActiveTenant) return null;
    return TenantBinding(
      userId: _activeUserId!,
      storeId: _activeStoreId!,
      branchId: _activeBranchId!,
    );
  }

  /// Captures the current binding or refuses access to business data.
  static TenantBinding requireActiveTenant() {
    final binding = activeTenantBinding;
    if (binding == null) {
      throw StateError('يرجى اختيار متجر وفرع قبل الوصول إلى بيانات المتجر.');
    }
    return binding;
  }

  /// Whether [binding] still represents the selected workspace.
  static bool isCurrentTenant(TenantBinding binding) =>
      activeTenantBinding == binding;

  /// Whether an operation belongs to the currently selected workspace.
  static bool isOperationForActiveTenant(PendingOperation operation) {
    final binding = activeTenantBinding;
    return binding != null && binding.matches(operation);
  }

  static void setActiveTenant({
    required String userId,
    required String storeId,
    required String branchId,
  }) {
    final user = _validPart(userId);
    final store = _validPart(storeId);
    final branch = _validPart(branchId);
    if (user == null || store == null || branch == null) {
      clearActiveTenant();
      return;
    }
    final changed =
        _activeUserId != user ||
        _activeStoreId != store ||
        _activeBranchId != branch;
    _activeUserId = user;
    _activeStoreId = store;
    _activeBranchId = branch;
    if (changed) _tenantScopeChanges.notifyScopeChanged();
  }

  /// Clears the visible workspace while leaving its local data and queue intact.
  static void clearActiveTenant() {
    final changed = hasActiveTenant;
    _activeUserId = null;
    _activeStoreId = null;
    _activeBranchId = null;
    if (changed) _tenantScopeChanges.notifyScopeChanged();
  }

  @visibleForTesting
  static void resetTenantScopeForTesting() {
    clearActiveTenant();
    failQueueWritesForTesting = false;
  }

  static String? _validPart(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  final Map<String, Box<dynamic>> _boxes = <String, Box<dynamic>>{};

  /// Opens (and creates) only the box for [binding].
  Future<Box<dynamic>> _ensureOpen({
    TenantBinding? binding,
    bool requireCurrent = true,
  }) async {
    final scope = binding ?? requireActiveTenant();
    if (requireCurrent && !isCurrentTenant(scope)) {
      throw StateError('تغير المتجر أو الفرع أثناء تنفيذ العملية.');
    }
    final name = scope.boxName(_baseBoxName);
    final cached = _boxes[name];
    if (cached != null && cached.isOpen) return cached;
    final opened = await Hive.openBox<dynamic>(name);
    if (requireCurrent && !isCurrentTenant(scope)) {
      throw StateError('تغير المتجر أو الفرع أثناء تنفيذ العملية.');
    }
    return _boxes[name] = opened;
  }

  /// Every record in the collection, skipping any that fail to decode.
  Future<List<T>> getAll({TenantBinding? scope}) async {
    final binding = scope ?? requireActiveTenant();
    final box = await _ensureOpen(binding: binding);
    final result = <T>[];
    for (final key in box.keys) {
      final decoded = _decode(box.get(key));
      if (decoded != null) result.add(decoded);
    }
    return result;
  }

  /// The record stored under [id], or `null`.
  Future<T?> getById(
    String id, {
    TenantBinding? scope,
    bool allowInactiveScope = false,
  }) async {
    final box = await _ensureOpen(
      binding: scope,
      requireCurrent: !allowInactiveScope,
    );
    return _decode(box.get(id));
  }

  /// Inserts or replaces [value] keyed by [id].
  Future<void> put(
    String id,
    T value, {
    TenantBinding? scope,
    bool allowInactiveScope = false,
  }) async {
    final box = await _ensureOpen(
      binding: scope,
      requireCurrent: !allowInactiveScope,
    );
    await box.put(id, value);
  }

  /// Stores [value] and all corresponding events as one recoverable operation.
  ///
  /// If queue persistence fails, the old cached value is restored when safe.
  /// Partial queue-write failures are retained with the local value so a
  /// possibly queued financial event can never outlive its matching record.
  Future<void> putAndEnqueue({
    required String id,
    required T value,
    required List<PendingWrite> operations,
    TenantBinding? scope,
  }) async {
    final binding = scope ?? requireActiveTenant();
    if (operations.isEmpty) {
      throw ArgumentError.value(operations, 'operations', 'Must not be empty.');
    }
    final box = await _ensureOpen(binding: binding);
    final existed = box.containsKey(id);
    final previous = box.get(id);
    try {
      await box.put(id, value);
    } on Object {
      final rollbackSucceeded = await _restoreValue(
        box,
        id,
        existed: existed,
        previous: previous,
      );
      throw SyncQueueWriteException(
        entity: collection,
        localWriteRetained: !rollbackSucceeded,
        queueMayContainOperation: false,
        rollbackSucceeded: rollbackSucceeded,
      );
    }

    final outcome = await _enqueueBatch(operations, scope: binding);
    if (outcome.success) return;
    if (outcome.mayContainOperations) {
      throw SyncQueueWriteException(
        entity: collection,
        localWriteRetained: true,
        queueMayContainOperation: true,
        rollbackSucceeded: false,
      );
    }

    final rollbackSucceeded = await _restoreValue(
      box,
      id,
      existed: existed,
      previous: previous,
    );
    throw SyncQueueWriteException(
      entity: collection,
      localWriteRetained: !rollbackSucceeded,
      queueMayContainOperation: false,
      rollbackSucceeded: rollbackSucceeded,
    );
  }

  /// Replaces the whole collection from the authoritative server snapshot.
  Future<void> replaceAll(List<T> values, {TenantBinding? scope}) async {
    final box = await _ensureOpen(binding: scope);
    await box.clear();
    for (final value in values) {
      final id = _idOf(value);
      if (id != null) await box.put(id, value);
    }
  }

  /// Removes the record under [id].
  Future<void> delete(String id, {TenantBinding? scope}) async {
    final box = await _ensureOpen(binding: scope);
    await box.delete(id);
  }

  /// Removes [id] and queues its deletion, restoring it if queuing fails.
  Future<void> deleteAndEnqueue({
    required String id,
    required PendingWrite operation,
    TenantBinding? scope,
  }) async {
    final binding = scope ?? requireActiveTenant();
    final box = await _ensureOpen(binding: binding);
    final existed = box.containsKey(id);
    final previous = box.get(id);
    try {
      await box.delete(id);
    } on Object {
      final rollbackSucceeded = await _restoreValue(
        box,
        id,
        existed: existed,
        previous: previous,
      );
      throw SyncQueueWriteException(
        entity: collection,
        localWriteRetained: !rollbackSucceeded,
        queueMayContainOperation: false,
        rollbackSucceeded: rollbackSucceeded,
      );
    }

    final outcome = await _enqueueBatch(<PendingWrite>[
      operation,
    ], scope: binding);
    if (outcome.success) return;
    if (outcome.mayContainOperations) {
      throw SyncQueueWriteException(
        entity: collection,
        localWriteRetained: true,
        queueMayContainOperation: true,
        rollbackSucceeded: false,
      );
    }

    final rollbackSucceeded = await _restoreValue(
      box,
      id,
      existed: existed,
      previous: previous,
    );
    throw SyncQueueWriteException(
      entity: collection,
      localWriteRetained: false,
      queueMayContainOperation: false,
      rollbackSucceeded: rollbackSucceeded,
    );
  }

  Future<bool> _restoreValue(
    Box<dynamic> box,
    String id, {
    required bool existed,
    required Object? previous,
  }) async {
    try {
      if (existed) {
        await box.put(id, previous);
      } else {
        await box.delete(id);
      }
      return true;
    } on Object {
      return false;
    }
  }

  /// Whether a record exists under [id].
  Future<bool> exists(String id, {TenantBinding? scope}) async {
    final box = await _ensureOpen(binding: scope);
    return box.containsKey(id);
  }

  /// Number of stored records.
  Future<int> count({TenantBinding? scope}) async {
    final box = await _ensureOpen(binding: scope);
    return box.length;
  }

  /// Extracts the identifier used as the Hive key.
  ///
  /// Repositories override this; the default returns `null`, which simply
  /// means the record cannot be keyed.
  String? _idOf(T value) => null;

  /// Adds one local operation to the durable queue.
  ///
  /// Returns false if there is no active tenant or persistence fails. A
  /// partial write that could not be cleaned up throws
  /// [SyncQueueWriteException]. The operation is always bound to the immutable
  /// scope captured for this call.
  static Future<bool> enqueue({
    required String entity,
    required String entityId,
    required PendingOperationType type,
    required Map<String, dynamic> payload,
    TenantBinding? scope,
  }) async {
    final binding = scope ?? activeTenantBinding;
    if (binding == null) return false;
    final outcome = await _enqueueBatch(<PendingWrite>[
      PendingWrite(
        entity: entity,
        entityId: entityId,
        type: type,
        payload: payload,
      ),
    ], scope: binding);
    if (outcome.mayContainOperations) {
      throw SyncQueueWriteException(
        entity: entity,
        localWriteRetained: true,
        queueMayContainOperation: true,
        rollbackSucceeded: false,
      );
    }
    return outcome.success;
  }

  static Future<_EnqueueOutcome> _enqueueBatch(
    List<PendingWrite> writes, {
    required TenantBinding scope,
  }) async {
    if (!isCurrentTenant(scope)) return const _EnqueueOutcome.failed();
    if (failQueueWritesForTesting) return const _EnqueueOutcome.failed();

    late final Box<dynamic> box;
    try {
      box = await Hive.openBox<dynamic>(pendingBoxName);
    } on Object {
      return const _EnqueueOutcome.failed();
    }
    if (!isCurrentTenant(scope)) return const _EnqueueOutcome.failed();

    final operations = <PendingOperation>[];
    try {
      final wallClock = DateTime.now();
      final latestPendingAt = box.values
          .whereType<PendingOperation>()
          .fold<DateTime?>(
            null,
            (DateTime? latest, PendingOperation operation) =>
                latest == null || operation.createdAt.isAfter(latest)
                ? operation.createdAt
                : latest,
          );
      var nextTime =
          latestPendingAt != null && !wallClock.isAfter(latestPendingAt)
          ? latestPendingAt.add(const Duration(microseconds: 1))
          : wallClock;
      for (final write in writes) {
        operations.add(
          PendingOperation(
            id: newLocalId('op'),
            entity: write.entity,
            entityId: write.entityId,
            type: write.type,
            payload: write.payload,
            createdAt: nextTime,
            userId: scope.userId,
            storeId: scope.storeId,
            branchId: scope.branchId,
          ),
        );
        nextTime = nextTime.add(const Duration(microseconds: 1));
      }
      await box.putAll(<String, PendingOperation>{
        for (final operation in operations) operation.id: operation,
      });
      return const _EnqueueOutcome.success();
    } on Object {
      if (operations.isEmpty) return const _EnqueueOutcome.failed();
      var cleanupSucceeded = true;
      try {
        await box.deleteAll(operations.map((PendingOperation op) => op.id));
      } on Object {
        cleanupSucceeded = false;
      }
      return _EnqueueOutcome.failed(mayContainOperations: !cleanupSucceeded);
    }
  }

  /// Every queued operation for the current workspace, oldest first.
  static Future<List<PendingOperation>> pendingOperations({
    TenantBinding? scope,
  }) async {
    final binding = scope ?? activeTenantBinding;
    if (binding == null) return <PendingOperation>[];
    if (!isCurrentTenant(binding)) return <PendingOperation>[];
    final box = await Hive.openBox<dynamic>(pendingBoxName);
    if (!isCurrentTenant(binding)) return <PendingOperation>[];
    final operations =
        box.values.whereType<PendingOperation>().where(binding.matches).toList()
          ..sort(
            (PendingOperation a, PendingOperation b) =>
                a.createdAt.compareTo(b.createdAt),
          );
    return operations;
  }

  /// Number of operations still waiting to sync for the active workspace.
  static Future<int> pendingCount({TenantBinding? scope}) async =>
      (await pendingOperations(scope: scope)).length;

  /// Removes operations that have been successfully applied.
  static Future<void> clearPending(Iterable<String> ids) async {
    final box = await Hive.openBox<dynamic>(pendingBoxName);
    await box.deleteAll(ids);
  }

  /// Whether a runnable device is present; offline behaviour does not depend
  /// on this, it only marks the sync queue as flushable.
  static bool get hasNetworkPath {
    try {
      return Directory.systemTemp.existsSync();
    } on Object {
      return false;
    }
  }
}

class _EnqueueOutcome {
  const _EnqueueOutcome.success()
    : success = true,
      mayContainOperations = false;
  const _EnqueueOutcome.failed({this.mayContainOperations = false})
    : success = false;

  final bool success;
  final bool mayContainOperations;
}
