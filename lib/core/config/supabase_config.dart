/// Supabase endpoint and public client key for the application.
///
/// `--dart-define` can override the defaults for another environment. A
/// publishable key is safe for a Flutter client when RLS is enabled. Never put
/// a service-role key in the app.
class SupabaseConfig {
  SupabaseConfig._();

  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://ejlnulpowhviqgtwnrfy.supabase.co',
  );
  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: String.fromEnvironment(
      'SUPABASE_PUBLISHABLE_KEY',
      defaultValue: 'sb_publishable_3nf1WKJEsn3w_LgSkfPnAA_W4vDHl0D',
    ),
  );

  /// Backward-compatible name for callers using Supabase's newer terminology.
  static const String publishableKey = anonKey;

  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;
}
