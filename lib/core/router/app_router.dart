import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/hive_data_source.dart';
import '../tenant/tenant_scope.dart';
import '../../features/auth/application/auth_state_provider.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/customers/presentation/customer_detail_screen.dart';
import '../../features/customers/presentation/customer_form_screen.dart';
import '../../features/customers/presentation/customer_list_screen.dart';
import '../../features/expenses/presentation/expense_list_screen.dart';
import '../../features/home/presentation/dashboard_screen.dart';
import '../../features/inventory/presentation/product_detail_screen.dart';
import '../../features/inventory/presentation/product_form_screen.dart';
import '../../features/inventory/presentation/product_list_screen.dart';
import '../../features/inventory/presentation/category_list_screen.dart';
import '../../features/pos/presentation/pos_screen.dart';
import '../../features/reports/presentation/reports_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/settings/presentation/store_management_screen.dart';
import '../../features/settings/presentation/platform_management_screen.dart';
import '../../features/settings/presentation/accept_invitation_screen.dart';
import '../../features/settings/presentation/cash_management_screen.dart';
import '../../features/sales/presentation/sale_return_screen.dart';
import '../../features/sales/presentation/sales_list_screen.dart';
import '../../features/payments/presentation/payment_list_screen.dart';
import '../../features/payments/domain/payment.dart';
import '../../features/purchases/presentation/purchase_list_screen.dart';
import '../../features/suppliers/presentation/supplier_list_screen.dart';
import 'auth_screens.dart';

/// Typed route path constants, so navigation never relies on raw strings.
class AppRoutes {
  const AppRoutes._();

  /// Landing screen path.
  static const String home = '/';

  /// Sign-in screen path.
  static const String login = '/login';

  /// Account registration screen path.
  static const String register = '/register';

  /// Customers.
  static const String customers = '/customers';

  /// New customer form.
  static const String customerAdd = '/customers/add';

  /// Customer detail, parameterised by id.
  static const String customerDetail = '/customers/:id';

  /// Point of sale.
  static const String pos = '/pos';

  /// Products list.
  static const String dashboard = '/dashboard';

  /// Suppliers.
  static const String suppliers = '/suppliers';

  /// Purchases.
  static const String purchases = '/purchases';

  /// Expenses.
  static const String expenses = '/expenses';

  /// Reports.
  static const String reports = '/reports';

  /// App settings.
  static const String settings = '/settings';

  /// Store staff and branch management.
  static const String storeManagement = '/store-management';

  /// Platform owner controls.
  static const String platformManagement = '/platform-management';

  /// Accept a store employee invitation.
  static const String acceptInvitation = '/accept-invitation';

  /// Branch cash account and movement history.
  static const String cashManagement = '/cash-management';

  /// Offline-safe sales returns.
  static const String saleReturns = '/sales/returns';
  static const String sales = '/sales';
  static const String saleDetail = '/sales/:id';

  /// Payment register and entry form.
  static const String payments = '/payments';
  static const String paymentAdd = '/payments/add';

  /// Products.
  static const String products = '/products';
  static const String categories = '/categories';

  /// New product form.
  static const String productAdd = '/products/add';

  /// Product detail, parameterised by id.
  static const String productDetail = '/products/:id';

  /// Splash path used while Supabase restores the current session.
  static const String splash = '/splash';

  /// Safe holding route while the current user's store membership is loading.
  static const String tenantScopeCheck = '/tenant-scope-check';

  /// Safe error route when membership could not be checked temporarily.
  static const String tenantScopeUnavailable = '/tenant-scope-unavailable';

  /// Paths that must be reachable without a session.
  static const Set<String> publicPaths = <String>{login, register, splash};

  /// Business pages require an active, previously validated store and branch.
  static const Set<String> tenantRequiredPaths = <String>{
    customers,
    customerAdd,
    customerDetail,
    pos,
    dashboard,
    suppliers,
    purchases,
    expenses,
    reports,
    storeManagement,
    cashManagement,
    saleReturns,
    sales,
    payments,
    products,
    categories,
    productAdd,
    productDetail,
  };

