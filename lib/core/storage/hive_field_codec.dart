import 'package:hive/hive.dart';

import '../finance/money.dart';

/// Reads Hive fields defensively, one numeric key at a time.
///
/// Adapters written for plain `BinaryReader` must handle a *missing* key (a
/// field added after a record was written) and a *null* value independently.
/// This helper centralises both cases so every model degrades to a documented
/// default instead of throwing on legacy records — the core requirement for
/// backward-compatible persistence.
///
/// Reads the field map in one pass, exactly matching the layout that the
/// matching `write` method produces.
class HiveFieldReader {
  HiveFieldReader(BinaryReader reader) : _fields = _readFields(reader);

  final Map<int, dynamic> _fields;

  static Map<int, dynamic> _readFields(BinaryReader reader) {
    final fieldCount = reader.readByte();
    return <int, dynamic>{
      for (var i = 0; i < fieldCount; i++) reader.readByte(): reader.read(),
    };
  }

  /// Whether a value is stored under [key].
  bool has(int key) => _fields.containsKey(key);

  /// Reads a [String], falling back to [fallback] when absent or null.
  String string(int key, {String fallback = ''}) {
    final value = _fields[key];
    return value is String ? value : fallback;
  }

  /// Reads a nullable [String].
  String? stringOrNull(int key) {
    final value = _fields[key];
    return value is String ? value : null;
  }

  /// Reads an [int], falling back to [fallback].
  int integer(int key, {int fallback = 0}) {
    final value = _fields[key];
    if (value is int) return value;
    // Tolerate a value written as a double by an older build.
    if (value is double && value.isFinite) return value.round();
    return fallback;
  }

  /// Reads a [bool], falling back to [fallback].
  bool boolean(int key, {bool fallback = false}) {
    final value = _fields[key];
    return value is bool ? value : fallback;
  }

  /// Reads a [Money] stored as its integer unit count.
  Money money(int key, {Money fallback = Money.zero}) {
    return Money(integer(key, fallback: fallback.units));
  }

  /// Reads a [DateTime] stored as milliseconds since epoch (UTC).
  DateTime dateTime(int key, {DateTime? fallback}) {
    final millis = _fields[key];
    if (millis is int) {
      return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toLocal();
    }
    return fallback ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }

  /// Reads a list of raw values, returning an empty list when absent.
  List<dynamic> rawList(int key) {
    final value = _fields[key];
    return value is List ? value : const <dynamic>[];
  }

  /// Reads a list, mapping each element with [convert] and dropping failures.
  ///
  /// A corrupt element is skipped rather than failing the whole record, so one
  /// bad line cannot make a whole invoice unreadable.
  List<T> list<T>(int key, T Function(dynamic value) convert) {
    final result = <T>[];
    for (final value in rawList(key)) {
      try {
        result.add(convert(value));
      } on Object {
        // Skip unreadable element.
      }
    }
    return result;
  }

  /// Reads a map of string keys to string values.
  Map<String, String> stringMap(int key) {
    final value = _fields[key];
    if (value is! Map) return <String, String>{};
    final result = <String, String>{};
    for (final entry in value.entries) {
      final stringValue = entry.value;
      if (stringValue is String) {
        result[entry.key.toString()] = stringValue;
      } else if (stringValue != null) {
        result[entry.key.toString()] = stringValue.toString();
      }
    }
    return result;
  }
}

/// Writes Hive fields in the layout [HiveFieldReader] expects.
///
/// The field-count byte is written **first**, because the reader consumes it
/// before it can know how many fields follow. Pass the exact count of fields
/// the adapter writes; the individual `write` methods then only emit their
/// index and value.
class HiveFieldWriter {
  HiveFieldWriter(this._writer, int fieldCount)
    : assert(fieldCount >= 0 && fieldCount < 256) {
    _writer.writeByte(fieldCount);
  }

  final BinaryWriter _writer;

  /// Writes a [String].
  void string(int key, String value) => _writer
    ..writeByte(key)
    ..write(value);

  /// Writes a nullable [String]; `null` is stored explicitly.
  void stringOrNull(int key, String? value) => _writer
    ..writeByte(key)
    ..write(value);

  /// Writes an [int].
  void integer(int key, int value) => _writer
    ..writeByte(key)
    ..write(value);

  /// Writes a [bool].
  void boolean(int key, bool value) => _writer
    ..writeByte(key)
    ..write(value);

  /// Writes a [Money] as its integer unit count.
  void money(int key, Money value) => integer(key, value.units);

  /// Writes a [DateTime] as UTC milliseconds since epoch.
  void dateTime(int key, DateTime value) =>
      integer(key, value.toUtc().millisecondsSinceEpoch);

  /// Writes a list of already-encodable values.
  void list(int key, List<dynamic> value) => _writer
    ..writeByte(key)
    ..write(value);

  /// Writes a map of string keys to string values.
  void stringMap(int key, Map<String, String> value) => _writer
    ..writeByte(key)
    ..write(value);
}
