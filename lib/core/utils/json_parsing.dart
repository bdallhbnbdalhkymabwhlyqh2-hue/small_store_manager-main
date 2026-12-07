/// Helpers for parsing loosely-typed API payloads.
///
/// Server responses are treated as untrusted input: a missing or malformed
/// field must degrade to a safe default rather than throwing and losing the
/// whole record.
library;

/// Converts a decoded JSON array into string-keyed object rows.
///
/// Supabase/PostgREST commonly decodes arrays as `List<dynamic>`. Callers must
/// convert the rows explicitly instead of assigning a dynamic `.toList()` to
/// a typed list. Unexpected shapes are surfaced with their source and index;
/// they are never replaced with an empty result.
List<Map<String, dynamic>> asJsonMapList(
  Object? value, {
  required String context,
}) {
  if (value is! List) {
    throw FormatException(
      '$context: expected a JSON array, received ${value.runtimeType}.',
    );
  }

  final result = <Map<String, dynamic>>[];
  for (var index = 0; index < value.length; index++) {
    final row = value[index];
    if (row is! Map) {
      throw FormatException(
        '$context[$index]: expected a JSON object, received ${row.runtimeType}.',
      );
    }
    try {
      result.add(Map<String, dynamic>.from(row));
    } on Object catch (error) {
      throw FormatException(
        '$context[$index]: invalid JSON object keys ($error).',
      );
    }
  }
  return result;
}

/// Converts a decoded JSON array of strings (such as a Postgres `uuid[]`).
List<String> asJsonStringList(Object? value, {required String context}) {
  if (value is! List) {
    throw FormatException(
      '$context: expected a JSON array, received ${value.runtimeType}.',
    );
  }
  final result = <String>[];
  for (var index = 0; index < value.length; index++) {
    final item = value[index];
    if (item is! String) {
      throw FormatException(
        '$context[$index]: expected a string, received ${item.runtimeType}.',
      );
    }
    result.add(item);
  }
  return result;
}

/// Reads [key] as an [int], accepting a numeric string or double.
int? asIntOrNull(Object? value) {
  if (value is int) return value;
  if (value is double) return value.isFinite ? value.round() : null;
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// Reads [key] as an [int], or [fallback] when absent or unparseable.
int asInt(Object? value, {int fallback = 0}) => asIntOrNull(value) ?? fallback;

/// Reads [key] as a non-negative [int], clamping negatives to zero.
int asQuantity(Object? value, {int fallback = 0}) {
  final parsed = asIntOrNull(value);
  if (parsed == null) return fallback;
  return parsed < 0 ? 0 : parsed;
}

/// Reads [key] as a [bool], accepting the strings `"true"` and `"false"`.
bool asBool(Object? value, {bool fallback = false}) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    switch (value.trim().toLowerCase()) {
      case 'true':
      case '1':
      case 'yes':
        return true;
      case 'false':
      case '0':
      case 'no':
        return false;
    }
  }
  return fallback;
}

/// Parses [value] as a [DateTime] from an ISO-8601 string or epoch millis.
DateTime? asDateTimeOrNull(Object? value) {
  if (value is DateTime) return value;
  if (value is int) {
    return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
  }
  if (value is String) {
    final parsed = DateTime.tryParse(value.trim());
    if (parsed != null) return parsed.toLocal();
    final millis = int.tryParse(value.trim());
    if (millis != null) {
      return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toLocal();
    }
  }
  return null;
}

/// Reads [value] as a non-empty [String], or `null`.
String? asNonEmptyString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}
