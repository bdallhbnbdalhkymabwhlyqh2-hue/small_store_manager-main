import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage.dart';
import '../domain/print_settings.dart';

/// Holds print preferences and persists them in the local settings box.
class PrintSettingsNotifier extends Notifier<PrintSettingsConfig> {
  bool _hasLocalChange = false;
  Future<void> _saveQueue = Future<void>.value();
  late Future<void> _loadFuture;

  @override
  PrintSettingsConfig build() {
    _loadFuture = _load();
    return PrintSettingsConfig.defaults;
  }

  /// Waits for the first Hive read before a document resolves its settings.
  Future<PrintSettingsConfig> whenReady() async {
    await _loadFuture;
    return state;
  }

  Future<void> _load() async {
    final loaded = await LocalStorage.loadPrintSettings();
    if (!_hasLocalChange && loaded != state) state = loaded;
  }

  /// Replaces one scope while retaining the other overrides.
  Future<bool> setForScope(PrintSettingsScope scope, PrintSettings settings) {
    _hasLocalChange = true;
    final next = state.withSettingsFor(scope, settings);
    state = next;
    return _persist(next);
  }

  /// Restores the shared defaults and removes every document override.
  Future<bool> restoreDefaults() {
    _hasLocalChange = true;
    state = PrintSettingsConfig.defaults;
    return _persist(state);
  }

  /// Clears an override so the selected document inherits shared defaults.
  Future<bool> clearOverride(PrintSettingsScope scope) {
    if (scope == PrintSettingsScope.defaults) return restoreDefaults();
    _hasLocalChange = true;
    state = state.clearOverride(scope);
    return _persist(state);
  }

  Future<bool> _persist(PrintSettingsConfig value) {
    final result = Completer<bool>();
    final write = _saveQueue.then((_) => LocalStorage.savePrintSettings(value));
    _saveQueue = write.then<void>(
      (bool saved) {
        result.complete(saved);
      },
      onError: (Object error, StackTrace stackTrace) {
        result.complete(false);
      },
    );
    return result.future;
  }
}

/// Current shared and document-specific print preferences.
final printSettingsProvider =
    NotifierProvider<PrintSettingsNotifier, PrintSettingsConfig>(
      PrintSettingsNotifier.new,
    );
