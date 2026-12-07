import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/offline/network_monitor.dart';
import 'package:small_store_manager/core/offline/pending_operation.dart';
import 'package:small_store_manager/core/offline/sync_providers.dart';
import 'package:small_store_manager/core/offline/sync_service.dart';
import 'package:small_store_manager/core/offline/supabase_sync_adapter.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/core/tenant/tenant_scope.dart';
import 'package:small_store_manager/features/auth/application/auth_providers.dart';
import 'package:small_store_manager/features/auth/application/auth_service.dart';
import 'package:small_store_manager/features/auth/application/auth_state_provider.dart';
import 'package:small_store_manager/features/auth/domain/auth_models.dart';

class _FakeAuthService implements AuthService {
  _FakeAuthService({this.user});

  AuthUser? user;
  final StreamController<AuthUser?> _authChanges =
      StreamController<AuthUser?>.broadcast(sync: true);

  Future<void> dispose() => _authChanges.close();

  @override
  bool get hasSession => user != null;

  @override
  supabase.Session? get currentSession {
    final currentUser = user;
    if (currentUser == null) return null;
    return supabase.Session(
      accessToken: 'test-access-token',
      tokenType: 'bearer',
      user: supabase.User(
        id: currentUser.id,
        appMetadata: const <String, dynamic>{},
        userMetadata: const <String, dynamic>{},
        aud: 'authenticated',
        createdAt: '',
      ),
    );
  }

  @override
  AuthUser? get currentUser => user;

  @override
  TenantScopeResolution scopeResolutionFor(String userId) =>
      TenantScopeResolution.checking;

  @override
  Future<TenantScopeResolution> retryTenantScopeResolution() async =>
      TenantScopeResolution.unavailable;

  @override
  Stream<AuthUser?> get authStateChanges => _authChanges.stream;

  @override
  Future<AuthUser?> restoreSession() async => user;

  @override
  Future<AuthUser> login({
    required String identifier,
    required String password,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<AuthUser?> signUp({
    required String email,
    required String phone,
    required String password,
    required String fullName,
    required String storeName,
  }) async => null;

  @override
  Future<void> logout() async {
    user = null;
    HiveDataSource.clearActiveTenant();
    _authChanges.add(null);
  }
}

class _OnlineWithoutEvents extends NetworkMonitor {
  @override
  Future<bool> isOnline() async => true;

  @override
  Stream<bool> get onStatusChange => const Stream<bool>.empty();
}

class _CountingAdapter implements SyncAdapter {
  var pushes = 0;
  var pulls = 0;

  @override
  Future<void> push(PendingOperation operation) async => pushes++;

  @override
  Future<void> pull(List<PendingOperation> pending) async => pulls++;
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sync_provider_test');
    Hive.init(tempDir.path);
    LocalStorage.registerAdapters();
  });

  tearDown(() async {
    await Hive.close();
    HiveDataSource.resetTenantScopeForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('sync does not push or pull before Supabase has a session', () async {
    final adapter = _CountingAdapter();
    final service = _FakeAuthService();
    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWithValue(service),
        networkMonitorProvider.overrideWithValue(_OnlineWithoutEvents()),
        syncServiceProvider.overrideWithValue(
          SyncService(adapter: adapter, monitor: _OnlineWithoutEvents()),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(service.dispose);

    await container.read(syncControllerProvider.notifier).syncNow();

    expect(adapter.pushes, 0);
    expect(adapter.pulls, 0);
    expect(container.read(syncControllerProvider).isSyncing, isFalse);
    expect(container.read(syncControllerProvider).lastError, isNull);
  });

  test('restored session permits sync and logout blocks later sync', () async {
    final adapter = _CountingAdapter();
    final service = _FakeAuthService(user: const AuthUser(id: 'auth-user-1'));
    HiveDataSource.setActiveTenant(
      userId: 'auth-user-1',
      storeId: 'auth-store-1',
      branchId: 'auth-branch-1',
    );
    await HiveDataSource.enqueue(
      entity: 'products',
      entityId: 'product-1',
      type: PendingOperationType.update,
      payload: <String, dynamic>{'id': 'product-1'},
    );
    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWithValue(service),
        networkMonitorProvider.overrideWithValue(_OnlineWithoutEvents()),
        syncServiceProvider.overrideWithValue(
          SyncService(adapter: adapter, monitor: _OnlineWithoutEvents()),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(service.dispose);

    container.read(authStateProvider);
    for (var i = 0; i < 50 && adapter.pulls == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(container.read(authStateProvider).isAuthenticated, isTrue);
    expect(adapter.pushes, 1);
    expect(adapter.pulls, 1);
    for (var i = 0; i < 50; i++) {
      if (!container.read(syncControllerProvider).isSyncing) break;
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }

    await container.read(authStateProvider.notifier).logout();
    expect(HiveDataSource.hasActiveTenant, isFalse);
    expect(
      await HiveDataSource.enqueue(
        entity: 'products',
        entityId: 'product-2',
        type: PendingOperationType.update,
        payload: <String, dynamic>{'id': 'product-2'},
      ),
      isFalse,
    );
    adapter
      ..pushes = 0
      ..pulls = 0;
    await container.read(syncControllerProvider.notifier).syncNow();

    expect(adapter.pushes, 0);
    expect(adapter.pulls, 0);
    expect(await HiveDataSource.pendingCount(), 0);
  });
}
