import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import '../../../core/data/hive_data_source.dart';
import '../../../core/error/api_exception.dart';
import '../../../core/tenant/tenant_scope.dart';
import '../../../core/utils/yemeni_phone.dart';
import '../domain/auth_models.dart';

/// Owns Supabase authentication and exposes only the app's identity model.
/// Supabase persists and refreshes its own session; passwords are never stored
/// by this service or copied into local application storage.
class AuthService {
  AuthService({required supabase.SupabaseClient client})
    : _client = client,
      _tenantScopes = TenantScopeRepository(client: client);

  final supabase.SupabaseClient _client;
  final TenantScopeRepository _tenantScopes;
  TenantScopeResolution _tenantScopeResolution = TenantScopeResolution.checking;
  String? _tenantScopeResolutionUserId;

  /// Latest scope lookup result for [userId], if one has completed.
  TenantScopeResolution scopeResolutionFor(String userId) =>
      _tenantScopeResolutionUserId == userId
      ? _tenantScopeResolution
      : TenantScopeResolution.checking;

  /// The SDK-owned session; it is never copied into app storage.
  supabase.Session? get currentSession => _client.auth.currentSession;

  /// Whether Supabase currently holds a session (online active or persisted locally).
  bool get hasSession => currentSession != null;

  /// The identity belonging to the current Supabase session.
  AuthUser? get currentUser {
    final session = currentSession;
    if (session == null) return null;
    final user = _client.auth.currentUser ?? session.user;
    return _toAuthUser(user);
  }

  /// Auth changes include sign-in/out, initial restoration, and token refresh.
  Stream<AuthUser?> get authStateChanges =>
      _client.auth.onAuthStateChange.map((supabase.AuthState state) {
        final user = state.session?.user;
        if ((user == null && _client.auth.currentSession == null) ||
            (user != null && HiveDataSource.activeUserId != user.id)) {
          // Do not expose a previous account's cached workspace during an
          // external sign-in, token restoration, or sign-out event.
          HiveDataSource.clearActiveTenant();
        }
        return user == null ? null : _toAuthUser(user);
      });

  /// Restores the SDK-managed session and refreshes it when it has expired.
  /// When offline, falls back to the locally persisted session instead of failing.
  Future<AuthUser?> restoreSession() async {
    try {
      final session = await _client.auth.getSession();
      final user =
          session?.user ?? _client.auth.currentUser ?? currentSession?.user;
      if (user == null || HiveDataSource.activeUserId != user.id) {
        HiveDataSource.clearActiveTenant();
      }
      if (user != null) await _activateTenantScope(user.id);
      return user == null ? null : _toAuthUser(user);
    } on Object catch (_) {
      final fallbackSession = currentSession;
      if (fallbackSession != null) {
        await _tenantScopes.restoreCached(fallbackSession.user.id);
        return _toAuthUser(fallbackSession.user);
      }
      HiveDataSource.clearActiveTenant();
      rethrow;
    }
  }

  /// Signs in with either a Yemeni phone number or an email address.
  Future<AuthUser> login({
    required String identifier,
    required String password,
  }) async {
    final email = identifier.trim();
    final phoneE164 = YemeniPhone.toInternationalFormat(identifier);
    if (phoneE164 == null && !AuthInputValidation.isValidEmail(email)) {
      throw const ApiException(
        type: ApiErrorType.validation,
        message: 'أدخل بريداً إلكترونياً أو رقم هاتف يمني صحيحاً.',
      );
    }

    try {
      final response = await _client.auth.signInWithPassword(
        email: phoneE164 == null ? email.toLowerCase() : null,
        phone: phoneE164,
        password: password,
      );
      final user = response.user;
      if (response.session == null || user == null) {
        throw const ApiException(
          type: ApiErrorType.unauthorized,
          message: 'تعذر إنشاء جلسة تسجيل الدخول.',
        );
      }
      HiveDataSource.clearActiveTenant();
      await _activateTenantScope(user.id);
      return _toAuthUser(user);
    } on supabase.AuthException catch (error) {
      throw _toApiException(error);
    }
  }

  /// Creates an email account. Phone and name metadata feed the existing
  /// `handle_new_auth_user()` profile trigger. A null result means email
  /// confirmation is required and Supabase has not issued a session yet.
  Future<AuthUser?> signUp({
    required String email,
    required String phone,
    required String password,
    required String fullName,
    required String storeName,
  }) async {
    final phoneE164 = YemeniPhone.toInternationalFormat(phone);
    if (phoneE164 == null) {
      throw const ApiException(
        type: ApiErrorType.validation,
        message: 'رقم الجوال غير صحيح',
        fieldErrors: <String, String>{'phone': 'رقم الجوال غير صحيح'},
      );
    }
    final trimmedEmail = email.trim();
    if (!AuthInputValidation.isValidEmail(trimmedEmail)) {
      throw const ApiException(
        type: ApiErrorType.validation,
        message: 'البريد الإلكتروني غير صالح.',
        fieldErrors: <String, String>{'email': 'البريد الإلكتروني غير صالح'},
      );
    }

    try {
      final trimmedName = fullName.trim();
      if (trimmedName.isEmpty) {
        throw const ApiException(
          type: ApiErrorType.validation,
          message: 'يرجى إدخال الاسم',
          fieldErrors: <String, String>{'fullName': 'يرجى إدخال الاسم'},
        );
      }
      final response = await _client.auth.signUp(
        email: trimmedEmail.toLowerCase(),
        password: password,
        data: <String, dynamic>{
          'full_name': trimmedName,
          'phone': phoneE164,
          // The Auth trigger provisions the store and owner membership in the
          // same database transaction, including when email confirmation is on.
          'store_name': storeName.trim(),
        },
      );
      final session = response.session;
      final user = response.user;
      if (session == null || user == null) return null;
      HiveDataSource.clearActiveTenant();
      await _activateTenantScope(user.id);
      return _toAuthUser(user);
    } on supabase.AuthException catch (error) {
      throw _toApiException(error);
    }
  }

