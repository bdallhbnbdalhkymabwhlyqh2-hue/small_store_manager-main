import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/data/hive_data_source.dart';
import 'package:small_store_manager/core/storage/local_storage.dart';
import 'package:small_store_manager/features/settings/application/store_profile_providers.dart';
import 'package:small_store_manager/features/settings/domain/store_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('store profile validation accepts optional fields and valid phone', () {
    expect(StoreProfile.validateName(''), isNull);
    expect(StoreProfile.validateName('x' * 81), isNotNull);
    expect(StoreProfile.validatePhone(''), isNull);
    expect(StoreProfile.validatePhone('+967 777 123 456'), isNull);
    expect(StoreProfile.validatePhone('call me'), isNotNull);
    expect(StoreProfile.validateAddress(''), isNull);
    expect(StoreProfile.validateAddress('x' * 201), isNotNull);
  });

  test('store profile persists as a plain settings map', () async {
    HiveDataSource.setActiveTenant(
      userId: 'profile-user',
      storeId: 'profile-store',
      branchId: 'profile-branch',
    );
    final box = await LocalStorage.openSettingsBox();
    final key = LocalStorage.storeScopedKey('store_profile')!;
    final previous = box.get(key);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    addTearDown(() async {
      if (previous == null) {
        await box.delete(key);
      } else {
        await box.put(key, previous);
      }
      await LocalStorage.closeAll();
      HiveDataSource.resetTenantScopeForTesting();
    });

    const profile = StoreProfile(
      name: 'متجر تجريبي',
      phone: '+967 777 123 456',
      address: 'صنعاء',
    );
    expect(
      await container.read(storeProfileProvider.notifier).set(profile),
      isTrue,
    );
    expect(box.get(key), profile.toJson());
    expect(StoreProfile.fromJson(box.get(key)), profile);
  });

  test(
    'store profile does not read or overwrite a shared legacy value without scope',
    () async {
      HiveDataSource.resetTenantScopeForTesting();
      final box = await LocalStorage.openSettingsBox();
      const legacyKey = 'store_profile';
      final previous = box.get(legacyKey);
      const legacy = <String, dynamic>{
        'name': 'Legacy Store',
        'phone': '',
        'address': '',
      };
      await box.put(legacyKey, legacy);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      addTearDown(() async {
        if (previous == null) {
          await box.delete(legacyKey);
        } else {
          await box.put(legacyKey, previous);
        }
        await LocalStorage.closeAll();
        HiveDataSource.resetTenantScopeForTesting();
      });

      final notifier = container.read(storeProfileProvider.notifier);
      await notifier.whenReady();
      expect(container.read(storeProfileProvider), StoreProfile.empty);
      expect(
        await notifier.set(
          const StoreProfile(name: 'Unsaved', phone: '', address: ''),
        ),
        isFalse,
      );
      expect(box.get(legacyKey), legacy);
    },
  );
}
