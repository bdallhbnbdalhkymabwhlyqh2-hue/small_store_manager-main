import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/api_client.dart';
import '../application/auth_service.dart';

/// The configured Supabase client, overridable in tests.
final supabaseClientProvider = Provider<SupabaseClient>((ref) {
  return Supabase.instance.client;
});

/// Generic REST client for non-authenticated endpoints.
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient.production();
});

/// Authentication service, the only caller of the auth endpoints.
final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService(
    client: ref.watch(supabaseClientProvider),
  );
});
