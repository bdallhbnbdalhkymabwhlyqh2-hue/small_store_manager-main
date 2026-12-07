import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/offline/network_monitor.dart';
import 'package:small_store_manager/core/offline/sync_providers.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/core/tenant/tenant_scope.dart';
import 'package:small_store_manager/features/auth/application/auth_providers.dart';
import 'package:small_store_manager/features/settings/presentation/cash_management_screen.dart';
import 'package:small_store_manager/features/settings/presentation/store_management_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

const _userId = '00000000-0000-4000-8000-000000000001';
const _storeId = '10000000-0000-4000-8000-000000000001';
const _branchId = '20000000-0000-4000-8000-000000000002';

class _TestNetworkMonitor extends NetworkMonitor {
  _TestNetworkMonitor(this.online);

  final bool online;

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get onStatusChange => const Stream<bool>.empty();
}

class _BackendFixture {
  _BackendFixture({required this.client, required this.requests});

  final supabase.SupabaseClient client;
  final List<http.Request> requests;
  List<dynamic> cashTransactions = <dynamic>[];

  Future<http.Response> respond(http.Request request) async {
    if (request.url.path == '/auth/v1/user') {
      return http.Response(
        jsonEncode(<String, Object>{
          'id': _userId,
          'aud': 'authenticated',
          'role': 'authenticated',
          'email': 'owner@example.test',
          'app_metadata': <String, Object>{},
          'user_metadata': <String, Object>{},
          'created_at': '2026-01-01T00:00:00Z',
        }),
        200,
        request: request,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    }

    if (request.url.path.startsWith('/rest/v1/rpc/')) {
      final name = request.url.pathSegments.last;
      final Object result = switch (name) {
        'has_store_permission' => true,
        'staff_list_members' => <Map<String, Object>>[
          <String, Object>{
            'user_id': _userId,
            'email': 'owner@example.test',
            'role': 'owner',
            'status': 'active',
            'all_branches': true,
            'created_at': '2026-01-01T00:00:00Z',
            'branch_ids': <String>[_branchId],
          },
        ],
        'tenant_cash_adjustment' => true,
        _ => <String, dynamic>{},
      };
      return http.Response(
        jsonEncode(result),
        200,
        request: request,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    }

    if (request.method == 'GET') {
      final Object rows = switch (request.url.path) {
        '/rest/v1/store_branches' => <Map<String, Object>>[
          <String, Object>{
            'id': _branchId,
            'name': 'الفرع الرئيسي',
            'is_active': true,
          },
        ],
        '/rest/v1/permission_catalog' => <Map<String, Object>>[
          <String, Object>{
            'permission_key': 'cash.manage',
            'domain': 'cash',
            'action': 'manage',
            'description': 'Manage cash',
          },
        ],
        '/rest/v1/member_permission_overrides' => <dynamic>[],
        '/rest/v1/store_invitations' => <dynamic>[],
        '/rest/v1/store_audit_log' => <dynamic>[],
        '/rest/v1/store_cash_accounts' => <Map<String, Object>>[
          <String, Object>{
            'id': 'cash-account-1',
            'name': 'الصندوق الرئيسي',
            'balance': 12500,
            'is_active': true,
          },
        ],
        '/rest/v1/cash_transactions' => cashTransactions,
        _ => <dynamic>[],
      };
      return http.Response(
        jsonEncode(rows),
        200,
        request: request,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    }

    return http.Response(
      '{}',
      201,
      request: request,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );
  }
}

Future<_BackendFixture> _createBackend() async {
  final requests = <http.Request>[];
  late final _BackendFixture fixture;
  final client = supabase.SupabaseClient(
    'https://shape-test.supabase.co',
    'test-anon-key',
    authOptions: const supabase.AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((http.Request request) async {
      requests.add(request);
      return fixture.respond(request);
    }),
  );
  fixture = _BackendFixture(client: client, requests: requests);

  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final header = base64Url
      .encode(utf8.encode(jsonEncode(<String, String>{'alg': 'HS256'})))
      .replaceAll('=', '');
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode(<String, Object>{
            'sub': _userId,
            'aud': 'authenticated',
            'role': 'authenticated',
            'iat': now,
            'exp': now + 3600,
          }),
        ),
      )
      .replaceAll('=', '');
  await client.auth.setSession(
    'test-refresh-token',
    accessToken: '$header.$payload.c2ln',
  );
  return fixture;
}

void main() {
  late Directory tempDir;
  late _BackendFixture backend;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('settings_api_shape_test');
    Hive.init(tempDir.path);
    LocalStorage.registerAdapters();
    await Hive.openBox<dynamic>(HiveDataSource.pendingBoxName);
    backend = await _createBackend();
    final scopes = await Hive.openBox<dynamic>('tenant_scopes');
    await scopes.put(
      _userId,
      const TenantScope(
        userId: _userId,
        storeId: _storeId,
        branchId: _branchId,
        storeName: 'المتجر',
        branchName: 'الفرع الرئيسي',
        role: 'owner',
      ).toJson(),
    );
    HiveDataSource.setActiveTenant(
      userId: _userId,
      storeId: _storeId,
      branchId: _branchId,
    );
  });

  tearDown(() async {
    await backend.client.dispose();
    await Hive.close();
    HiveDataSource.resetTenantScopeForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  Future<void> pumpScreen(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(backend.client),
          networkMonitorProvider.overrideWithValue(_TestNetworkMonitor(false)),
        ],
        child: MaterialApp(home: child),
      ),
    );
    // Cash has an indeterminate loading indicator; advance async work without
    // waiting for an animation that is designed never to settle.
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
  }

  testWidgets('staff, branch, and permission JSON arrays load from Supabase', (
    WidgetTester tester,
  ) async {
    await pumpScreen(tester, const StoreManagementScreen());
    expect(find.text('owner@example.test'), findsOneWidget);
    expect(find.text('الفرع الرئيسي'), findsWidgets);
    expect(find.text('إدارة المتجر'), findsOneWidget);
  });

  testWidgets('cash reads dynamic JSON rows and shows the server balance', (
    WidgetTester tester,
  ) async {
    await pumpScreen(tester, const CashManagementScreen());

    expect(find.text('12,500 ر.ي'), findsOneWidget);
    expect(find.text('تعذر تحميل بيانات الصندوق من الخادم.'), findsNothing);
  });

  testWidgets('cash reports malformed rows instead of hiding them as empty', (
    WidgetTester tester,
  ) async {
    backend.cashTransactions = <dynamic>['not-an-object'];

    await pumpScreen(tester, const CashManagementScreen());

    expect(find.text('تعذر تحميل بيانات الصندوق من الخادم.'), findsOneWidget);
    expect(find.text('لا توجد حركات نقدية مسجلة.'), findsNothing);
  });
}
