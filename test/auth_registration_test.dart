import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;
import 'package:small_store_manager/app/app.dart';
import 'package:small_store_manager/core/error/api_exception.dart';
import 'package:small_store_manager/core/offline/sync_providers.dart';
import 'package:small_store_manager/core/tenant/tenant_scope.dart';
import 'package:small_store_manager/features/auth/application/auth_providers.dart';
import 'package:small_store_manager/features/auth/application/auth_service.dart';
import 'package:small_store_manager/features/auth/domain/auth_models.dart';
import 'package:small_store_manager/features/home/presentation/home_screen.dart';
import 'package:small_store_manager/features/auth/presentation/login_screen.dart';
import 'package:small_store_manager/features/auth/presentation/register_screen.dart';

class _FakeAuthService implements AuthService {
  _FakeAuthService({this.signupUser, this.signupCompleter, this.signupError});

  final AuthUser? signupUser;
  final Completer<void>? signupCompleter;
  final ApiException? signupError;
  final StreamController<AuthUser?> _authChanges =
      StreamController<AuthUser?>.broadcast(sync: true);

  AuthUser? user;
  int signupCalls = 0;
  String? signupStoreName;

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
  }) async {
    signupCalls++;
    signupStoreName = storeName;
    await signupCompleter?.future;
    final error = signupError;
    if (error != null) throw error;
    user = signupUser;
    if (user != null) _authChanges.add(user);
    return user;
  }

  @override
  Future<void> logout() async {
    user = null;
    _authChanges.add(null);
  }
}

class _StubSyncController extends SyncController {
  @override
  SyncState build() => const SyncState();

  @override
  Future<void> syncNow() async {}
}

Future<void> _pumpApp(WidgetTester tester, _FakeAuthService service) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(service),
        syncControllerProvider.overrideWith(_StubSyncController.new),
      ],
      child: const StoreManagerApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
}

Future<void> _enterValidRegistration(
  WidgetTester tester, {
  String? confirm,
}) async {
  await tester.enterText(find.byKey(const ValueKey('register-name')), 'سارة');
  await tester.enterText(
    find.byKey(const ValueKey('register-store-name')),
    'متجر سارة',
  );
  await tester.enterText(
    find.byKey(const ValueKey('register-phone')),
    '771234567',
  );
  await tester.enterText(
    find.byKey(const ValueKey('register-email')),
    'sara@example.com',
  );
  await tester.enterText(
    find.byKey(const ValueKey('register-password')),
    'safe-pass',
  );
  await tester.enterText(
    find.byKey(const ValueKey('register-confirm-password')),
    confirm ?? 'safe-pass',
  );
}

