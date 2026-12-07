import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_router.dart';

/// Root router provider.
///
/// Exposing the router through Riverpod keeps a single `GoRouter` instance for
/// the app lifetime, which preserves navigation state across widget rebuilds
/// and makes the router trivially overridable in tests.
///
/// The instance is disposed when the provider's scope is torn down.
final appRouterProvider = Provider<AppRouter>((ref) {
  final router = AppRouter(ref: ref);
  ref.onDispose(router.dispose);
  return router;
});
