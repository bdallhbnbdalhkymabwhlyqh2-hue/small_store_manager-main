import 'package:connectivity_plus/connectivity_plus.dart';

/// Thin wrapper over [Connectivity] so the rest of the app depends on a single
/// small interface rather than the plugin directly.
///
/// The plugin reports the *interface* type, not whether the internet is truly
/// reachable, so [isOnline] is treated as a hint: a true result still lets the
/// sync attempt fail, while a false result lets it skip without a request.
class NetworkMonitor {
  NetworkMonitor({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  /// Whether the device currently reports a network connection.
  Future<bool> isOnline() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return results.any(
        (ConnectivityResult r) => r != ConnectivityResult.none,
      );
    } on Object {
      // If the platform cannot report connectivity, assume online and let the
      // request itself decide; never block sync on a probe failure.
      return true;
    }
  }

  /// Emits whenever connectivity changes.
  Stream<bool> get onStatusChange => _connectivity.onConnectivityChanged
      .map(
        (List<ConnectivityResult> results) =>
            results.any((ConnectivityResult r) => r != ConnectivityResult.none),
      )
      .distinct();
}
