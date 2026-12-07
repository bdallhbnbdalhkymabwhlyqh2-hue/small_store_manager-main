import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/storage/local_storage.dart';
import '../domain/store_profile.dart';

/// Key inside the settings box that stores the store profile as a plain map.
///
/// Stored as a map rather than a Hive-typed object so no new adapter or type id
/// is introduced; existing persisted settings are untouched.
const String _storeProfileKey = 'store_profile';

/// Holds the store's printable identity.
///
/// Reads once from Hive on first access and persists optimistically on write.
class StoreProfileNotifier extends Notifier<StoreProfile> {
  bool _hasLocalChange = false;
  late Future<void> _loadFuture;

  @override
  StoreProfile build() {
    _loadFuture = _load();
    return StoreProfile.empty;
  }

  /// Waits for the stored profile before a document reads its identity.
  Future<StoreProfile> whenReady() async {
    await _loadFuture;
    return state;
  }

  Future<void> _load() async {
    final scope = HiveDataSource.activeTenantBinding;
    if (scope == null) {
      return;
    }
    try {
      final key = LocalStorage.storeScopedKey(_storeProfileKey, scope: scope)!;
      final box = await LocalStorage.openSettingsBox();
      if (!HiveDataSource.isCurrentTenant(scope)) return;
      final stored = box.get(key);
      final loaded = StoreProfile.fromJson(stored);
      if (!_hasLocalChange && loaded != state) state = loaded;
    } on Object {
      // Storage unavailable; keep the empty profile.
    }
  }

  Future<bool> _persist(StoreProfile profile) async {
    final scope = HiveDataSource.activeTenantBinding;
    if (scope == null) return false;
    try {
      final key = LocalStorage.storeScopedKey(_storeProfileKey, scope: scope)!;
      final box = await LocalStorage.openSettingsBox();
      if (!HiveDataSource.isCurrentTenant(scope)) return false;
      await box.put(key, profile.toJson());
      return true;
    } on Object {
      return false;
    }
  }

  /// Updates the store name.
  Future<void> setName(String value) async {
    _hasLocalChange = true;
    state = state.copyWith(name: value);
    await _persist(state);
  }

  /// Updates the store phone.
  Future<void> setPhone(String value) async {
    _hasLocalChange = true;
    state = state.copyWith(phone: value);
    await _persist(state);
  }

  /// Updates the store address.
  Future<void> setAddress(String value) async {
    _hasLocalChange = true;
    state = state.copyWith(address: value);
    await _persist(state);
  }

  /// Replaces the whole profile at once.
  Future<bool> set(StoreProfile profile) async {
    _hasLocalChange = true;
    state = profile;
    return _persist(profile);
  }
}

/// Provider exposing the store's printable identity.
final storeProfileProvider =
    NotifierProvider<StoreProfileNotifier, StoreProfile>(
      StoreProfileNotifier.new,
    );

/// Exposes the settings box type for callers that need direct access.
typedef StoreProfileBox = Box<dynamic>;
