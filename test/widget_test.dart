// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/app/app.dart';
import 'package:small_store_manager/core/config/yemen_config.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/router/auth_screens.dart';
import 'package:small_store_manager/core/router/router_providers.dart';
import 'package:small_store_manager/core/utils/yemeni_phone.dart';
import 'package:small_store_manager/features/auth/application/auth_state_provider.dart';
import 'package:small_store_manager/core/tenant/tenant_scope.dart';
import 'package:small_store_manager/features/auth/domain/auth_models.dart';
import 'package:small_store_manager/features/auth/presentation/login_screen.dart';
import 'package:small_store_manager/features/home/presentation/home_screen.dart';
import 'package:small_store_manager/features/inventory/presentation/product_list_screen.dart';
import 'package:small_store_manager/features/pos/presentation/pos_screen.dart';
import 'package:small_store_manager/features/reports/presentation/reports_screen.dart';
import 'package:small_store_manager/features/settings/presentation/settings_screen.dart';

/// Pumps the app with a pre-authenticated state so the router's guard lets the
/// test reach the home screen without a real login.
Future<void> pumpAuthenticatedApp(WidgetTester tester) async {
  HiveDataSource.setActiveTenant(
    userId: 'widget-user',
    storeId: 'widget-store',
    branchId: 'widget-branch',
  );
  await pumpAuthStateApp(
    tester,
    const AuthState(
      status: AuthStatus.authenticated,
      user: AuthUser(id: 'widget-user'),
      tenantScopeStatus: TenantScopeResolution.ready,
    ),
  );
}

