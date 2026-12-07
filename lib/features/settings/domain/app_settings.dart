import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

/// User preferences persisted in local storage.
///
/// Kept deliberately small: this phase only needs the settings that the
/// foundation screens actually read. Storage is Hive-backed, so this class is
/// serialised by a hand-written [TypeAdapter] rather than relying on codegen,
/// which keeps the build free of an extra generator step.
class AppSettings {
  const AppSettings({
    this.localeCode = 'ar',
    this.themeMode = ThemeMode.system,
  });

  /// Restores the default (Arabic, system theme) settings.
  static const AppSettings defaults = AppSettings();

  /// BCP-47 language code of the selected UI language.
  final String localeCode;

  /// Selected Material theme brightness mode.
  final ThemeMode themeMode;

  /// The selected locale.
  Locale get locale => Locale(localeCode);

  /// Returns a copy with the given fields replaced.
  AppSettings copyWith({String? localeCode, ThemeMode? themeMode}) {
    return AppSettings(
      localeCode: localeCode ?? this.localeCode,
      themeMode: themeMode ?? this.themeMode,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettings &&
          other.localeCode == localeCode &&
          other.themeMode == themeMode;

  @override
  int get hashCode => Object.hash(localeCode, themeMode);

  @override
  String toString() =>
      'AppSettings(localeCode: $localeCode, themeMode: $themeMode)';
}

/// Hive type adapter for [AppSettings].
class AppSettingsAdapter extends TypeAdapter<AppSettings> {
  /// Hive type id. Never reuse an id for a different type.
  static const int hiveTypeId = 0;

  @override
  int get typeId => hiveTypeId;

  @override
  AppSettings read(BinaryReader reader) {
    final fieldCount = reader.readByte();
    final fields = <int, dynamic>{
      for (var i = 0; i < fieldCount; i++) reader.readByte(): reader.read(),
    };
    return AppSettings(
      localeCode: fields[0] as String? ?? AppSettings.defaults.localeCode,
      themeMode: _themeModeFromIndex(fields[1] as int?),
    );
  }

  @override
  void write(BinaryWriter writer, AppSettings obj) {
    writer
      ..writeByte(2)
      ..writeByte(0)
      ..write(obj.localeCode)
      ..writeByte(1)
      ..write(_themeModeToIndex(obj.themeMode));
  }

  static ThemeMode _themeModeFromIndex(int? index) {
    if (index == null || index < 0 || index >= ThemeMode.values.length) {
      return ThemeMode.system;
    }
    return ThemeMode.values[index];
  }

  static int _themeModeToIndex(ThemeMode mode) => mode.index;
}
