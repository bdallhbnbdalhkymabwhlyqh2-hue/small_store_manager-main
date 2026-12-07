import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/error/api_exception.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/tenant/tenant_scope.dart';
import '../../../core/utils/yemeni_phone.dart';
import '../application/auth_providers.dart';
import '../application/auth_service.dart';
import '../domain/auth_models.dart';

/// Where the user is in the authentication lifecycle.
enum AuthStatus {
  /// Supabase Auth is restoring or refreshing its SDK-managed session.
  restoring,

  /// No valid session; show the login screen.
  unauthenticated,

  /// A login request is in flight.
  authenticating,

  /// A valid session exists.
  authenticated,

  /// Login failed; [AuthState.error] carries the reason.
  failure,
}

/// Immutable authentication state consumed by the UI and the router.
@immutable
class AuthState {
  const AuthState({
    this.status = AuthStatus.restoring,
    this.user,
    this.tenantScopeStatus = TenantScopeResolution.checking,
    this.error,
    this.isSubmitting = false,
  });

  /// Convenience constructor for "no session".
  const AuthState.signedOut()
    : status = AuthStatus.unauthenticated,
      user = null,
      tenantScopeStatus = TenantScopeResolution.checking,
      error = null,
      isSubmitting = false;

  /// Current lifecycle position.
  final AuthStatus status;

  /// The signed-in user, when authenticated.
  final AuthUser? user;

  /// Membership lookup lifecycle for the current user. A temporary lookup
  /// failure is distinct from a successful lookup that requires selection.
  final TenantScopeResolution tenantScopeStatus;

  /// Failure message from the last login attempt.
  final String? error;

  /// Whether a login request is currently in flight.
  final bool isSubmitting;

  /// Whether a valid session exists.
  bool get isAuthenticated => status == AuthStatus.authenticated;

  /// Whether an existing session is being restored.
  bool get isRestoring => status == AuthStatus.restoring;