Future<void> pumpAuthStateApp(WidgetTester tester, AuthState authState) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authStateProvider.overrideWith(() => _FakeAuthState(authState)),
      ],
      child: const StoreManagerApp(),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _pumpRoute(WidgetTester tester) async {
  // Business screens can contain progress indicators while local Hive boxes
  // open, so pump a bounded frame instead of waiting for all animations.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// A stand-in notifier for router state transition tests.
class _FakeAuthState extends AuthNotifier {
  _FakeAuthState(this.authState);

  AuthState authState;

  @override
  AuthState build() => authState;

  void update(AuthState next) {
    authState = next;
    state = next;
  }
}

void main() {
  tearDown(HiveDataSource.resetTenantScopeForTesting);

  testWidgets('app boots into the home screen', (WidgetTester tester) async {
    await pumpAuthenticatedApp(tester);

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text('لوحة التحكم'), findsOneWidget);
  });

  testWidgets('unauthenticated splash redirects to login', (
    WidgetTester tester,
  ) async {
    await pumpAuthStateApp(tester, const AuthState.signedOut());
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets(
    'splash waits for auth state and router refreshes on completion',
    (WidgetTester tester) async {
      final authState = _FakeAuthState(const AuthState());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authStateProvider.overrideWith(() => authState)],
          child: const StoreManagerApp(),
        ),
      );
      await tester.pump();

      expect(find.byType(SplashScreen), findsOneWidget);

      authState.update(const AuthState.signedOut());
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
    },
  );

  testWidgets('authenticated users are redirected away from splash', (
    WidgetTester tester,
  ) async {
    await pumpAuthStateApp(
      tester,
      const AuthState(status: AuthStatus.authenticated),
    );

    expect(find.byType(SplashScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('authenticating state stays on login until session exists', (
    WidgetTester tester,
  ) async {
    await pumpAuthStateApp(
      tester,
      const AuthState(status: AuthStatus.authenticating, isSubmitting: true),
    );
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('unauthenticated users cannot open protected routes', (
    WidgetTester tester,
  ) async {
    await pumpAuthStateApp(tester, const AuthState.signedOut());
    final context = tester.element(find.byType(StoreManagerApp));
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(appRouterProvider).router.go('/products');
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('authenticated users are redirected away from login', (
    WidgetTester tester,
  ) async {
    await pumpAuthenticatedApp(tester);
    final context = tester.element(find.byType(StoreManagerApp));
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(appRouterProvider).router.go('/login');
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('business routes require a confirmed store and branch choice', (
    WidgetTester tester,
  ) async {
    HiveDataSource.clearActiveTenant();
    await pumpAuthStateApp(
      tester,
      const AuthState(
        status: AuthStatus.authenticated,
        user: AuthUser(id: 'widget-user'),
        tenantScopeStatus: TenantScopeResolution.selectionRequired,
      ),
    );
    final context = tester.element(find.byType(StoreManagerApp));
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(appRouterProvider).router.go('/products');
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('home business tabs require an active store and branch', (
    WidgetTester tester,
  ) async {
    HiveDataSource.clearActiveTenant();
    await pumpAuthStateApp(
      tester,
      const AuthState(
        status: AuthStatus.authenticated,
        user: AuthUser(id: 'widget-user'),
        tenantScopeStatus: TenantScopeResolution.selectionRequired,
      ),
    );

    await tester.tap(find.byIcon(Icons.point_of_sale_outlined));
    await tester.pumpAndSettle();

    expect(find.byType(PosScreen), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('authorized business routes do not send the user to settings', (
    WidgetTester tester,
  ) async {
    await pumpAuthenticatedApp(tester);
    final context = tester.element(find.byType(StoreManagerApp));
    final router = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(appRouterProvider).router;

    for (final route in <String>['/reports', '/expenses', '/sales']) {
      router.go(route);
      await _pumpRoute(tester);
      expect(
        router.routeInformationProvider.value.uri.path,
        route,
        reason: 'A valid user/store/branch binding should allow $route.',
      );
      expect(find.byType(SettingsScreen), findsNothing);
    }
  });

  testWidgets(
    'membership loading holds a requested route safely and resumes it when ready',
    (WidgetTester tester) async {
      final auth = _FakeAuthState(
        const AuthState(
          status: AuthStatus.authenticated,
          user: AuthUser(id: 'loading-user'),
          tenantScopeStatus: TenantScopeResolution.checking,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authStateProvider.overrideWith(() => auth)],
          child: const StoreManagerApp(),
        ),
      );
      await _pumpRoute(tester);
      final context = tester.element(find.byType(StoreManagerApp));
      final router = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(appRouterProvider).router;
      router.go('/reports');
      await _pumpRoute(tester);

      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(SettingsScreen), findsNothing);

      HiveDataSource.setActiveTenant(
        userId: 'loading-user',
        storeId: 'loaded-store',
        branchId: 'loaded-branch',
      );
      auth.update(
        const AuthState(
          status: AuthStatus.authenticated,
          user: AuthUser(id: 'loading-user'),
          tenantScopeStatus: TenantScopeResolution.ready,
        ),
      );
      await _pumpRoute(tester);

      expect(router.routeInformationProvider.value.uri.path, '/reports');
      expect(find.byType(ReportsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'membership network failure stays on a retry screen without a redirect loop',
    (WidgetTester tester) async {
      final auth = _FakeAuthState(
        const AuthState(
          status: AuthStatus.authenticated,
          user: AuthUser(id: 'offline-user'),
          tenantScopeStatus: TenantScopeResolution.unavailable,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authStateProvider.overrideWith(() => auth)],
          child: const StoreManagerApp(),
        ),
      );
      await _pumpRoute(tester);
      final context = tester.element(find.byType(StoreManagerApp));
      final router = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(appRouterProvider).router;
      router.go('/expenses');
      await tester.pumpAndSettle();

      expect(find.byType(TenantScopeUnavailableScreen), findsOneWidget);
      expect(find.byType(SettingsScreen), findsNothing);

      router.go('/expenses');
      await tester.pumpAndSettle();
      expect(find.byType(TenantScopeUnavailableScreen), findsOneWidget);
      expect(
        router.routeInformationProvider.value.uri.path,
        '/tenant-scope-unavailable',
      );

      auth.update(
        const AuthState(
          status: AuthStatus.authenticated,
          user: AuthUser(id: 'offline-user'),
          tenantScopeStatus: TenantScopeResolution.checking,
        ),
      );
      await _pumpRoute(tester);
      expect(find.byType(SplashScreen), findsOneWidget);

      HiveDataSource.setActiveTenant(
        userId: 'offline-user',
        storeId: 'recovered-store',
        branchId: 'recovered-branch',
      );
      auth.update(
        const AuthState(
          status: AuthStatus.authenticated,
          user: AuthUser(id: 'offline-user'),
          tenantScopeStatus: TenantScopeResolution.ready,
        ),
      );
      await _pumpRoute(tester);
      expect(router.routeInformationProvider.value.uri.path, '/expenses');
      expect(find.byType(SettingsScreen), findsNothing);
    },
  );

  testWidgets(
    'switching accounts cannot reuse the previous account tenant binding',
    (WidgetTester tester) async {
      HiveDataSource.setActiveTenant(
        userId: 'account-a',
        storeId: 'store-a',
        branchId: 'branch-a',
      );
      final auth = _FakeAuthState(
        const AuthState(
          status: AuthStatus.authenticated,
          user: AuthUser(id: 'account-b'),
          tenantScopeStatus: TenantScopeResolution.ready,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authStateProvider.overrideWith(() => auth)],
          child: const StoreManagerApp(),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(StoreManagerApp));
      final router = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(appRouterProvider).router;
      router.go('/reports');
      await _pumpRoute(tester);

      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(ReportsScreen), findsNothing);

      HiveDataSource.setActiveTenant(
        userId: 'account-b',
        storeId: 'store-b',
        branchId: 'branch-b',
      );
      auth.update(
        const AuthState(
          status: AuthStatus.authenticated,
          user: AuthUser(id: 'account-b'),
          tenantScopeStatus: TenantScopeResolution.ready,
        ),
      );
      await _pumpRoute(tester);

      expect(router.routeInformationProvider.value.uri.path, '/reports');
      expect(find.byType(ReportsScreen), findsOneWidget);
    },
  );

  testWidgets('switching stores keeps routes within the selected branch', (
    WidgetTester tester,
  ) async {
    await pumpAuthenticatedApp(tester);
    final context = tester.element(find.byType(StoreManagerApp));
    final router = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(appRouterProvider).router;

    HiveDataSource.setActiveTenant(
      userId: 'widget-user',
      storeId: 'other-store',
      branchId: 'other-branch',
    );
    router.go('/reports');
    await _pumpRoute(tester);

    expect(router.routeInformationProvider.value.uri.path, '/reports');
    expect(find.byType(ReportsScreen), findsOneWidget);
    expect(find.byType(SettingsScreen), findsNothing);
  });

  testWidgets('Arabic locale renders right-to-left by default', (
    WidgetTester tester,
  ) async {
    await pumpAuthenticatedApp(tester);

    final context = tester.element(find.byType(Scaffold).first);
    expect(
      Directionality.of(context),
      TextDirection.rtl,
      reason: 'The app is Arabic-first and must default to RTL.',
    );
  });

  testWidgets('home screen lists the main sections', (
    WidgetTester tester,
  ) async {
    await pumpAuthenticatedApp(tester);

    expect(find.text('نقطة البيع'), findsWidgets);
    expect(find.text('المنتجات'), findsWidgets);
    expect(find.text('العملاء'), findsWidgets);
    expect(find.text('الموردون'), findsWidgets);
  });

  testWidgets(
    'switching bottom navigation bar tabs switches views without error',
    (WidgetTester tester) async {
      await pumpAuthenticatedApp(tester);

      // Initial tab is 0 (الرئيسية)
      expect(find.text('لوحة التحكم'), findsOneWidget);

      // Tap tab 1 (نقطة البيع)
      await tester.tap(find.byIcon(Icons.point_of_sale_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(PosScreen), findsOneWidget);

      // Tap tab 2 (المنتجات)
      await tester.tap(find.byIcon(Icons.inventory_2_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ProductListScreen), findsOneWidget);

      // Tap tab 3 (التقارير)
      await tester.tap(find.byIcon(Icons.assessment_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ReportsScreen), findsOneWidget);

      // Return to tab 0 (الرئيسية)
      await tester.tap(find.byIcon(Icons.dashboard_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('لوحة التحكم'), findsOneWidget);
    },
  );

  test('the Yemen configuration is intact after all features landed', () {
    expect(YemenConfig.countryCode, 'YE');
    expect(YemenConfig.callingCode, '+967');
    expect(YemenConfig.currencyCode, 'YER');
    expect(YemenConfig.currencySymbolAr, 'ر.ي');
    expect(YemeniPhone.validPrefixes, <String>{'70', '71', '73', '77', '78'});
  });
}
