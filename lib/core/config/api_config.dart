import 'package:flutter/foundation.dart';

/// Runtime environment for the app.
///
/// Selected at build time via `--dart-define`, e.g.
/// `flutter run --dart-define=API_BASE_URL=https://api.example.com`.
/// No credentials or secrets are ever compiled in; only the base URL is
/// configurable.
enum AppEnvironment {
  development,
  staging,
  production;

  /// Resolves the environment from an `--dart-define` value.
  ///
  /// Defaults to [development] when unset, so a missing define can never
  /// silently point a build at production.
  static AppEnvironment fromName(String? name) {
    switch (name) {
      case 'production':
        return AppEnvironment.production;
      case 'staging':
        return AppEnvironment.staging;
      default:
        return AppEnvironment.development;
    }
  }

  /// Short name used for display and logging.
  String get label => name;

  /// Whether verbose logging is permitted in this environment.
  ///
  /// Hard-coded rather than derived from `kDebugMode` alone so a release build
  /// misconfigured as `development` still cannot log request bodies.
  bool get isLoggingEnabled => this != AppEnvironment.production;

  /// Base URL of the REST API for this environment.
  ///
  /// Resolution order:
  /// 1. `API_BASE_URL` - the single define that matters for real deployments and
  ///    the one to set in CI;
  /// 2. the environment-specific define, for teams that run several environments
  ///    from one build command;
  /// 3. a localhost fallback, used **only** in development so a fresh clone runs
  ///    without configuration.
  ///
  /// A production build never falls back to localhost, so a missing define can
  /// not point a release at a developer machine.
  String get apiBaseUrl {
    const override = String.fromEnvironment('API_BASE_URL');
    if (override.isNotEmpty) return override;

    switch (this) {
      case AppEnvironment.development:
        return const String.fromEnvironment(
          'DEV_API_BASE_URL',
          defaultValue: 'http://localhost:8080/api/v1',
        );
      case AppEnvironment.staging:
        return const String.fromEnvironment(
          'STAGING_API_BASE_URL',
          defaultValue: 'https://staging-api.example.com/api/v1',
        );
      case AppEnvironment.production:
        return const String.fromEnvironment(
          'PRODUCTION_API_BASE_URL',
          defaultValue: 'https://api.example.com/api/v1',
        );
    }
  }
}

/// The active application environment, resolved once from
/// `--dart-define=APP_ENV`. Defaults to [AppEnvironment.development].
AppEnvironment get current => _environment;
final AppEnvironment _environment = AppEnvironment.fromName(
  const String.fromEnvironment('APP_ENV'),
);

/// Centralised API configuration.
///
/// Every network timeout and the base URL live here so behaviour is identical
/// across the app and cannot drift between features.
class ApiConfig {
  const ApiConfig._();

  /// Maximum time to establish a TCP/TLS connection.
  static const Duration connectTimeout = Duration(seconds: 15);

  /// Maximum time to transmit the request.
  static const Duration sendTimeout = Duration(seconds: 15);

  /// Maximum time to wait for response bytes once sent.
  static const Duration receiveTimeout = Duration(seconds: 20);

  /// Number of automatic retries for idempotent, transient failures.
  static const int maxRetries = 2;

  /// Base delay for exponential backoff between retries.
  static const Duration retryBaseDelay = Duration(milliseconds: 400);

  /// HTTP status codes that indicate a transient server-side fault.
  static const Set<int> retryableStatusCodes = <int>{
    408, // Request Timeout
    429, // Too Many Requests
    500, // Internal Server Error
    502, // Bad Gateway
    503, // Service Unavailable
    504, // Gateway Timeout
  };

  /// Whether the app is running with verbose network logging.
  ///
  /// Requires both a debug build and a non-production environment.
  static bool get isLoggingEnabled => kDebugMode && current.isLoggingEnabled;
}
