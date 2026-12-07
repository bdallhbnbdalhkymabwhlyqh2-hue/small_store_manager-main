import 'package:dio/dio.dart';

/// Domain-level failure categories surfaced to the UI.
///
/// Screens branch on these instead of inspecting HTTP status codes, so the
/// presentation layer never depends on transport details.
enum ApiErrorType {
  /// No usable connection, DNS failure, or the request timed out.
  network,

  /// The server rejected the supplied credentials.
  unauthorized,

  /// The caller lacks permission for this resource.
  forbidden,

  /// The requested resource does not exist.
  notFound,

  /// The request was rejected as invalid (HTTP 400/422).
  validation,

  /// The caller has sent too many requests.
  rateLimited,

  /// The server failed to process an otherwise valid request.
  server,

  /// The response could not be parsed.
  parsing,

  /// Anything not covered above.
  unknown,
}

/// A transport or server failure translated into a domain-level error.
///
/// Carries a user-safe [message] so UI code can display it directly without
/// leaking raw server payloads, while [statusCode] and [rawMessage] remain
/// available for logging.
class ApiException implements Exception {
  const ApiException({
    required this.type,
    required this.message,
    this.statusCode,
    this.rawMessage,
    this.fieldErrors = const <String, String>{},
  });

  /// Builds an [ApiException] from a Dio error.
  factory ApiException.fromDio(DioException error) {
    final response = error.response;
    final statusCode = response?.statusCode;
    final data = response?.data;

    final parsed = _parseBody(data);
    final rawMessage = parsed.message;

    return ApiException(
      type: _typeForStatus(statusCode, error.type),
      message: _messageFor(_typeForStatus(statusCode, error.type), parsed),
      statusCode: statusCode,
      rawMessage: rawMessage,
      fieldErrors: parsed.fieldErrors,
    );
  }

  /// Failure category driving UI behaviour.
  final ApiErrorType type;

  /// User-safe message, safe to render.
  final String message;

  /// HTTP status code, when a response was received.
  final int? statusCode;

  /// Original server message, for logging only.
  final String? rawMessage;

  /// Per-field validation messages keyed by field name.
  final Map<String, String> fieldErrors;

  /// Whether retrying the same request could plausibly succeed.
  bool get isRetryable =>
      type == ApiErrorType.network || type == ApiErrorType.rateLimited;

  static ApiErrorType _typeForStatus(int? status, DioExceptionType dioType) {
    if (status != null) {
      if (status == 401) return ApiErrorType.unauthorized;
      if (status == 403) return ApiErrorType.forbidden;
      if (status == 404) return ApiErrorType.notFound;
      if (status == 400 || status == 422) return ApiErrorType.validation;
      if (status == 429) return ApiErrorType.rateLimited;
      if (status >= 500) return ApiErrorType.server;
    }
    return switch (dioType) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => ApiErrorType.network,
      // Remaining transport-level variants carry no status code, so they are
      // treated as unknown rather than assuming a category.
      _ => ApiErrorType.unknown,
    };
  }

  static String _messageFor(ApiErrorType type, _ParsedBody parsed) {
    final serverMessage = parsed.message?.trim();
    if (serverMessage != null && serverMessage.isNotEmpty) {
      return serverMessage;
    }
    return switch (type) {
      ApiErrorType.network => 'تعذر الاتصال بالخادم، تحقق من الشبكة',
      ApiErrorType.unauthorized => 'بيانات الدخول غير صحيحة',
      ApiErrorType.forbidden => 'ليس لديك صلاحية للقيام بهذا الإجراء',
      ApiErrorType.notFound => 'العنصر المطلوب غير موجود',
      ApiErrorType.validation => 'البيانات المدخلة غير صحيحة',
      ApiErrorType.rateLimited => 'عدد كبير من الطلبات، حاول لاحقاً',
      ApiErrorType.server => 'خطأ في الخادم، حاول مرة أخرى',
      ApiErrorType.parsing => 'تعذر قراءة رد الخادم',
      ApiErrorType.unknown => 'حدث خطأ غير متوقع',
    };
  }

  /// Extracts a message and field errors from a response body.
  ///
  /// Handles the common shapes (`{"message": ...}`, `{"error": ...}`) and
  /// tolerates non-JSON bodies, which would otherwise crash the error path.
  static _ParsedBody _parseBody(Object? data) {
    if (data is Map<String, dynamic>) {
      final message = data['message'] ?? data['error'] ?? data['detail'];
      final errors = data['errors'] ?? data['fieldErrors'];
      final fieldErrors = <String, String>{};
      if (errors is Map) {
        for (final entry in errors.entries) {
          final value = entry.value;
          fieldErrors[entry.key.toString()] = value is List && value.isNotEmpty
              ? value.first.toString()
              : value?.toString() ?? '';
        }
      }
      return _ParsedBody(message?.toString(), fieldErrors);
    }
    if (data is String && data.isNotEmpty && data.length < 300) {
      return _ParsedBody(data, const <String, String>{});
    }
    return const _ParsedBody(null, <String, String>{});
  }

  @override
  String toString() =>
      'ApiException($type, status: $statusCode, message: $message)';
}

/// Message and field errors parsed out of a response body.
class _ParsedBody {
  const _ParsedBody(this.message, this.fieldErrors);

  final String? message;
  final Map<String, String> fieldErrors;
}
