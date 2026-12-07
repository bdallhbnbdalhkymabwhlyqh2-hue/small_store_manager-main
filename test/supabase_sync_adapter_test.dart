import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:small_store_manager/core/offline/pending_operation.dart';
import 'package:small_store_manager/core/offline/supabase_sync_adapter.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Harness {
  _Harness(this.client, this.requests);

  final SupabaseClient client;
  final List<http.Request> requests;

  SupabaseSyncAdapter get adapter => SupabaseSyncAdapter(client: client);

  Future<void> close() => client.dispose();
}

Future<_Harness> _harness(Map<String, String> rpcFailures) async {
  final requests = <http.Request>[];
  final client = SupabaseClient(
    'https://integration-test.supabase.co',
    'test-anon-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((http.Request request) async {
      requests.add(request);
      if (request.url.path == '/auth/v1/user') {
        return http.Response(
          jsonEncode(<String, Object>{
            'id': '00000000-0000-4000-8000-000000000001',
            'aud': 'authenticated',
            'role': 'authenticated',
            'email': 'test@example.com',
            'app_metadata': <String, Object>{},
            'user_metadata': <String, Object>{},
            'created_at': '2026-01-01T00:00:00Z',
          }),
          200,
          request: request,
        );
      }
      if (request.url.path.startsWith('/rest/v1/rpc/')) {
        final rpc = request.url.pathSegments.last;
        final failureMessage = rpcFailures[rpc];
        if (failureMessage != null) {
          return http.Response(
            jsonEncode(<String, String>{
              'code': '22023',
              'message': failureMessage,
            }),
            400,
            request: request,
          );
        }
        return http.Response(
          jsonEncode(
            rpc == 'tenant_stock_adjustment' ||
                    rpc == 'tenant_cash_adjustment' ||
                    rpc == 'tenant_soft_delete_record'
                ? true
                : 'record-id',
          ),
          200,
          request: request,
        );
      }
      if (request.method == 'GET') {
        return http.Response('[]', 200, request: request);
      }
      return http.Response('{}', 201, request: request);
    }),
  );
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final header = base64Url
      .encode(utf8.encode(jsonEncode(<String, Object>{'alg': 'HS256'})))
      .replaceAll('=', '');
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode(<String, Object>{
            'sub': '00000000-0000-4000-8000-000000000001',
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
  return _Harness(client, requests);
}

PendingOperation _operation(
  String entity,
  Map<String, dynamic> payload, {
  String? entityId,
  PendingOperationType type = PendingOperationType.update,
}) {
  return PendingOperation(
    id: 'queue-operation',
    entity: entity,
    entityId: entityId ?? payload['id']?.toString() ?? 'record-id',
    type: type,
    payload: payload,
    createdAt: DateTime.utc(2026),
    userId: '00000000-0000-4000-8000-000000000001',
    storeId: '10000000-0000-4000-8000-000000000001',
    branchId: '20000000-0000-4000-8000-000000000002',
  );
}

Map<String, dynamic> _rpcBody(_Harness harness, String name) {
  final request = harness.requests.singleWhere(
    (http.Request request) => request.url.path == '/rest/v1/rpc/$name',
  );
  return jsonDecode(request.body) as Map<String, dynamic>;
}

void main() {
  late _Harness harness;
  final rpcFailures = <String, String>{};

  setUp(() async {
    HiveDataSource.setActiveTenant(
      userId: '00000000-0000-4000-8000-000000000001',
      storeId: '10000000-0000-4000-8000-000000000001',
      branchId: '20000000-0000-4000-8000-000000000002',
    );
    rpcFailures.clear();
    harness = await _harness(rpcFailures);
  });

  tearDown(() async {
    await harness.close();
    HiveDataSource.resetTenantScopeForTesting();
  });

  test(
    'product metadata uses the tenant RPC without any stock field',
    () async {
      await harness.adapter.push(
        _operation('products', <String, dynamic>{
          'id': 'product-1',
          'name': 'Rice',
          'unit': 0,
          'unitCost': 1000,
          'salePrice': 1200,
          'stockQuantity': 18,
          'stock_quantity': 18,
          'updatedAt': '2026-01-01T00:00:00Z',
        }),
      );

      final body = _rpcBody(harness, 'tenant_sync_product');
      expect(body['p_store_id'], '10000000-0000-4000-8000-000000000001');
      final product = body['p_product'] as Map<String, dynamic>;
      expect(product['id'], 'product-1');
      expect(product['store_id'], '10000000-0000-4000-8000-000000000001');
      expect(product['unitCost'], 1000);
      expect(product, isNot(contains('stockQuantity')));
      expect(product, isNot(contains('stock_quantity')));
    },
  );

  test('stock operation calls the branch-scoped adjustment RPC', () async {
    await harness.adapter.push(
      _operation(
        'stock_adjustments',
        <String, dynamic>{
          'operationId': 'stock-op-1',
          'productId': 'product-1',
          'quantityChange': -3,
        },
        entityId: 'stock-op-1',
        type: PendingOperationType.create,
      ),
    );

    expect(_rpcBody(harness, 'tenant_stock_adjustment'), <String, dynamic>{
      'p_store_id': '10000000-0000-4000-8000-000000000001',
      'p_branch_id': '20000000-0000-4000-8000-000000000002',
      'p_operation_id': 'stock-op-1',
      'p_product_id': 'product-1',
      'p_quantity_change': -3,
    });
  });

  test('an operation cannot replay after the selected scope changes', () async {
    final operation = _operation('products', <String, dynamic>{'id': 'p1'});
    HiveDataSource.setActiveTenant(
      userId: '00000000-0000-4000-8000-000000000001',
      storeId: '10000000-0000-4000-8000-000000000099',
      branchId: '20000000-0000-4000-8000-000000000099',
    );

    await expectLater(
      harness.adapter.push(operation),
      throwsA(isA<StateError>()),
    );
    expect(
      harness.requests.where(
        (http.Request request) => request.url.path.startsWith('/rest/v1/rpc/'),
      ),
      isEmpty,
    );
  });

  test(
    'cash adjustments replay with queue ID and active branch context',
    () async {
      final operation = _operation(
        'cash_adjustments',
        <String, dynamic>{'amountChange': -250, 'notes': 'cash purchase'},
        entityId: 'cash-adjustment-1',
        type: PendingOperationType.create,
      );
      await harness.adapter.push(operation);

      expect(_rpcBody(harness, 'tenant_cash_adjustment'), <String, dynamic>{
        'p_store_id': '10000000-0000-4000-8000-000000000001',
        'p_branch_id': '20000000-0000-4000-8000-000000000002',
        'p_operation_id': operation.id,
        'p_amount_change': -250,
        'p_notes': 'cash purchase',
      });
    },
  );

  test(
    'retrying a cash adjustment reuses its durable server idempotency key',
    () async {
      final operation = _operation(
        'cash_adjustments',
        <String, dynamic>{'amountChange': 250, 'notes': 'cash deposit'},
        entityId: 'cash-adjustment-1',
        type: PendingOperationType.create,
      );

      await harness.adapter.push(operation);
      await harness.adapter.push(operation);

      final requestBodies = harness.requests
          .where(
            (http.Request request) =>
                request.url.path == '/rest/v1/rpc/tenant_cash_adjustment',
          )
          .map(
            (http.Request request) =>
                jsonDecode(request.body) as Map<String, dynamic>,
          )
          .toList();
      expect(requestBodies, hasLength(2));
      expect(
        requestBodies.map(
          (Map<String, dynamic> body) => body['p_operation_id'],
        ),
        everyElement(operation.id),
      );
    },
  );

  test('sale and item payload is sent atomically through the RPC', () async {
    final sale = <String, dynamic>{
      'id': 'sale-1',
      'invoiceNumber': 'INV-1',
      'customerId': 'customer-1',
      'customerName': 'Customer',
      'discount': 25,
      'discountIsPercentage': false,
      'paid': 75,
      'status': 1,
      'createdAt': '2026-01-01T00:00:00Z',
      'notes': 'note',
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'productId': 'product-1',
          'productName': 'Rice',
          'quantity': 2,
          'unitPrice': 50,
          'unitCost': 30,
          'discount': 0,
          'discountIsPercentage': false,
        },
      ],
    };
    await harness.adapter.push(_operation('sales', sale));

    final body = _rpcBody(harness, 'tenant_sync_sale');
    expect(body['p_store_id'], '10000000-0000-4000-8000-000000000001');
    expect(body['p_branch_id'], '20000000-0000-4000-8000-000000000002');
    expect(body['p_sale'], sale);
  });

  test(
    'sale returns replay in the original branch and preserve server inputs',
    () async {
      final returnPayload = <String, dynamic>{
        'id': 'return-1',
        'saleId': 'sale-1',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{'saleItemId': 42, 'quantity': 1},
        ],
        'notes': 'damaged item',
        'createdAt': '2026-01-02T00:00:00Z',
      };
      await harness.adapter.push(_operation('sale_returns', returnPayload));

      expect(_rpcBody(harness, 'tenant_sync_sale_return'), <String, dynamic>{
        'p_store_id': '10000000-0000-4000-8000-000000000001',
        'p_branch_id': '20000000-0000-4000-8000-000000000002',
        'p_sale_return': returnPayload,
      });
    },
  );

  test(
    'purchase returns replay through the original tenant and branch RPC',
    () async {
      final returnPayload = <String, dynamic>{
        'id': 'purchase-return-1',
        'purchaseId': 'purchase-1',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{'purchaseItemId': 73, 'quantity': 1},
        ],
        'estimatedRefundAmount': 200,
        'notes': 'damaged item',
        'createdAt': '2026-01-02T00:00:00Z',
      };
      await harness.adapter.push(_operation('purchase_returns', returnPayload));

      expect(
        _rpcBody(harness, 'tenant_sync_purchase_return'),
        <String, dynamic>{
          'p_store_id': '10000000-0000-4000-8000-000000000001',
          'p_branch_id': '20000000-0000-4000-8000-000000000002',
          'p_purchase_return': returnPayload,
        },
      );
    },
  );

  test(
    'purchase and item payload is sent atomically through the RPC',
    () async {
      final purchase = <String, dynamic>{
        'id': 'purchase-1',
        'invoiceNumber': 'PUR-1',
        'supplierId': 'supplier-1',
        'supplierName': 'Supplier',
        'discount': 0,
        'discountIsPercentage': false,
        'paid': 100,
        'status': 1,
        'createdAt': '2026-01-01T00:00:00Z',
        'notes': null,
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'productId': 'product-1',
            'productName': 'Rice',
            'quantity': 5,
            'unitCost': 20,
            'discount': 0,
            'discountIsPercentage': false,
          },
        ],
      };
      await harness.adapter.push(_operation('purchases', purchase));

      expect(_rpcBody(harness, 'tenant_sync_purchase')['p_purchase'], purchase);
    },
  );

  test('supplier payment preserves party type and related IDs', () async {
    final payment = <String, dynamic>{
      'id': 'payment-1',
      'amount': 125,
      'partyId': 'supplier-1',
      'partyType': 1,
      'method': 0,
      'saleId': null,
      'purchaseId': 'purchase-1',
      'notes': null,
      'createdAt': '2026-01-01T00:00:00Z',
    };
    await harness.adapter.push(_operation('payments', payment));

    expect(_rpcBody(harness, 'tenant_sync_payment')['p_payment'], payment);
  });

  test(
    'expense payload calls sync_expense with its client-generated ID',
    () async {
      final expense = <String, dynamic>{
        'id': 'expense-1',
        'amount': 75,
        'category': 3,
        'description': 'Transport',
        'supplierId': null,
        'notes': null,
        'createdAt': '2026-01-01T00:00:00Z',
      };
      await harness.adapter.push(_operation('expenses', expense));

      expect(_rpcBody(harness, 'tenant_sync_expense')['p_expense'], expense);
    },
  );

  test('deletes call the soft-delete RPC with the entity and ID', () async {
    for (final entity in <String>[
      'categories',
      'products',
      'customers',
      'suppliers',
      'payments',
      'expenses',
    ]) {
      await harness.adapter.push(
        _operation(entity, <String, dynamic>{
          'id': '$entity-1',
        }, type: PendingOperationType.delete),
      );
    }

    final deleteRequests = harness.requests.where(
      (http.Request request) =>
          request.url.path == '/rest/v1/rpc/tenant_soft_delete_record',
    );
    expect(deleteRequests, hasLength(6));
    expect(
      deleteRequests
          .map(
            (http.Request request) =>
                (jsonDecode(request.body) as Map<String, dynamic>)['p_entity'],
          )
          .toList(),
      <String>[
        'categories',
        'products',
        'customers',
        'suppliers',
        'payments',
        'expenses',
      ],
    );
    for (final request in deleteRequests) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['p_record_id'], '${body['p_entity']}-1');
    }
  });

  test(
    'categories, customers, and suppliers use schema column names',
    () async {
      await harness.adapter.push(
        _operation('categories', <String, dynamic>{
          'id': 'category-1',
          'name': 'Food',
          'isActive': true,
        }),
      );
      await harness.adapter.push(
        _operation('customers', <String, dynamic>{
          'id': 'customer-1',
          'name': 'Customer',
          'phone': '123',
          'address': null,
          'notes': null,
          'isActive': true,
          'createdAt': '2026-01-01T00:00:00Z',
        }),
      );
      await harness.adapter.push(
        _operation('suppliers', <String, dynamic>{
          'id': 'supplier-1',
          'name': 'Supplier',
          'phone': '456',
          'address': null,
          'notes': null,
          'isActive': true,
          'createdAt': '2026-01-01T00:00:00Z',
        }),
      );

      final rowsByTable = <String, Map<String, dynamic>>{
        for (final request in harness.requests.where(
          (http.Request request) => request.method == 'POST',
        ))
          request.url.pathSegments.last:
              jsonDecode(request.body) as Map<String, dynamic>,
      };
      expect(rowsByTable['categories'], <String, dynamic>{
        'id': 'category-1',
        'store_id': '10000000-0000-4000-8000-000000000001',
        'name': 'Food',
        'is_active': true,
      });
      expect(rowsByTable['customers'], containsPair('is_active', true));
      expect(rowsByTable['customers'], contains('created_at'));
      expect(rowsByTable['suppliers'], containsPair('is_active', true));
      expect(rowsByTable['suppliers'], contains('created_at'));
    },
  );

  test('pull reads every schema-backed collection', () async {
    await harness.adapter.pull(const <PendingOperation>[]);

    final readTables = harness.requests
        .where((http.Request request) => request.method == 'GET')
        .map((http.Request request) => request.url.pathSegments.last)
        .toSet();
    expect(
      readTables,
      containsAll(<String>{
        'categories',
        'products',
        'customers',
        'suppliers',
        'sales',
        'sale_items',
        'purchases',
        'purchase_items',
        'purchase_return_items',
        'payments',
        'expenses',
      }),
    );
  });

  test('RPC errors remain explicit failures', () async {
    const message = 'Sale ID reused with different data';
    rpcFailures['tenant_sync_sale'] = message;

    await expectLater(
      harness.adapter.push(
        _operation('sales', <String, dynamic>{
          'id': 'sale-1',
          'invoiceNumber': 'INV-1',
          'items': <Object>[],
        }),
      ),
      throwsA(
        isA<PostgrestException>().having(
          (PostgrestException error) => error.message,
          'message',
          contains(message),
        ),
      ),
    );
  });
}