  /// Absolute paths keyed by name, for `context.goNamed` lookups.
  static const Map<String, String> paths = <String, String>{
    'home': home,
    'login': login,
    'register': register,
    'splash': splash,
    'products': products,
    'pos': pos,
    'customers': customers,
    'customerAdd': customerAdd,
    'productAdd': productAdd,
  };
}

/// The application's `go_router` configuration.
///
/// Route registration lives here so feature screens stay unaware of the
/// navigation graph. New features add their routes to [routes] as they are
/// built.
class AppRouter {
  /// Creates the router.
  ///
  /// [ref] supplies the auth state to the redirect guard; it must be a
  /// `ProviderContainer` or `WidgetRef`.
  AppRouter({required this.ref, String initialLocation = AppRoutes.splash})
    : _router = GoRouter(
        initialLocation: initialLocation,
        routes: routes,
        redirect: (BuildContext context, GoRouterState state) =>
            _redirect(ref, state),
        refreshListenable: _AuthRefreshNotifier(ref),
      );

  /// Supplies the auth state to the redirect guard.
  final Ref ref;

  final GoRouter _router;

  /// The active router instance.
  GoRouter get router => _router;

  /// Route table for the app.
  static final List<RouteBase> routes = <RouteBase>[
    GoRoute(
      path: AppRoutes.splash,
      name: 'splash',
      builder: (BuildContext context, GoRouterState state) =>
          const SplashScreen(),
    ),
    GoRoute(
      path: AppRoutes.tenantScopeCheck,
      name: 'tenant-scope-check',
      builder: (BuildContext context, GoRouterState state) =>
          const SplashScreen(),
    ),
    GoRoute(
      path: AppRoutes.tenantScopeUnavailable,
      name: 'tenant-scope-unavailable',
      builder: (BuildContext context, GoRouterState state) =>
          const TenantScopeUnavailableScreen(),
    ),
    GoRoute(
      path: AppRoutes.login,
      name: 'login',
      builder: (BuildContext context, GoRouterState state) =>
          const LoginScreen(),
    ),
    GoRoute(
      path: AppRoutes.register,
      name: 'register',
      builder: (BuildContext context, GoRouterState state) =>
          const RegisterScreen(),
    ),
    GoRoute(
      path: AppRoutes.customerAdd,
      name: 'customer-add',
      builder: (BuildContext context, GoRouterState state) =>
          const CustomerFormScreen(),
    ),
    GoRoute(
      path: AppRoutes.customerDetail,
      name: 'customer-detail',
      builder: (BuildContext context, GoRouterState state) =>
          CustomerDetailScreen(customerId: state.pathParameters['id'] ?? ''),
    ),
    GoRoute(
      path: AppRoutes.customers,
      name: 'customers',
      builder: (BuildContext context, GoRouterState state) =>
          const CustomerListScreen(),
    ),
    GoRoute(
      path: AppRoutes.pos,
      name: 'pos',
      builder: (BuildContext context, GoRouterState state) => const PosScreen(),
    ),
    GoRoute(
      path: AppRoutes.productAdd,
      name: 'product-add',
      builder: (BuildContext context, GoRouterState state) =>
          const ProductFormScreen(),
    ),
    GoRoute(
      path: AppRoutes.productDetail,
      name: 'product-detail',
      builder: (BuildContext context, GoRouterState state) =>
          ProductDetailScreen(productId: state.pathParameters['id'] ?? ''),
    ),
    GoRoute(
      path: AppRoutes.products,
      name: 'products',
      builder: (BuildContext context, GoRouterState state) =>
          const ProductListScreen(),
    ),
    GoRoute(
      path: AppRoutes.categories,
      name: 'categories',
      builder: (BuildContext context, GoRouterState state) =>
          const CategoryListScreen(),
    ),
    GoRoute(
      path: AppRoutes.home,
      name: 'home',
      builder: (BuildContext context, GoRouterState state) =>
          const HomeScreen(),
    ),
    GoRoute(
      path: AppRoutes.dashboard,
      name: 'dashboard',
      builder: (BuildContext context, GoRouterState state) =>
          const DashboardScreen(),
    ),
    GoRoute(
      path: AppRoutes.suppliers,
      name: 'suppliers',
      builder: (BuildContext context, GoRouterState state) =>
          const SupplierListScreen(),
    ),
    GoRoute(
      path: AppRoutes.purchases,
      name: 'purchases',
      builder: (BuildContext context, GoRouterState state) =>
          const PurchaseListScreen(),
    ),
    GoRoute(
      path: AppRoutes.expenses,
      name: 'expenses',
      builder: (BuildContext context, GoRouterState state) =>
          const ExpenseListScreen(),
    ),
    GoRoute(
      path: AppRoutes.reports,
      name: 'reports',
      builder: (BuildContext context, GoRouterState state) =>
          const ReportsScreen(),
    ),
    GoRoute(
      path: AppRoutes.settings,
      name: 'settings',
      builder: (BuildContext context, GoRouterState state) =>
          const SettingsScreen(),
    ),
    GoRoute(
      path: AppRoutes.storeManagement,
      name: 'store-management',
      builder: (BuildContext context, GoRouterState state) =>
          const StoreManagementScreen(),
    ),
    GoRoute(
      path: AppRoutes.platformManagement,
      name: 'platform-management',
      builder: (BuildContext context, GoRouterState state) =>
          const PlatformManagementScreen(),
    ),
    GoRoute(
      path: AppRoutes.acceptInvitation,
      name: 'accept-invitation',
      builder: (BuildContext context, GoRouterState state) =>
          const AcceptInvitationScreen(),
    ),
    GoRoute(
      path: AppRoutes.cashManagement,
      name: 'cash-management',
      builder: (BuildContext context, GoRouterState state) =>
          const CashManagementScreen(),
    ),
    GoRoute(
      path: AppRoutes.saleReturns,
      name: 'sale-returns',
      builder: (BuildContext context, GoRouterState state) =>
          const SaleReturnScreen(),
    ),
    GoRoute(
      path: AppRoutes.payments,
      name: 'payments',
      builder: (BuildContext context, GoRouterState state) =>
          const PaymentListScreen(),
    ),
    GoRoute(
      path: AppRoutes.paymentAdd,
      name: 'payment-add',
      builder: (BuildContext context, GoRouterState state) {
        final partyType = switch (state.uri.queryParameters['partyType']) {
          'supplier' => PaymentPartyType.supplier,
          'customer' => PaymentPartyType.customer,
          _ => null,
        };
        return PaymentFormScreen(
          initialPartyType: partyType,
          initialPartyId: state.uri.queryParameters['partyId'],
        );
      },
    ),
    GoRoute(
      path: AppRoutes.saleDetail,
      name: 'sale-detail',
      builder: (BuildContext context, GoRouterState state) =>
          SaleDetailScreen(saleId: state.pathParameters['id'] ?? ''),
    ),
    GoRoute(
      path: AppRoutes.sales,
      name: 'sales',
      builder: (BuildContext context, GoRouterState state) =>
          const SalesListScreen(),
    ),
  ];

