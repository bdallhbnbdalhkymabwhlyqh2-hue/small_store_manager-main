import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/application/auth_providers.dart';
import '../data/hive_data_source.dart';
import 'network_monitor.dart';
import 'sync_service.dart';
import 'supabase_sync_adapter.dart';

/// Network monitor, overridable in tests.
final networkMonitorProvider = Provider<NetworkMonitor>((ref) {
  return NetworkMonitor();
});

/// Current connection hint plus subsequent connectivity changes.
///
/// Connectivity describes the available network interface, not guaranteed
/// internet access; the sync service still handles request failures itself.
final networkStatusProvider = StreamProvider<bool>((ref) async* {
  final monitor = ref.watch(networkMonitorProvider);
  yield await monitor.isOnline();
  yield* monitor.onStatusChange;
});

/// The synchronisation worker, backed by the configured Supabase client.
final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    adapter: SupabaseSyncAdapter(client: ref.watch(supabaseClientProvider)),
    monitor: ref.watch(networkMonitorProvider),
  );
});

/// Revision observed by Hive-backed repository providers. A completed online
/// sync bumps it so remote pull changes become visible throughout the UI.
final syncDataRevisionProvider =
    NotifierProvider<SyncDataRevisionNotifier, int>(
      SyncDataRevisionNotifier.new,
    );

class SyncDataRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Current sync state, surfaced in the UI.
@immutable
class SyncState {
  const SyncState({this.isSyncing = false, this.pending = 0, this.lastError});

  /// Whether a run is in progress.
  final bool isSyncing;

  /// Operations still waiting to reach the server.
  final int pending;

  /// Reason the last run stopped early, when it did.
  final String? lastError;

  /// Whether everything has reached the server.
  bool get isSynced => pending == 0 && !isSyncing && lastError == null;

  /// Returns a copy with the given fields replaced.
  SyncState copyWith({
    bool? isSyncing,
    int? pending,
    String? lastError,
    bool clearError = false,
  }) {
    return SyncState(
      isSyncing: isSyncing ?? this.isSyncing,
      pending: pending ?? this.pending,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Sync state plus the triggers that drive it.
///
/// Sync is event-driven rather than a permanently running service: it starts on
/// session restore, on connectivity returning, and on demand. A subscription
/// owned by this notifier listens for connectivity changes.
class SyncController extends Notifier<SyncState> {
  StreamSubscription<bool>? _connectivitySub;

  @override
  SyncState build() {
    ref.onDispose(() => _connectivitySub?.cancel());
    _listenForConnectivity();
    // Fire once the first frame is scheduled so Hive is initialised; a queued
    // count alone is also refreshed here.
    Future<void>.microtask(refresh);
    return const SyncState();
  }

  void _listenForConnectivity() {
    _connectivitySub = ref
        .read(networkMonitorProvider)
        .onStatusChange
        .listen(
          (bool online) {
            if (online) unawaited(_syncFromConnectivity());
          },
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('Connectivity listener failed: $error\n$stackTrace');
          },
        );
  }

  /// Recomputes the pending count without pushing anything.
  Future<void> refresh() async {
    try {
      final pending = await HiveDataSource.pendingCount();
      if (ref.mounted) state = state.copyWith(pending: pending);
    } on Object catch (error, stackTrace) {
      debugPrint('Could not refresh pending sync count: $error\n$stackTrace');
      if (ref.mounted) state = state.copyWith(lastError: '$error');
    }
  }

  Future<void> _syncFromConnectivity() async {
    try {
      await syncNow();
    } on Object catch (error, stackTrace) {
      debugPrint('Connectivity-triggered sync failed: $error\n$stackTrace');
      if (ref.mounted) {
        state = state.copyWith(isSyncing: false, lastError: '$error');
      }
    }
  }

  /// Pushes and pulls if the app holds a Supabase session.
  ///
  /// Requires a valid Supabase session before replaying the queue.
  Future<void> syncNow() async {
    if (!ref.mounted || state.isSyncing) return;
    state = state.copyWith(isSyncing: true, clearError: true);

    try {
      final session = ref.read(authServiceProvider).currentSession;
      if (session == null) {
        final pending = await HiveDataSource.pendingCount();
        if (ref.mounted) {
          state = state.copyWith(isSyncing: false, pending: pending);
        }
        return;
      }

      final summary = await ref.read(syncServiceProvider).syncNow();
      if (!ref.mounted) return;
      if (summary.remaining >= 0) {
        // The service always attempts a pull on an online run. Refresh even
        // when it reports an error because earlier pages may have been merged.
        ref.read(syncDataRevisionProvider.notifier).bump();
      }
      state = state.copyWith(
        isSyncing: false,
        pending: summary.remaining < 0
            ? await HiveDataSource.pendingCount()
            : summary.remaining,
        lastError: summary.lastError,
        clearError: summary.lastError == null,
      );
    } on Object catch (error, stackTrace) {
      debugPrint('Sync controller failed: $error\n$stackTrace');
      if (!ref.mounted) return;
      var pending = state.pending;
      try {
        pending = await HiveDataSource.pendingCount();
      } on Object catch (countError, countStackTrace) {
        debugPrint(
          'Could not read pending count after sync failure: '
          '$countError\n$countStackTrace',
        );
      }
      if (!ref.mounted) return;
      state = state.copyWith(
        isSyncing: false,
        pending: pending,
        lastError: '$error',
      );
    }
  }
}

/// Sync state provider.
final syncControllerProvider = NotifierProvider<SyncController, SyncState>(
  SyncController.new,
);

/// Direct access to the pending count, for the UI.
final pendingSyncCountProvider = FutureProvider<int>((ref) {
  ref.watch(syncControllerProvider);
  return HiveDataSource.pendingCount();
});
