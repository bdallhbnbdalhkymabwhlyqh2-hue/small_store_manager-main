import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/utils/json_parsing.dart';

void main() {
  group('asJsonMapList', () {
    test('converts decoded List<dynamic> rows to typed maps', () {
      final decoded = jsonDecode('[{"id":"branch-1","is_active":true}]');

      expect(decoded, isA<List<dynamic>>());
      expect(
        asJsonMapList(decoded, context: 'store_branches'),
        <Map<String, dynamic>>[
          <String, dynamic>{'id': 'branch-1', 'is_active': true},
        ],
      );
    });

    test('accepts an empty JSON array', () {
      expect(asJsonMapList(<dynamic>[], context: 'cash_transactions'), isEmpty);
    });

    test('reports a non-array response instead of returning empty rows', () {
      expect(
        () => asJsonMapList(<String, dynamic>{
          'error': 'permission denied',
        }, context: 'cash_transactions'),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            contains('cash_transactions'),
          ),
        ),
      );
    });

    test('reports an unexpected array element with its index', () {
      expect(
        () => asJsonMapList(<dynamic>[
          <String, dynamic>{'id': 'ok'},
          'unexpected',
        ], context: 'staff_list_members'),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            contains('staff_list_members[1]'),
          ),
        ),
      );
    });
  });

  group('asJsonStringList', () {
    test('converts the dynamic uuid array returned by staff RPC', () {
      final decoded = jsonDecode('["branch-1","branch-2"]');
      expect(
        asJsonStringList(decoded, context: 'staff_list_members.branch_ids'),
        <String>['branch-1', 'branch-2'],
      );
    });

    test('accepts an empty array and rejects malformed members', () {
      expect(asJsonStringList(<dynamic>[], context: 'branch_ids'), isEmpty);
      expect(
        () => asJsonStringList(<dynamic>['branch-1', 2], context: 'branch_ids'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
