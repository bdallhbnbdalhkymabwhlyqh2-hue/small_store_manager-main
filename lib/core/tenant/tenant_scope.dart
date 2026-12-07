import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/hive_data_source.dart';
import '../utils/json_parsing.dart';

/// Result of resolving a user's selected store and branch for app navigation.
///
/// A failed lookup is kept separate from a successful lookup that found no
/// accessible store or branch. Only the latter should send the user to the
/// store selector.
enum TenantScopeResolution { checking, ready, selectionRequired, unavailable }

/// The locally selected, server-validated workspace and branch.
///
/// This value partitions local storage and tags queued operations. It is never
/// an authorization token; each RPC checks membership and branch access again.
class TenantScope {
  const TenantScope({
    required this.userId,
    required this.storeId,
    required this.branchId,
    required this.storeName,
    required this.branchName,
    required this.role,
  });

  final String userId;
  final String storeId;
  final String branchId;
  final String storeName;
  final String branchName;
  final String role;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'userId': userId,
    'storeId': storeId,
    'branchId': branchId,
    'storeName': storeName,
    'branchName': branchName,
    'role': role,
  };

  static TenantScope? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    final userId = asNonEmptyString(json['userId']);
    final storeId = asNonEmptyString(json['storeId']);
    final branchId = asNonEmptyString(json['branchId']);
    if (userId == null || storeId == null || branchId == null) return null;
    return TenantScope(
      userId: userId,
      storeId: storeId,
      branchId: branchId,
      storeName: asNonEmptyString(json['storeName']) ?? '',
      branchName: asNonEmptyString(json['branchName']) ?? '',
      role: asNonEmptyString(json['role']) ?? 'viewer',
    );
  }
}

/// Loads the user's memberships and persists only a currently valid scope.
class TenantScopeRepository {
  TenantScopeRepository({required SupabaseClient client}) : _client = client;

  static const String _boxName = 'tenant_scopes';
  final SupabaseClient _client;

  Future<List<TenantScope>> availableScopes() async {
    final user = _client.auth.currentUser;
    if (user == null) return <TenantScope>[];

    final memberships = asJsonMapList(
      await _client
          .from('store_memberships')
          .select(
            'store_id,role,all_branches,created_at,stores!inner(name,status)',
          )
          .eq('user_id', user.id)
          .eq('status', 'active')
          .order('created_at'),
      context: 'store_memberships',
    );
    final scopes = <TenantScope>[];
    for (final row in memberships) {
      final membership = row;
      final storeId = membership['store_id']?.toString();
      if (storeId == null || storeId.isEmpty) continue;
      final rawStore = membership['stores'];
      final Map<String, dynamic> store;
      if (rawStore is Map) {
        store = Map<String, dynamic>.from(rawStore);
      } else if (rawStore is List) {
        final storeRows = asJsonMapList(
          rawStore,
          context: 'store_memberships.stores',
        );
        if (storeRows.length != 1) {
          throw const FormatException(
            'store_memberships.stores: expected exactly one related store.',
          );
        }
        store = storeRows.single;
      } else {
        throw FormatException(
          'store_memberships.stores: expected a related store object, received ${rawStore.runtimeType}.',
        );
      }

      var branchesQuery = _client
          .from('store_branches')
          .select('id,name')
          .eq('store_id', storeId)
          .eq('is_active', true);
      if (membership['all_branches'] != true) {
        final assignments = await _client
            .from('member_branch_access')
            .select('branch_id')
            .eq('store_id', storeId)
            .eq('user_id', user.id);
        final ids = assignments
            .map((Map<String, dynamic> item) => item['branch_id']?.toString())
            .whereType<String>()
            .toList();
        if (ids.isEmpty) continue;
        branchesQuery = branchesQuery.inFilter('id', ids);
      }
      final branches = await branchesQuery.order('created_at');
      for (final branch in branches) {
        final branchId = branch['id']?.toString();
        if (branchId == null || branchId.isEmpty) continue;
        scopes.add(
          TenantScope(
            userId: user.id,
            storeId: storeId,
            branchId: branchId,
            storeName: store['name']?.toString() ?? '',
            branchName: branch['name']?.toString() ?? '',
            role: membership['role']?.toString() ?? 'viewer',
          ),
        );
      }
    }
    if (_client.auth.currentUser?.id != user.id) return <TenantScope>[];
    return scopes;
  }

  Future<TenantScope?> activateForCurrentUser() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      HiveDataSource.clearActiveTenant();
      return null;
    }
    final scopes = await availableScopes();
    if (_client.auth.currentUser?.id != user.id) return null;
    if (scopes.isEmpty) {
      HiveDataSource.clearActiveTenant();
      return null;
    }
    final cached = await _read(user.id);
    final scope = scopes.cast<TenantScope?>().firstWhere(
      (TenantScope? candidate) =>
          candidate?.storeId == cached?.storeId &&
          candidate?.branchId == cached?.branchId,
      orElse: () => scopes.first,
    )!;
    await _save(scope);
    return scope;
  }

  /// Changes local selection only to a scope returned by a fresh membership
  /// and branch query. The server still rechecks it for every operation.
  Future<TenantScope> select(TenantScope requested) async {
    final scopes = await availableScopes();
    TenantScope? selected;
    for (final scope in scopes) {
      if (scope.userId == requested.userId &&
          scope.storeId == requested.storeId &&
          scope.branchId == requested.branchId) {
        selected = scope;
        break;
      }
    }
    if (selected == null) {
      throw StateError('The selected store or branch is no longer accessible.');
    }
    await _save(selected);
    return selected;
  }

  /// Restores the last validated scope when the persisted auth session is
  /// usable offline. The server still revalidates it before every queued write.
  Future<TenantScope?> restoreCached(String userId) async {
    if (_client.auth.currentUser?.id != userId) return null;
    final scope = await _read(userId);
    if (_client.auth.currentUser?.id != userId) return null;
    if (scope == null) {
      HiveDataSource.clearActiveTenant();
      return null;
    }
    _activate(scope);
    return scope;
  }

  Future<TenantScope?> currentScope() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return null;
    final scope = await _read(userId);
    if (_client.auth.currentUser?.id != userId) return null;
    return scope;
  }

  Future<TenantScope?> _read(String userId) async {
    try {
      final box = await Hive.openBox<dynamic>(_boxName);
      final scope = TenantScope.fromJson(box.get(userId));
      return scope?.userId == userId ? scope : null;
    } on Object {
      return null;
    }
  }

  Future<void> _save(TenantScope scope) async {
    if (_client.auth.currentUser?.id != scope.userId) return;
    try {
      final box = await Hive.openBox<dynamic>(_boxName);
      await box.put(scope.userId, scope.toJson());
      if (_client.auth.currentUser?.id != scope.userId) return;
      _activate(scope);
    } on Object {
      // Do not fail sign-in because the optional local context cache is absent.
      HiveDataSource.clearActiveTenant();
    }
  }

  void _activate(TenantScope scope) {
    HiveDataSource.setActiveTenant(
      userId: scope.userId,
      storeId: scope.storeId,
      branchId: scope.branchId,
    );
  }
}
