import 'dart:developer' as developer;

import 'package:dio/dio.dart';

import '../../config/api_config.dart';

/// Logs requests and responses, but only in non-production builds.
///
/// Redacts `Authorization` headers so bearer tokens never reach the log, and
/// caps body sizes so a large payload cannot flood the console.
class LoggingInterceptor extends Interceptor {
  const LoggingInterceptor();

  /// Header names whose values must never be logged.
  static const Set<String> sensitiveHeaders = <String>{'authorization'};

  /// Maximum number of body characters printed.
  static const int maxBodyLength = 1000;

  static bool get _enabled => ApiConfig.isLoggingEnabled;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_enabled) {
      developer.log(
        '→ ${options.method} ${options.uri}',
        name: 'api',
        error: _redactHeaders(options.headers),
      );
    }
    handler.next(options);
  }

  @override
  void onResponse(
    Response<Object?> response,
    ResponseInterceptorHandler handler,
  ) {
    if (_enabled) {
      developer.log(
        '← ${response.statusCode} ${response.requestOptions.uri}',
        name: 'api',
        error: _truncate(response.data),
      );
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (_enabled) {
      developer.log(
        '✗ ${err.response?.statusCode ?? 'ERR'} ${err.requestOptions.uri}',
        name: 'api',
        stackTrace: err.stackTrace,
        error: _truncate(err.response?.data) ?? err.message,
      );
    }
    handler.next(err);
  }

  static String _redactHeaders(Map<String, dynamic> headers) {
    final redacted = <String, dynamic>{};
    for (final entry in headers.entries) {
      redacted[entry.key] = sensitiveHeaders.contains(entry.key.toLowerCase())
          ? '<redacted>'
          : entry.value;
    }
    return redacted.toString();
  }

  static String? _truncate(Object? body) {
    if (body == null) return null;
    final text = body.toString();
    return text.length <= maxBodyLength
        ? text
        : '${text.substring(0, maxBodyLength)}… (truncated)';
  }
}