  /// Ends the local Supabase session; local sign-out does not need a network
  /// round trip and immediately emits an unauthenticated auth event.
  Future<void> logout() async {
    HiveDataSource.clearActiveTenant();
    try {
      await _client.auth.signOut(scope: supabase.SignOutScope.local);
    } finally {
      HiveDataSource.clearActiveTenant();
    }
  }

  /// Rechecks the current user's store and branch membership.
  Future<TenantScopeResolution> retryTenantScopeResolution() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return TenantScopeResolution.unavailable;
    return _activateTenantScope(userId);
  }

  Future<TenantScopeResolution> _activateTenantScope(String userId) async {
    _tenantScopeResolutionUserId = userId;
    _tenantScopeResolution = TenantScopeResolution.checking;
    try {
      final scope = await _tenantScopes.activateForCurrentUser().timeout(
        const Duration(seconds: 5),
      );
      if (_client.auth.currentUser?.id != userId) {
        return TenantScopeResolution.checking;
      }
      final binding = HiveDataSource.activeTenantBinding;
      final resolved =
          scope != null &&
          binding != null &&
          binding.userId == userId &&
          binding.storeId == scope.storeId &&
          binding.branchId == scope.branchId;
      _tenantScopeResolution = resolved
          ? TenantScopeResolution.ready
          : scope == null
          ? TenantScopeResolution.selectionRequired
          : TenantScopeResolution.unavailable;
    } on Object {
      // Keep an already validated local scope for offline startup. If there is
      // no matching cache, report a temporary lookup failure separately from
      // a successful lookup that found no accessible store or branch.
      final cached = await _tenantScopes.restoreCached(userId);
      if (_client.auth.currentUser?.id != userId) {
        return TenantScopeResolution.checking;
      }
      final binding = HiveDataSource.activeTenantBinding;
      final restored =
          cached != null &&
          binding != null &&
          binding.userId == userId &&
          binding.storeId == cached.storeId &&
          binding.branchId == cached.branchId;
      _tenantScopeResolution = restored
          ? TenantScopeResolution.ready
          : TenantScopeResolution.unavailable;
    }
    return _tenantScopeResolution;
  }

  static AuthUser _toAuthUser(supabase.User user) {
    final metadata = user.userMetadata ?? const <String, dynamic>{};
    final fullName = metadata['full_name'] ?? metadata['name'];
    return AuthUser(
      id: user.id,
      phone: user.phone ?? metadata['phone']?.toString(),
      name: fullName?.toString(),
    );
  }

  static ApiException _toApiException(supabase.AuthException error) {
    final statusCode = int.tryParse(error.statusCode ?? '');
    final code = (error.code ?? '').toLowerCase();
    final type = error is supabase.AuthRetryableFetchException
        ? ApiErrorType.network
        : statusCode == null
        ? code == 'invalid_credentials'
              ? ApiErrorType.unauthorized
              : ApiErrorType.unknown
        : switch (statusCode) {
            401 => ApiErrorType.unauthorized,
            403 => ApiErrorType.forbidden,
            429 => ApiErrorType.rateLimited,
            >= 500 => ApiErrorType.server,
            400 || 422 => ApiErrorType.validation,
            _ => ApiErrorType.unknown,
          };
    final message = switch (code) {
      'invalid_credentials' ||
      'user_not_found' => 'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
      'user_already_exists' ||
      'email_exists' ||
      'phone_exists' => 'يوجد حساب مسجل بهذه البيانات بالفعل.',
      'email_address_invalid' ||
      'invalid_email' => 'البريد الإلكتروني غير صالح.',
      'weak_password' ||
      'password_too_short' => 'كلمة المرور ضعيفة. استخدم 6 أحرف على الأقل.',
      'over_email_send_rate_limit' || 'over_request_rate_limit' =>
        'تم إرسال عدد كبير من الطلبات، يرجى المحاولة لاحقاً.',
      'email_not_confirmed' => 'يرجى تأكيد البريد الإلكتروني قبل تسجيل الدخول.',
      _ => switch (type) {
        ApiErrorType.network => 'تعذر الاتصال بالخادم، تحقق من الشبكة.',
        ApiErrorType.unauthorized => 'بيانات الدخول غير صحيحة.',
        ApiErrorType.forbidden => 'ليس لديك صلاحية للقيام بهذا الإجراء.',
        ApiErrorType.validation => 'البيانات المدخلة غير صحيحة.',
        ApiErrorType.rateLimited => 'عدد كبير من الطلبات، حاول لاحقاً.',
        ApiErrorType.server => 'حدث خطأ في الخادم، حاول مرة أخرى.',
        _ => 'تعذر إكمال عملية المصادقة.',
      },
    };
    return ApiException(
      type: type,
      message: message,
      statusCode: statusCode,
      rawMessage: error.message,
    );
  }
}
