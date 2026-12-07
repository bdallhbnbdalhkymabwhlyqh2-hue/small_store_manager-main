import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';

/// Section heading used to group content on a screen.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  /// Primary heading text.
  final String title;

  /// Optional supporting text rendered beneath [title].
  final String? subtitle;

  /// Optional trailing widget, typically an action button.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitleText = subtitle;
    final trailingWidget = trailing ?? const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitleText != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitleText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          trailingWidget,
        ],
      ),
    );
  }

  /// Convenience factory that resolves [title] and [subtitleKey] from
  /// [AppLocalizations] instead of taking pre-built strings.
  factory SectionHeader.localized(
    BuildContext context, {
    required String titleKey,
    String? subtitleKey,
    Widget? trailing,
  }) {
    final texts = AppLocalizations.of(context);
    return SectionHeader(
      title: texts.localized(titleKey),
      subtitle: subtitleKey == null ? null : texts.localized(subtitleKey),
      trailing: trailing,
    );
  }
}
