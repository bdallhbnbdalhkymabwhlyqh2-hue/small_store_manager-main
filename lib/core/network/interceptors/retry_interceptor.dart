import 'dart:async';

import 'package:dio/dio.dart';

import '../../config/api_config.dart';

/// Retries transient failures with exponential backoff.
///
/// **Safety rules** — only requests that are safe to repeat are retried:
/// * the method must be idempotent (`GET`, `HEAD`, `PUT`, `DELETE`);
/// * the failure must be a timeout, connection error, or retryable status;
/// * the request must not already carry the skip-retry marker.
///
/// Non-idempotent calls (`POST`) are deliberately **not** retried, since a
/// blind replay could duplicate a sale or payment.
class RetryInterceptor extends Interceptor {
  RetryInterceptor({
    required Dio client,
    this.maxRetries = ApiConfig.maxRetries,
    this.baseDelay = ApiConfig.retryBaseDelay,
  }) : _client = client;

  /// The configured client used to replay requests.
  ///
  /// Injected rather than constructed internally so a replay keeps the base
  /// URL, headers and interceptors of the original client.
  final Dio _client;

  /// Maximum number of retries after the initial attempt.
  final int maxRetries;

  /// Delay before the first retry; doubled on each subsequent retry.
  final Duration baseDelay;

  /// Marker set on a request that must never be retried.
  static const String skipRetryKey = 'x-skip-retry';

  /// Whether [options] opted out of retrying.
  static bool skipsRetry(RequestOptions options) =>
      options.extra[skipRetryKey] == true;

  /// HTTP methods that are safe to replay.
  static const Set<String> idempotentMethods = <String>{
    'GET',
    'HEAD',
    'OPTIONS',
    'PUT',
    'DELETE',
  };

  /// Whether [error] is worth retrying.
  static bool isRetryable(DioException error) {
    if (!idempotentMethods.contains(
      error.requestOptions.method.toUpperCase(),
    )) {
      return false;
    }
    final status = error.response?.statusCode;
    if (status != null) {
      return ApiConfig.retryableStatusCodes.contains(status);
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      _ => false,
    };
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final request = err.requestOptions;
    final attempt = (request.extra['x-retry-count'] as int? ?? 0);

    if (!isRetryable(err) || skipsRetry(request) || attempt >= maxRetries) {
      handler.next(err);
      return;
    }

    final delay = baseDelay * (1 << attempt);
    await Future<void>.delayed(delay);

    try {
      request.extra['x-retry-count'] = attempt + 1;
      final retried = await _client.request<Object?>(
        request.path,
        data: request.data,
        queryParameters: request.queryParameters,
        cancelToken: request.cancelToken,
        options: Options(
          method: request.method,
          headers: request.headers,
          responseType: request.responseType,
          contentType: request.contentType,
          validateStatus: request.validateStatus,
          sendTimeout: ApiConfig.sendTimeout,
          receiveTimeout: ApiConfig.receiveTimeout,
        ),
      );
      handler.resolve(retried);
    } on DioException catch (e) {
      handler.next(e);
    }
  }
}
