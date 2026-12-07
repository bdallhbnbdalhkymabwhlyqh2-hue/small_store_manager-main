import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_localizations.dart';
import '../core/offline/sync_providers.dart';
import '../core/router/router_providers.dart';
import '../core/theme/app_theme.dart';
import '../features/settings/application/settings_providers.dart';

/// Application root.
///
/// Owns only cross-cutting concerns: theme, localisation, RTL direction and
/// the router. Feature state is provided by Riverpod further down the tree.
class StoreManagerApp extends ConsumerWidget {
  const StoreManagerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);

    // Starts the offline sync worker: listens for connectivity returning
    // and refreshes the pending count on start.
    ref.watch(syncControllerProvider);

    return MaterialApp.router(
      // The title is resolved from the locale so it is correct before the first
      // frame is built; falls back to Arabic if localisations are not yet
      // available at this point in the tree.
      onGenerateTitle: (BuildContext context) =>
          AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      // Arabic is listed first so it is the resolved default, and any locale
      // without a matching translation also resolves to Arabic.
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      localeResolutionCallback: AppLocalizations.resolve,
      routerConfig: router.router,
      builder: (BuildContext context, Widget? child) {
        // Force RTL for the Arabic locale even if the platform reports LTR.
        // Directionality.of already handles this, but being explicit guarantees
        // the app never renders mirrored against the Yemen configuration.
        final directionality =
            locale.languageCode == AppLocalizations.arLanguageCode
            ? AppLocalizations.defaultTextDirection
            : null;
        if (directionality == null || child == null) {
          return child ?? const SizedBox.shrink();
        }
        return Directionality(textDirection: directionality, child: child);
      },
    );
  }
}
