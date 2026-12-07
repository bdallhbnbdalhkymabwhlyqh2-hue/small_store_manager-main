import '../data/hive_data_source.dart';
import '../error/api_exception.dart';
import 'network_monitor.dart';
import 'pending_operation.dart';
import 'supabase_sync_adapter.dart';

/// Outcome of one synchronisation run.
class SyncSummary {
  const SyncSummary({
    required this.attempted,
    required this.succeeded,
    required this.remaining,
    this.lastError,
  });

  /// A run skipped because the device reported no connectivity.
  static const SyncSummary skipped = SyncSummary(
    attempted: 0,
    succeeded: 0,
    remaining: -1,
  );

  /// Operations this run tried to push.
  final int attempted;

  /// Operations confirmed by the server and removed from the queue.
  final int succeeded;

  /// Operations still queued afterwards; `-1` when the run was skipped.
  final int remaining;

  /// Reason the run stopped early, when it did.
  final String? lastError;

  /// Whether push and pull completed without queued work or an error.
  bool get isFullySynced => remaining == 0 && lastError == null;
}

/// Pushes queued events and pulls remote changes through Supabase.
///
/// This class upholds the sync guarantees:
/// * an operation is removed **only** after a confirmed success;
/// * events are sent in creation order and a failure leaves that and every
///   later operation queued, so stock deltas are never collapsed;
/// * runs are serialised, so a second call cannot double-send.
class SyncService {
  SyncService({required SyncAdapter adapter, NetworkMonitor? monitor})
    : _adapter = adapter,
      _monitor = monitor ?? NetworkMonitor();

  final SyncAdapter _adapter;
  final NetworkMonitor _monitor;

  bool _running = false;

  /// Whether a run is currently in progress.
  bool get isRunning => _running;

  /// Pushes queued operations to the server, oldest first.
  ///
  /// Safe to call repeatedly; a call made while a run is active returns
  /// immediately instead of sending the same operation twice.
  Future<SyncSummary> syncNow() async {
    if (_running) {
      return SyncSummary(
        attempted: 0,
        succeeded: 0,
        remaining: await HiveDataSource.pendingCount(),
      );
    }

    _running = true;
    try {
      return await _run();
    } finally {
      _running = false;
    }
  }

  Future<SyncSummary> _run() async {
    if (!await _monitor.isOnline()) {
      // Offline: leave the queue untouched so nothing is lost.
      return SyncSummary.skipped;
    }

    final runScope = HiveDataSource.activeTenantBinding;
    if (runScope == null) {
      // Legacy/unbound work is preserved locally and is never replayed.
      return SyncSummary.skipped;
    }

    // Keep deltas and receipt IDs intact. Compacting this queue can combine
    // distinct stock changes and strand older operation IDs.
    final queued = await HiveDataSource.pendingOperations();

    final applied = <String>[];
    var attempted = 0;
    String? failure;

    for (final operation in queued) {
      if (!HiveDataSource.isCurrentTenant(runScope)) {
        failure =
            'Active store or branch changed; remaining work was retained.';
        break;
      }
      if (!runScope.matches(operation)) {
        failure = 'A queued operation belongs to a different workspace.';
        break;
      }
      attempted++;
      try {
        await _adapter.push(operation);
        // Confirmed by the server - only now is it safe to drop.
        applied.add(operation.id);
      } on ApiException catch (error) {
        failure = error.message;
        // Stop immediately: later operations may depend on this one, and
        // stopping keeps the queue consistent and replayable.
        break;
      } on Object catch (error) {
        failure = '$error';
        break;
      }
    }

    if (applied.isNotEmpty) {
      await HiveDataSource.clearPending(applied);
    }

    if (HiveDataSource.isCurrentTenant(runScope)) {
      try {
        await _adapter.pull(await HiveDataSource.pendingOperations());
      } on Object catch (error) {
        failure ??= '$error';
      }
    } else {
      failure ??= 'Active store or branch changed; remote pull was skipped.';
    }

    return SyncSummary(
      attempted: attempted,
      succeeded: applied.length,
      remaining: await HiveDataSource.pendingCount(),
      lastError: failure,
    );
  }
}

/// Preserves queued events in creation order.
///
/// Kept for existing callers of the former `collapse` helper. Coalescing is
/// unsafe for this event queue because stock changes and invoice operations
/// carry separate idempotency receipts.
List<PendingOperation> collapse(List<PendingOperation> operations) {
  return List<PendingOperation>.of(operations)..sort(
    (PendingOperation a, PendingOperation b) =>
        a.createdAt.compareTo(b.createdAt),
  );
}
