import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'app/app.dart';
import 'core/config/supabase_config.dart';
import 'core/storage/local_storage.dart';

/// Application entry point.
///
/// Local storage is initialised before the first frame so providers can read
/// persisted settings during start-up. A storage failure is deliberately
/// non-fatal: the app still boots and `LocalStorage` falls back to defaults,
/// rather than leaving the user on a permanently blank screen.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
  );

  try {
    // Bounded so a stuck Hive/path_provider call cannot block runApp forever.
    await LocalStorage.initialize().timeout(const Duration(seconds: 5));
  } on Object catch (error) {
    // Storage unavailable; continue with defaults instead of crashing.
    debugPrint('LocalStorage.initialize failed: $error');
  }
  LocalStorage.registerAdapters();

  runApp(const ProviderScope(child: StoreManagerApp()));
}
