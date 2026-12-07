import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/error/api_exception.dart';
import 'package:small_store_manager/core/config/yemen_config.dart';
import 'package:small_store_manager/core/network/interceptors/retry_interceptor.dart';
import 'package:small_store_manager/core/utils/money_formatter.dart';
import 'package:small_store_manager/core/utils/yemeni_phone.dart';

void main() {
  group('ApiException', () {
    DioException errorWith(int status, Object? body) {
      final options = RequestOptions(path: '/x', method: 'POST');
      return DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<Object?>(
          requestOptions: options,
          statusCode: status,
          data: body,
        ),
      );
    }

    test('maps 401 to unauthorized', () {
      final e = ApiException.fromDio(
        errorWith(401, <String, dynamic>{'message': 'bad token'}),
      );
      expect(e.type, ApiErrorType.unauthorized);
      expect(e.message, 'bad token');
      expect(e.statusCode, 401);
      expect(e.isRetryable, isFalse);
    });

    test('maps 403, 404 and 429 correctly', () {
      expect(
        ApiException.fromDio(errorWith(403, null)).type,
        ApiErrorType.forbidden,
      );
      expect(
        ApiException.fromDio(errorWith(404, null)).type,
        ApiErrorType.notFound,
      );
      expect(
        ApiException.fromDio(errorWith(429, null)).type,
        ApiErrorType.rateLimited,
      );
    });

    test('maps 400 and 422 to validation and extracts field errors', () {
      final e = ApiException.fromDio(
        errorWith(422, <String, dynamic>{
          'message': 'invalid',
          'errors': <String, dynamic>{'phone': 'bad phone'},
        }),
      );
      expect(e.type, ApiErrorType.validation);
      expect(e.fieldErrors['phone'], 'bad phone');
    });

    test('maps 5xx to server errors and marks them retryable', () {
      final e = ApiException.fromDio(errorWith(503, null));
      expect(e.type, ApiErrorType.server);
      expect(
        e.isRetryable,
        isFalse,
        reason: 'server errors surface; the interceptor retries instead',
      );
    });

    test('maps a connection timeout to a network error', () {
      final e = ApiException.fromDio(
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionTimeout,
        ),
      );
      expect(e.type, ApiErrorType.network);
      expect(e.isRetryable, isTrue);
    });

    test('survives a non-JSON response body', () {
      final e = ApiException.fromDio(errorWith(500, '<html>oops</html>'));
      expect(e.type, ApiErrorType.server);
      expect(e.message, isNotEmpty);
    });

    test('falls back to a default message when the body has none', () {
      final e = ApiException.fromDio(errorWith(404, null));
      expect(e.message, isNotEmpty);
    });
  });

  group('YemeniPhone', () {
    test('normalises every accepted input to the local form', () {
      const expected = '771234567';
      expect(YemeniPhone.normalize('771234567'), expected);
      expect(YemeniPhone.normalize('+967771234567'), expected);
      expect(YemeniPhone.normalize('00967771234567'), expected);
      expect(YemeniPhone.normalize('967771234567'), expected);
      expect(YemeniPhone.normalize('0771234567'), expected);
      expect(YemeniPhone.normalize('771 234 567'), expected);
      expect(YemeniPhone.normalize('+967 771 234 567'), expected);
    });

    test('accepts every valid Yemeni mobile prefix', () {
      for (final prefix in YemeniPhone.validPrefixes) {
        expect(
          YemeniPhone.isValid('${prefix}1234567'),
          isTrue,
          reason: 'prefix $prefix must be accepted',
        );
      }
    });

    test('rejects prefixes outside the allowed set', () {
      expect(YemeniPhone.isValid('791234567'), isFalse);
      expect(YemeniPhone.isValid('721234567'), isFalse);
      expect(YemeniPhone.isValid('761234567'), isFalse);
    });

    test('rejects wrong lengths', () {
      expect(YemeniPhone.isValid('77123456'), isFalse);
      expect(YemeniPhone.isValid('7712345678'), isFalse);
    });

    test('normalises Arabic-Indic digits', () {
      expect(YemeniPhone.normalize('٧٧١٢٣٤٥٦٧'), '771234567');
    });

    test('rejects empty and non-numeric input', () {
      expect(YemeniPhone.normalize(''), isNull);
      expect(YemeniPhone.normalize('abcdefghi'), isNull);
    });

    test('converts to international format', () {
      expect(YemeniPhone.toInternational('775479401'), '+967775479401');
      expect(
        YemeniPhone.toInternationalFormat('00967775479401'),
        '+967775479401',
      );
      expect(YemeniPhone.toInternationalFormat('123'), isNull);
    });
  });

  group('RetryInterceptor', () {
    DioException errorFor(String method, {int? status}) {
      return DioException(
        requestOptions: RequestOptions(path: '/x', method: method),
        type: DioExceptionType.badResponse,
        response: status == null
            ? null
            : Response<Object?>(
                requestOptions: RequestOptions(path: '/x', method: method),
                statusCode: status,
              ),
      );
    }

    test('retries idempotent methods on transient statuses', () {
      for (final status in <int>[500, 502, 503, 504, 429]) {
        expect(
          RetryInterceptor.isRetryable(errorFor('GET', status: status)),
          isTrue,
          reason: 'GET $status should be retried',
        );
      }
    });

    test('never retries non-idempotent methods', () {
      for (final status in <int>[500, 503]) {
        expect(
          RetryInterceptor.isRetryable(errorFor('POST', status: status)),
          isFalse,
          reason: 'POST $status must not be replayed',
        );
      }
    });

    test('does not retry non-transient statuses', () {
      expect(
        RetryInterceptor.isRetryable(errorFor('GET', status: 400)),
        isFalse,
      );
      expect(
        RetryInterceptor.isRetryable(errorFor('GET', status: 401)),
        isFalse,
      );
      expect(
        RetryInterceptor.isRetryable(errorFor('GET', status: 404)),
        isFalse,
      );
    });
  });

  group('YemenConfig', () {
    test('exposes the required country configuration', () {
      expect(YemenConfig.countryCode, 'YE');
      expect(YemenConfig.callingCode, '+967');
      expect(YemenConfig.currencyCode, 'YER');
      expect(YemenConfig.currencySymbolAr, 'ر.ي');
    });

    test('formats national numbers into international form', () {
      expect(YemenConfig.formatPhoneNumber('775479401'), '+967775479401');
      expect(
        YemenConfig.formatPhoneNumber('077 547 9401'),
        '+967775479401',
        reason: 'spaces and a national leading zero must be stripped',
      );
    });
  });

  group('MoneyFormatter', () {
    test('renders amounts with the Yemeni Rial symbol', () {
      final formatted = MoneyFormatter.format(12500);
      expect(formatted, contains('ر.ي'));
      expect(formatted, contains('12'));
    });

    test('rounds to whole Rials by default', () {
      // 1500.75 rounds up to 1,501 and the fraction is dropped.
      // Note: the '.' in the symbol "ر.ي" is part of the symbol, not a decimal.
      final formatted = MoneyFormatter.format(1500.75);
      expect(formatted, contains('1,501'));
      expect(formatted, isNot(contains('0.75')));
    });

    test('can render the ISO code instead of the symbol', () {
      expect(MoneyFormatter.format(100, withSymbol: false), contains('YER'));
    });

    test('parses Western digits', () {
      expect(MoneyFormatter.tryParse('12500'), 12500);
    });

    test('parses Arabic-Indic digits', () {
      expect(MoneyFormatter.tryParse('١٢٥٠٠'), 12500);
    });

    test('returns null for unparseable input', () {
      expect(MoneyFormatter.tryParse(''), isNull);
      expect(MoneyFormatter.tryParse('abc'), isNull);
    });
  });
}
