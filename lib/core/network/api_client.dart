import 'package:dio/dio.dart';

import '../config/api_config.dart';
import '../error/api_exception.dart';
import 'interceptors/logging_interceptor.dart';
import 'interceptors/retry_interceptor.dart';

/// A generic Dio client for non-authenticated REST endpoints.
///
/// Authentication belongs to Supabase Auth. This client never reads or sends
/// access tokens; current application repositories use Supabase directly.
class ApiClient {
  ApiClient({required String baseUrl, bool enableLogging = true})
    : dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: ApiConfig.connectTimeout,
          sendTimeout: ApiConfig.sendTimeout,
          receiveTimeout: ApiConfig.receiveTimeout,
          contentType: Headers.jsonContentType,
          responseType: ResponseType.json,
          // Let non-2xx statuses flow through so interceptors can act on
          // them rather than having Dio throw before we can map the error.
          validateStatus: (int? status) =>
              status != null && status >= 200 && status < 300,
        ),
      ) {
    dio.interceptors.addAll(<Interceptor>[
      RetryInterceptor(client: dio),
      if (enableLogging) const LoggingInterceptor(),
    ]);
  }

  /// Builds the production client for the active environment.
  factory ApiClient.production({String? baseUrl, bool enableLogging = true}) {
    return ApiClient(
      baseUrl: baseUrl ?? current.apiBaseUrl,
      enableLogging: enableLogging,
    );
  }

  /// The underlying Dio instance. Exposed for repositories to issue requests.
  final Dio dio;

  /// Issues a GET request and returns the decoded body.
  ///
  /// Throws [ApiException] on any failure, so callers never handle
  /// [DioException] directly.
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) {
    return _guard<T>(() => dio.get<T>(path, queryParameters: query));
  }

  /// Issues a POST request and returns the decoded body.
  Future<T> post<T>(String path, {Object? data, Map<String, dynamic>? query}) {
    return _guard<T>(
      () => dio.post<T>(path, data: data, queryParameters: query),
    );
  }

  /// Issues a PUT request and returns the decoded body.
  Future<T> put<T>(String path, {Object? data}) =>
      _guard<T>(() => dio.put<T>(path, data: data));

  /// Issues a DELETE request and returns the decoded body.
  Future<T> delete<T>(String path) => _guard<T>(() => dio.delete<T>(path));

  /// Runs [request], translating any transport error into [ApiException].
  Future<T> _guard<T>(Future<Response<T>> Function() request) async {
    try {
      final response = await request();
      return response.data as T;
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    } on ApiException {
      rethrow;
    } on Object catch (error) {
      throw ApiException(
        type: ApiErrorType.unknown,
        message: 'حدث خطأ غير متوقع',
        rawMessage: error.toString(),
      );
    }
  }

  /// Closes the client and its underlying connection pool.
  void close() => dio.close(force: true);
}