  /// Guards navigation so protected routes require a session.
  ///
  /// Returns the path to redirect to, or `null` to allow the navigation.
  static String? _redirect(Ref ref, GoRouterState state) {
    final auth = ref.read(authStateProvider);
    final location = state.matchedLocation;

    switch (auth.status) {
      case AuthStatus.restoring:
        // While a stored session is being restored, keep the user on the splash
        // only if they are actually headed there. For a fresh app start, the
        // public auth flow should be allowed to render immediately.
        return location == AppRoutes.splash || location.isEmpty
            ? null
            : AppRoutes.splash;

      case AuthStatus.unauthenticated:
      case AuthStatus.failure:
        if (location == AppRoutes.splash) return AppRoutes.login;
        if (AppRoutes.publicPaths.contains(location)) return null;
        return AppRoutes.login;

      case AuthStatus.authenticating:
        if (location == AppRoutes.splash) return AppRoutes.login;
        if (AppRoutes.publicPaths.contains(location)) return null;
        return AppRoutes.login;

      case AuthStatus.authenticated:
        final scopeStatus = _tenantScopeStatus(auth);
        if (location == AppRoutes.tenantScopeCheck) {
          return _scopeGateRedirect(scopeStatus, state);
        }
        if (location == AppRoutes.tenantScopeUnavailable) {
          return switch (scopeStatus) {
            TenantScopeResolution.checking => _scopeGateLocation(state),
            TenantScopeResolution.ready =>
              _safeReturnLocation(state) ?? AppRoutes.home,
            TenantScopeResolution.selectionRequired => AppRoutes.settings,
            TenantScopeResolution.unavailable => null,
          };
        }
        if (AppRoutes.publicPaths.contains(location)) {
          return AppRoutes.home;
        }
        if (_requiresTenantScope(location)) {
          return switch (scopeStatus) {
            TenantScopeResolution.ready => null,
            TenantScopeResolution.checking => _scopeGateLocation(state),
            TenantScopeResolution.selectionRequired => AppRoutes.settings,
            TenantScopeResolution.unavailable => _unavailableLocation(state),
          };
        }
        return null;
    }
  }