void main() {
  testWidgets('login and registration links navigate through GoRouter', (
    WidgetTester tester,
  ) async {
    final service = _FakeAuthService();
    addTearDown(service.dispose);
    await _pumpApp(tester, service);

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('ليس لديك حساب؟ إنشاء حساب'), findsOneWidget);
    await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);

    expect(find.text('لديك حساب بالفعل؟ تسجيل الدخول'), findsOneWidget);
    await _tapVisible(tester, find.text('لديك حساب بالفعل؟ تسجيل الدخول'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('registration validates required fields before calling auth', (
    WidgetTester tester,
  ) async {
    final service = _FakeAuthService();
    addTearDown(service.dispose);
    await _pumpApp(tester, service);
    await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(find.text('يرجى إدخال الاسم'), findsOneWidget);
    expect(find.text('يرجى إدخال اسم المتجر'), findsOneWidget);
    expect(find.text('يرجى إدخال رقم الهاتف'), findsOneWidget);
    expect(find.text('يرجى إدخال البريد الإلكتروني'), findsOneWidget);
    expect(find.text('يرجى إدخال كلمة المرور'), findsOneWidget);
    expect(find.text('يرجى تأكيد كلمة المرور'), findsOneWidget);
    expect(service.signupCalls, 0);
  });

  testWidgets(
    'registration requires a store name before creating the account',
    (WidgetTester tester) async {
      final service = _FakeAuthService();
      addTearDown(service.dispose);
      await _pumpApp(tester, service);
      await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
      await tester.pumpAndSettle();
      await _enterValidRegistration(tester);
      await tester.enterText(
        find.byKey(const ValueKey('register-store-name')),
        '   ',
      );
      await _tapVisible(tester, find.text('إنشاء الحساب'));
      await tester.pumpAndSettle();

      expect(find.text('يرجى إدخال اسم المتجر'), findsOneWidget);
      expect(service.signupCalls, 0);
    },
  );

  testWidgets('registration rejects a password confirmation mismatch', (
    WidgetTester tester,
  ) async {
    final service = _FakeAuthService();
    addTearDown(service.dispose);
    await _pumpApp(tester, service);
    await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
    await tester.pumpAndSettle();
    await _enterValidRegistration(tester, confirm: 'different-pass');
    await _tapVisible(tester, find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(find.text('كلمتا المرور غير متطابقتين'), findsOneWidget);
    expect(service.signupCalls, 0);
  });

  testWidgets('registration validates email, phone, and password strength', (
    WidgetTester tester,
  ) async {
    final service = _FakeAuthService();
    addTearDown(service.dispose);
    await _pumpApp(tester, service);
    await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('register-name')), 'سارة');
    await tester.enterText(
      find.byKey(const ValueKey('register-phone')),
      '12345',
    );
    await tester.enterText(
      find.byKey(const ValueKey('register-email')),
      'not-an-email',
    );
    await tester.enterText(
      find.byKey(const ValueKey('register-password')),
      '123',
    );
    await tester.enterText(
      find.byKey(const ValueKey('register-confirm-password')),
      '123',
    );
    await _tapVisible(tester, find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(find.text('رقم الهاتف غير صالح'), findsOneWidget);
    expect(find.text('البريد الإلكتروني غير صالح'), findsOneWidget);
    expect(
      find.text('كلمة المرور ضعيفة. استخدم 6 أحرف على الأقل.'),
      findsOneWidget,
    );
    expect(service.signupCalls, 0);
  });

  testWidgets('registration disables submit while request is in progress', (
    WidgetTester tester,
  ) async {
    final completer = Completer<void>();
    final service = _FakeAuthService(signupCompleter: completer);
    addTearDown(service.dispose);
    await _pumpApp(tester, service);
    await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
    await tester.pumpAndSettle();
    await _enterValidRegistration(tester);
    await _tapVisible(tester, find.text('إنشاء الحساب'));
    await tester.pump();

    final submitButton = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(submitButton.onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('signup with confirmation returns to login with guidance', (
    WidgetTester tester,
  ) async {
    final service = _FakeAuthService();
    addTearDown(service.dispose);
    await _pumpApp(tester, service);
    await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
    await tester.pumpAndSettle();
    await _enterValidRegistration(tester);
    await _tapVisible(tester, find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(
      find.text(
        'تم إنشاء الحساب بنجاح. يرجى تأكيد بريدك الإلكتروني ثم تسجيل الدخول.',
      ),
      findsOneWidget,
    );
    expect(service.signupCalls, 1);
    expect(service.signupStoreName, 'متجر سارة');
  });

  testWidgets('signup with a session routes to the home screen', (
    WidgetTester tester,
  ) async {
    final service = _FakeAuthService(
      signupUser: const AuthUser(id: 'registered-user'),
    );
    addTearDown(service.dispose);
    await _pumpApp(tester, service);
    await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
    await tester.pumpAndSettle();
    await _enterValidRegistration(tester);
    await _tapVisible(tester, find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsNothing);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(service.signupStoreName, 'متجر سارة');
  });

  testWidgets('registration errors keep the user on the form', (
    WidgetTester tester,
  ) async {
    final service = _FakeAuthService(
      signupError: const ApiException(
        type: ApiErrorType.unknown,
        message: 'تعذر إكمال عملية المصادقة.',
        rawMessage: 'raw backend message',
      ),
    );
    addTearDown(service.dispose);
    await _pumpApp(tester, service);
    await _tapVisible(tester, find.text('ليس لديك حساب؟ إنشاء حساب'));
    await tester.pumpAndSettle();
    await _enterValidRegistration(tester);
    await _tapVisible(tester, find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.text('تعذر إكمال عملية المصادقة.'), findsOneWidget);
    expect(find.text('raw backend message'), findsNothing);
    expect(service.signupCalls, 1);
  });
}
