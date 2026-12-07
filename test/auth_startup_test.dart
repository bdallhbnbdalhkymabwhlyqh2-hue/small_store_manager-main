import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;
import 'package:small_store_manager/core/offline/sync_providers.dart';
import 'package:small_store_manager/core/tenant/tenant_scope.dart';
import 'package:small_store_manager/features/auth/application/auth_providers.dart';
import 'package:small_store_manager/features/auth/application/auth_service.dart';
import 'package:small_store_manager/features/auth/application/auth_state_provider.dart';
import 'package:small_store_manager/features/auth/domain/auth_models.dart';

class _FakeAuthService implements AuthService {
  _FakeAuthService({
    this.user,
    this.scopeResolution = TenantScopeResolution.checking,
    this.throwsOnRestore = false,
    this.restoreCompleter,
    this.signUpUser,
    this.loginUser,
  });

  AuthUser? user;
  final TenantScopeResolution scopeResolution;
  final bool throwsOnRestore;
  final Completer<AuthUser?>? restoreCompleter;
  final AuthUser? signUpUser;
  final AuthUser? loginUser;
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
  TenantScopeResolution scopeResolutionFor(String userId) => scopeResolution;

  @override
  Future<TenantScopeResolution> retryTenantScopeResolution() async =>
      scopeResolution;

  @override
  Stream<AuthUser?> get authStateChanges => _authChanges.stream;

  void emit(AuthUser? next) {
    user = next;
    _authChanges.add(next);
  }

  @override
  Future<AuthUser?> restoreSession() async {
    if (throwsOnRestore) throw StateError('session storage unavailable');
    if (restoreCompleter != null) return restoreCompleter!.future;
    return user;
  }

  @override
  Future<AuthUser> login({
    required String identifier,
    required String password,
  }) async {
    final next = loginUser;
    if (next == null) throw StateError('No fake login user was configured');
    emit(next);
    return next;
  }

  @override
  Future<AuthUser?> signUp({
    required String email,
    required String phone,
    required String password,
    required String fullName,
    required String storeName,
  }) async {
    user = signUpUser;
    if (user != null) _authChanges.add(user);
    return signUpUser;
  }

  @override
  Future<void> logout() async => emit(null);
}

class _StubSync extends SyncController {
  _StubSync({this.throwsOnSync = false});
  final bool throwsOnSync;

  @override
  SyncState build() => const SyncState();

  @override
  Future<void> syncNow() async {
    if (throwsOnSync) throw StateError('sync failed');
  }
}

ProviderContainer _container({
  required AuthService service,
  bool syncThrows = false,
}) {
  return ProviderContainer(
    overrides: [
      authServiceProvider.overrideWithValue(service),
      syncControllerProvider.overrideWith(
        () => _StubSync(throwsOnSync: syncThrows),
      ),
    ],
  );
}

Future<AuthState> _settle(ProviderContainer container) async {
  container.read(authStateProvider);
  for (var i = 0; i < 50; i++) {
    await Future<void>.delayed(Duration.zero);
    final state = container.read(authStateProvider);
    if (state.status != AuthStatus.restoring) return state;
  }
  return container.read(authStateProvider);
}

