import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage.dart';
import '../domain/app_settings.dart';

/// Holds the user's persisted preferences.
///
/// [build] reads from Hive once; writes update state optimistically and then
/// persist, so the UI never waits on storage to reflect a change.
class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    // Kick off the initial read. The synchronous default is returned first and
    // replaced as soon as Hive responds, keeping first frame free of a spinner.
    _load();
    return AppSettings.defaults;
  }

  Future<void> _load() async {
    final loaded = await LocalStorage.loadSettings();
    if (loaded != state) state = loaded;
  }

  /// Sets the UI language by BCP-47 code.
  Future<void> setLocale(String localeCode) async {
    if (localeCode == state.localeCode) return;
    state = state.copyWith(localeCode: localeCode);
    await LocalStorage.saveSettings(state);
  }

  /// Sets the app theme brightness mode.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == state.themeMode) return;
    state = state.copyWith(themeMode: mode);
    await LocalStorage.saveSettings(state);
  }

  /// Restores Arabic and the system theme.
  Future<void> reset() async {
    state = AppSettings.defaults;
    await LocalStorage.saveSettings(state);
  }
}

/// Provider for the user's persisted preferences.
final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

/// Convenience provider exposing just the active [Locale].
final localeProvider = Provider<Locale>((ref) {
  return ref.watch(settingsProvider.select((s) => s.locale));
});

/// Convenience provider exposing just the active [ThemeMode].
final themeModeProvider = Provider<ThemeMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.themeMode));
});