  /// Copy with the given fields replaced.
  AuthState copyWith({
    AuthStatus? status,
    AuthUser? user,
    TenantScopeResolution? tenantScopeStatus,
    String? error,
    bool? isSubmitting,
    bool clearError = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      tenantScopeStatus: tenantScopeStatus ?? this.tenantScopeStatus,
      error: clearError ? null : (error ?? this.error),
      isSubmitting: isSubmitting ?? this.isSubmitting,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthState &&
          other.status == status &&
          other.user == user &&
          other.tenantScopeStatus == tenantScopeStatus &&
          other.error == error &&
          other.isSubmitting == isSubmitting;

  @override
  int get hashCode =>
      Object.hash(status, user, tenantScopeStatus, error, isSubmitting);
}

/// Projects Supabase Auth changes into Riverpod and drives auth commands.
///
/// Screens use this notifier; Supabase remains the only session and identity
/// authority. The notifier keeps only UI lifecycle/error state.
class AuthNotifier extends Notifier<AuthState> {
  /// Prevents a stalled token refresh from keeping startup on the splash.
  /// A later Supabase auth event can still update the state after this expires.
  @visibleForTesting
  static const Duration sessionRestoreTimeout = Duration(seconds: 10);

  StreamSubscription<AuthUser?>? _authSubscription;
  int _authEventRevision = 0;
  bool _lastSyncSessionReady = false;

  @override
  AuthState build() {
    ref.onDispose(() => _authSubscription?.cancel());
    _listenForAuthChanges();
    _restore();
    return const AuthState();
  }

  AuthService get _service => ref.read(authServiceProvider);

  void _listenForAuthChanges() {
    try {
      _authSubscription = _service.authStateChanges.listen(
        (AuthUser? _) {
          if (!ref.mounted) return;
          final service = _service;
          final user = service.currentUser;
          final scopeReady = _hasActiveWorkspaceFor(user);
          // Supabase may publish its locally restored but expired session
          // before completing refresh. Keep the splash state until getSession
          // decides whether that session can be recovered.
          if (user == null && service.currentSession != null) return;
          _authEventRevision++;
          state = user == null
              ? const AuthState.signedOut()
              : AuthState(
                  status: AuthStatus.authenticated,
                  user: user,
                  tenantScopeStatus: _tenantScopeStatusFor(user),
                );
          if (scopeReady && !_lastSyncSessionReady) {
            _scheduleAuthenticatedSync();
          }
          _lastSyncSessionReady = scopeReady;
        },
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('Supabase auth stream failed: $error\n$stackTrace');
          if (!ref.mounted) return;
          final currentUser = _service.currentUser;
          final scopeReady = _hasActiveWorkspaceFor(currentUser);
          state = currentUser == null
              ? const AuthState.signedOut()
              : AuthState(
                  status: AuthStatus.authenticated,
                  user: currentUser,
                  tenantScopeStatus: _tenantScopeStatusFor(currentUser),
                );
          if (scopeReady && !_lastSyncSessionReady) {
            _scheduleAuthenticatedSync();
          }
          _lastSyncSessionReady = scopeReady;
        },
      );
    } on Object catch (error) {
      // Missing backend configuration must not prevent local app startup.
      debugPrint('Supabase auth listener unavailable: $error');
    }
  }

  /// Reads the session already restored by Supabase's SDK.
  ///
  /// Guaranteed to leave [AuthStatus.restoring]: a storage or unexpected
  /// failure signs the user out instead of leaving the UI on the splash.
  Future<void> _restore() async {
    final restoreRevision = _authEventRevision;
    try {
      final service = _service;
      await service.restoreSession().timeout(sessionRestoreTimeout);
      final user = service.currentUser;
      if (!ref.mounted) {
        return;
      }
      if (_authEventRevision != restoreRevision) {
        // An auth stream event is newer than this restore request. Its state
        // wins, avoiding a stale session overwriting sign-out or a new login.
        if (state.isAuthenticated && service.hasSession) {
          final currentUser = service.currentUser;
          if (currentUser != null && currentUser.id == state.user?.id) {
            state = state.copyWith(
              tenantScopeStatus: _tenantScopeStatusFor(currentUser),
            );
            if (_hasActiveWorkspaceFor(currentUser)) {
              _scheduleAuthenticatedSync();
            }
          }
        }
        return;
      }
      final sessionReady = user != null && service.hasSession;
      if (user != null && sessionReady) {
        state = AuthState(
          status: AuthStatus.authenticated,
          user: user,
          tenantScopeStatus: _tenantScopeStatusFor(user),
        );
      } else {
        state = const AuthState.signedOut();
      }
      final scopeReady = _hasActiveWorkspaceFor(user);
      if (scopeReady && !_lastSyncSessionReady) {
        _scheduleAuthenticatedSync();
      }
      _lastSyncSessionReady = scopeReady;
    } on Object catch (error, stackTrace) {
      // If a local session is persisted despite a restore/network timeout error,
      // stay authenticated offline instead of signing the user out.
      debugPrint('Session restore failed: $error\n$stackTrace');
      if (!ref.mounted || _authEventRevision != restoreRevision) return;
      _lastSyncSessionReady = false;
      final localUser = _service.currentUser;
      if (localUser != null && _service.hasSession) {
        state = AuthState(
          status: AuthStatus.authenticated,
          user: localUser,
          tenantScopeStatus: _tenantScopeStatusFor(localUser),
        );
        final scopeReady = _hasActiveWorkspaceFor(localUser);
        if (scopeReady) _scheduleAuthenticatedSync();
        _lastSyncSessionReady = scopeReady;
        return;
      }
      state = const AuthState.signedOut();
    }
  }

  /// Starts sync outside the auth transition and logs unexpected failures.
  /// SyncController owns the visible error state for normal sync failures.
  void _scheduleAuthenticatedSync() {
    if (!ref.mounted || !_hasActiveWorkspaceFor(_service.currentUser)) return;
    unawaited(Future<void>.microtask(_syncAuthenticatedSession));
  }

  bool _hasActiveWorkspaceFor(AuthUser? user) =>
      user != null &&
      HiveDataSource.hasActiveTenant &&
      HiveDataSource.activeUserId == user.id;

  TenantScopeResolution _tenantScopeStatusFor(AuthUser? user) {
    if (user == null) return TenantScopeResolution.checking;
    if (_hasActiveWorkspaceFor(user)) return TenantScopeResolution.ready;
    return _service.scopeResolutionFor(user.id);
  }

  /// Retries membership loading after a transient network or backend failure.
  Future<void> retryTenantScopeResolution() async {
    final service = _service;
    final user = service.currentUser;
    if (user == null || !service.hasSession) return;
    final revision = _authEventRevision;
    state = state.copyWith(
      status: AuthStatus.authenticated,
      user: user,
      tenantScopeStatus: TenantScopeResolution.checking,
    );
    final resolution = await service.retryTenantScopeResolution();
    if (!ref.mounted ||
        _authEventRevision != revision ||
        service.currentUser?.id != user.id) {
      return;
    }
    state = state.copyWith(
      status: AuthStatus.authenticated,
      user: user,
      tenantScopeStatus: resolution,
    );
  }

  /// Publishes a scope selected through settings or invitation acceptance.
  void refreshTenantScopeStatus() {
    final user = _service.currentUser;
    if (user == null || !_service.hasSession) return;
    state = state.copyWith(
      status: AuthStatus.authenticated,
      user: user,
      tenantScopeStatus: _tenantScopeStatusFor(user),
    );
  }

  Future<void> _syncAuthenticatedSession() async {
    try {
      await ref.read(syncControllerProvider.notifier).syncNow();
    } on Object catch (error, stackTrace) {
      debugPrint('Sync after authentication failed: $error\n$stackTrace');
    }
  }

  /// Signs in with a Yemeni phone number or email address and password.
  ///
  /// Returns `true` on success. On failure the error is exposed via
  /// [AuthState.error] and the state moves to [AuthStatus.failure].
  Future<bool> login({
    required String identifier,
    required String password,
  }) async {
    if (!YemeniPhone.isValidInput(identifier) &&
        !AuthInputValidation.isValidEmail(identifier)) {
      state = const AuthState(
        status: AuthStatus.failure,
        error: 'أدخل بريداً إلكترونياً أو رقم هاتف يمني صحيحاً.',
      );
      return false;
    }

    _authEventRevision++;
    state = state.copyWith(
      status: AuthStatus.authenticating,
      isSubmitting: true,
      clearError: true,
    );
    try {
      final service = _service;
      await service.login(identifier: identifier, password: password);
      if (!ref.mounted) return false;
      final user = service.currentUser;
      if (!service.hasSession || user == null) {
        _lastSyncSessionReady = false;
        state = const AuthState.signedOut();
        return false;
      }
      state = AuthState(
        status: AuthStatus.authenticated,
        user: user,
        tenantScopeStatus: _tenantScopeStatusFor(user),
      );
      _lastSyncSessionReady = _hasActiveWorkspaceFor(user);
      _scheduleAuthenticatedSync();
      return true;
    } on ApiException catch (error) {
      if (!ref.mounted) return false;
      if (!_service.hasSession) _lastSyncSessionReady = false;
      state = AuthState(status: AuthStatus.failure, error: error.message);
      return false;
    } on Object catch (error, stackTrace) {
      debugPrint('Supabase sign-in failed: $error\n$stackTrace');
      if (!ref.mounted) return false;
      if (!_service.hasSession) _lastSyncSessionReady = false;
      state = const AuthState(
        status: AuthStatus.failure,
        error: 'حدث خطأ غير متوقع',
      );
      return false;
    }
  }

  /// Creates a Supabase email account. If email confirmation is enabled,
  /// registration succeeds while the state remains unauthenticated.
  Future<bool> signUp({
    required String email,
    required String phone,
    required String password,
    required String fullName,
    required String storeName,
  }) async {
    if (fullName.trim().isEmpty) {
      state = const AuthState(
        status: AuthStatus.failure,
        error: 'يرجى إدخال الاسم',
      );
      return false;
    }
    if (storeName.trim().isEmpty || storeName.trim().length > 120) {
      state = const AuthState(
        status: AuthStatus.failure,
        error: 'يرجى إدخال اسم متجر من 1 إلى 120 حرفًا',
      );
      return false;
    }
    if (!AuthInputValidation.isValidEmail(email)) {
      state = const AuthState(
        status: AuthStatus.failure,
        error: 'البريد الإلكتروني غير صالح',
      );
      return false;
    }
    if (!YemeniPhone.isValidInput(phone)) {
      state = const AuthState(
        status: AuthStatus.failure,
        error: 'رقم الهاتف غير صحيح',
      );
      return false;
    }
    if (password.isEmpty ||
        password.length < AuthInputValidation.minimumPasswordLength) {
      state = const AuthState(
        status: AuthStatus.failure,
        error: 'كلمة المرور ضعيفة. استخدم 6 أحرف على الأقل.',
      );
      return false;
    }

    _authEventRevision++;
    state = state.copyWith(
      status: AuthStatus.authenticating,
      isSubmitting: true,
      clearError: true,
    );
    try {
      final service = _service;
      await service.signUp(
        email: email,
        phone: phone,
        password: password,
        fullName: fullName,
        storeName: storeName,
      );
      if (!ref.mounted) return false;
      if (!service.hasSession) {
        _lastSyncSessionReady = false;
        state = const AuthState.signedOut();
        return true;
      }
      final user = service.currentUser;
      if (user == null) {
        _lastSyncSessionReady = false;
        state = const AuthState.signedOut();
        return true;
      }
      state = AuthState(
        status: AuthStatus.authenticated,
        user: user,
        tenantScopeStatus: _tenantScopeStatusFor(user),
      );
      _lastSyncSessionReady = _hasActiveWorkspaceFor(user);
      _scheduleAuthenticatedSync();
      return true;
    } on ApiException catch (error) {
      if (!ref.mounted) return false;
      if (!_service.hasSession) _lastSyncSessionReady = false;
      state = AuthState(status: AuthStatus.failure, error: error.message);
      return false;
    } on Object catch (error, stackTrace) {
      debugPrint('Supabase sign-up failed: $error\n$stackTrace');
      if (!ref.mounted) return false;
      if (!_service.hasSession) _lastSyncSessionReady = false;
      state = const AuthState(
        status: AuthStatus.failure,
        error: 'حدث خطأ غير متوقع',
      );
      return false;
    }
  }

  /// Clears the session and returns to the login screen.
  Future<void> logout() async {
    _authEventRevision++;
    try {
      await _service.logout();
    } on Object catch (error, stackTrace) {
      debugPrint('Supabase sign-out failed: $error\n$stackTrace');
    }
    if (!ref.mounted) return;
    try {
      final service = _service;
      final user = service.hasSession ? service.currentUser : null;
      _lastSyncSessionReady = user != null;
      state = user == null
          ? const AuthState.signedOut()
          : AuthState(
              status: AuthStatus.authenticated,
              user: user,
              tenantScopeStatus: _tenantScopeStatusFor(user),
            );
    } on Object catch (error, stackTrace) {
      debugPrint(
        'Could not read Supabase state after sign-out: $error\n$stackTrace',
      );
    }
  }

  /// Clears the last error, for example when the user edits the form.
  void clearError() {
    if (state.error == null) return;
    state = state.copyWith(clearError: true);
  }
}

/// Authentication state provider.
final authStateProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);
