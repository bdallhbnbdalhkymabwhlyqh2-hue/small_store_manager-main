import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/config/supabase_config.dart';

void main() {
  test('Supabase config reads the URL and public key defines', () {
    const expectedUrl = String.fromEnvironment(
      'SUPABASE_URL',
      defaultValue: 'https://ejlnulpowhviqgtwnrfy.supabase.co',
    );
    const expectedAnonKey = String.fromEnvironment(
      'SUPABASE_ANON_KEY',
      defaultValue: String.fromEnvironment(
        'SUPABASE_PUBLISHABLE_KEY',
        defaultValue: 'sb_publishable_3nf1WKJEsn3w_LgSkfPnAA_W4vDHl0D',
      ),
    );

    expect(SupabaseConfig.url, expectedUrl);
    expect(SupabaseConfig.anonKey, expectedAnonKey);
    expect(SupabaseConfig.anonKey, SupabaseConfig.publishableKey);
    expect(SupabaseConfig.isConfigured, isTrue);
  });
}