void main() {
  test('no Supabase session leaves the app unauthenticated', () async {
    final service = _FakeAuthService();
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);
    expect((await _settle(container)).status, AuthStatus.unauthenticated);
  });

  test('restored Supabase session authenticates the app', () async {
    final service = _FakeAuthService(
      user: const AuthUser(id: 'auth-user-1', phone: '771234567'),
    );
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);
    expect((await _settle(container)).status, AuthStatus.authenticated);
  });

  test(
    'restored session keeps membership loading distinct from no selection',
    () async {
      final service = _FakeAuthService(
        user: const AuthUser(id: 'membership-pending-user'),
        scopeResolution: TenantScopeResolution.checking,
      );
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      final state = await _settle(container);
      expect(state.isAuthenticated, isTrue);
      expect(state.tenantScopeStatus, TenantScopeResolution.checking);
    },
  );

  test(
    'successful membership lookup with no branch requires selection',
    () async {
      final service = _FakeAuthService(
        user: const AuthUser(id: 'branchless-user'),
        scopeResolution: TenantScopeResolution.selectionRequired,
      );
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      final state = await _settle(container);
      expect(state.tenantScopeStatus, TenantScopeResolution.selectionRequired);
    },
  );

  test('temporary membership lookup failure remains unavailable', () async {
    final service = _FakeAuthService(
      user: const AuthUser(id: 'offline-membership-user'),
      scopeResolution: TenantScopeResolution.unavailable,
    );
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);

    final state = await _settle(container);
    expect(state.isAuthenticated, isTrue);
    expect(state.tenantScopeStatus, TenantScopeResolution.unavailable);
  });

  test('restore failure signs out instead of leaving the splash', () async {
    final service = _FakeAuthService(throwsOnRestore: true);
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);
    expect((await _settle(container)).status, AuthStatus.unauthenticated);
  });

  test(
    'a stalled session restore eventually leaves the splash state',
    () async {
      final restore = Completer<AuthUser?>();
      final service = _FakeAuthService(restoreCompleter: restore);
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      container.read(authStateProvider);
      expect(container.read(authStateProvider).status, AuthStatus.restoring);

      await Future<void>.delayed(
        AuthNotifier.sessionRestoreTimeout + const Duration(milliseconds: 20),
      );

      expect(
        container.read(authStateProvider).status,
        AuthStatus.unauthenticated,
      );
      restore.complete(null);
    },
  );

  test(
    'Supabase auth events update the Riverpod identity projection',
    () async {
      final service = _FakeAuthService();
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);
      await _settle(container);

      const signedInUser = AuthUser(id: 'event-user', phone: '+967771234567');
      service.emit(signedInUser);
      expect(container.read(authStateProvider).user, signedInUser);
      expect(container.read(authStateProvider).isAuthenticated, isTrue);

      service.emit(null);
      expect(container.read(authStateProvider).user, isNull);
      expect(container.read(authStateProvider).isAuthenticated, isFalse);
    },
  );

  test('sync failure after restore does not sign the user out', () async {
    final service = _FakeAuthService(user: const AuthUser(id: 'auth-user-1'));
    final container = _container(service: service, syncThrows: true);
    addTearDown(container.dispose);
    addTearDown(service.dispose);
    expect((await _settle(container)).status, AuthStatus.authenticated);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(container.read(authStateProvider).status, AuthStatus.authenticated);
  });

  test('sign out clears AuthState and its current user', () async {
    final service = _FakeAuthService(user: const AuthUser(id: 'auth-user-1'));
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);

    await _settle(container);
    await container.read(authStateProvider.notifier).logout();

    expect(
      container.read(authStateProvider).status,
      AuthStatus.unauthenticated,
    );
    expect(container.read(authServiceProvider).currentUser, isNull);
    expect(container.read(authServiceProvider).hasSession, isFalse);
  });

  test('rapid logout and login follows the current Supabase session', () async {
    final service = _FakeAuthService(
      loginUser: const AuthUser(id: 'auth-user-2', phone: '+967771234567'),
    );
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);
    await _settle(container);

    final notifier = container.read(authStateProvider.notifier);
    expect(
      await notifier.login(identifier: '771234567', password: 'password'),
      isTrue,
    );
    await notifier.logout();
    expect(container.read(authStateProvider).isAuthenticated, isFalse);

    expect(
      await notifier.login(identifier: '771234567', password: 'password'),
      isTrue,
    );
    expect(container.read(authStateProvider).user?.id, 'auth-user-2');
  });

  test(
    'phone sign up authenticates only when Supabase returns a session',
    () async {
      final service = _FakeAuthService(
        signUpUser: const AuthUser(id: 'new-user', phone: '771234567'),
      );
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      final result = await container
          .read(authStateProvider.notifier)
          .signUp(
            email: 'new@example.com',
            phone: '0771234567',
            password: 'safe-password',
            fullName: 'Store owner',
            storeName: 'Sample store',
          );

      expect(result, isTrue);
      expect(
        container.read(authStateProvider).status,
        AuthStatus.authenticated,
      );
    },
  );

  test('phone confirmation leaves sign-up unauthenticated', () async {
    final service = _FakeAuthService();
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);

    final result = await container
        .read(authStateProvider.notifier)
        .signUp(
          email: 'new@example.com',
          phone: '771234567',
          password: 'safe-password',
          fullName: 'Store owner',
          storeName: 'Sample store',
        );

    expect(result, isTrue);
    expect(
      container.read(authStateProvider).status,
      AuthStatus.unauthenticated,
    );
  });

  test(
    'a newer signed-out event wins over an in-flight session restore',
    () async {
      final restore = Completer<AuthUser?>();
      final service = _FakeAuthService(restoreCompleter: restore);
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      container.read(authStateProvider);
      service.emit(null);
      restore.complete(const AuthUser(id: 'stale-user'));
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(authStateProvider).status,
        AuthStatus.unauthenticated,
      );
    },
  );

  test(
    'Test 1 - Restoring state: starts with AuthStatus.restoring before completing',
    () async {
      final restore = Completer<AuthUser?>();
      final service = _FakeAuthService(restoreCompleter: restore);
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      expect(container.read(authStateProvider).status, AuthStatus.restoring);
      restore.complete(null);
    },
  );

  test(
    'Test 2 - Persisted authenticated session resolves authenticated',
    () async {
      final service = _FakeAuthService(
        user: const AuthUser(id: 'persisted-user', phone: '771234567'),
      );
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      final settled = await _settle(container);
      expect(settled.status, AuthStatus.authenticated);
      expect(settled.user?.id, 'persisted-user');
    },
  );

  test('Test 3 - No session leaves app unauthenticated', () async {
    final service = _FakeAuthService(user: null);
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);

    final settled = await _settle(container);
    expect(settled.status, AuthStatus.unauthenticated);
    expect(settled.user, isNull);
  });

  test(
    'Test 4 - Offline does not mean signed out: restore failure with existing session keeps authenticated',
    () async {
      final service = _FakeAuthService(
        user: const AuthUser(id: 'offline-user', phone: '771234567'),
        throwsOnRestore: true,
      );
      final container = _container(service: service);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      final settled = await _settle(container);
      expect(settled.status, AuthStatus.authenticated);
      expect(settled.user?.id, 'offline-user');
    },
  );

  test(
    'Test 5 - Sync failure does not block startup or revert authenticated state',
    () async {
      final service = _FakeAuthService(
        user: const AuthUser(id: 'offline-user-sync', phone: '771234567'),
      );
      final container = _container(service: service, syncThrows: true);
      addTearDown(container.dispose);
      addTearDown(service.dispose);

      final settled = await _settle(container);
      expect(settled.status, AuthStatus.authenticated);
      expect(settled.user?.id, 'offline-user-sync');
    },
  );

  test('Test 6 - Logout clears session and moves to unauthenticated', () async {
    final service = _FakeAuthService(
      user: const AuthUser(id: 'logout-user', phone: '771234567'),
    );
    final container = _container(service: service);
    addTearDown(container.dispose);
    addTearDown(service.dispose);

    final settled = await _settle(container);
    expect(settled.status, AuthStatus.authenticated);

    await container.read(authStateProvider.notifier).logout();
    expect(
      container.read(authStateProvider).status,
      AuthStatus.unauthenticated,
    );
    expect(container.read(authStateProvider).user, isNull);
  });
}