  static bool _requiresTenantScope(String location) => AppRoutes
      .tenantRequiredPaths
      .any((String path) => location == path || location.startsWith('$path/'));

  /// An active binding only unlocks routes for the signed-in account.
  static TenantScopeResolution _tenantScopeStatus(AuthState auth) {
    final userId = auth.user?.id;
    final binding = HiveDataSource.activeTenantBinding;
    if (userId == null) return TenantScopeResolution.checking;
    if (binding != null) {
      return binding.userId == userId
          ? TenantScopeResolution.ready
          : TenantScopeResolution.checking;
    }
    // A stale "ready" state cannot grant access after a scope was cleared.
    if (auth.tenantScopeStatus == TenantScopeResolution.ready) {
      return TenantScopeResolution.checking;
    }
    return auth.tenantScopeStatus;
  }

  static String? _scopeGateRedirect(
    TenantScopeResolution status,
    GoRouterState state,
  ) => switch (status) {
    TenantScopeResolution.checking => null,
    TenantScopeResolution.ready => _safeReturnLocation(state) ?? AppRoutes.home,
    TenantScopeResolution.selectionRequired => AppRoutes.settings,
    TenantScopeResolution.unavailable => _unavailableLocation(state),
  };

  static String _scopeGateLocation(GoRouterState state) => Uri(
    path: AppRoutes.tenantScopeCheck,
    queryParameters: <String, String>{'from': _routeToResume(state)},
  ).toString();

  static String _unavailableLocation(GoRouterState state) => Uri(
    path: AppRoutes.tenantScopeUnavailable,
    queryParameters: <String, String>{'from': _routeToResume(state)},
  ).toString();

  static String _routeToResume(GoRouterState state) =>
      _safeReturnLocation(state) ??
      (_requiresTenantScope(state.matchedLocation)
          ? state.uri.toString()
          : AppRoutes.home);

  /// Accepts only local business paths placed in the gate by this router.
  static String? _safeReturnLocation(GoRouterState state) {
    final raw = state.uri.queryParameters['from'];
    if (raw == null || raw.isEmpty) return null;
    final target = Uri.tryParse(raw);
    if (target == null ||
        target.hasScheme ||
        target.hasAuthority ||
        !target.path.startsWith('/') ||
        target.path.startsWith('//') ||
        !_requiresTenantScope(target.path)) {
      return null;
    }
    return target.toString();
  }

  /// Releases the router's resources.
  void dispose() => _router.dispose();
}

/// Re-evaluates the redirect guard whenever auth state changes.
class _AuthRefreshNotifier extends ChangeNotifier {
  _AuthRefreshNotifier(Ref ref) {
    HiveDataSource.tenantScopeChanges.addListener(notifyListeners);
    ref.onDispose(
      () => HiveDataSource.tenantScopeChanges.removeListener(notifyListeners),
    );
    ref.listen<AuthState>(authStateProvider, (
      AuthState? previous,
      AuthState next,
    ) {
      notifyListeners();
    }, fireImmediately: true);
  }
}
