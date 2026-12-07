import 'package:flutter/material.dart';

import '../../core/theme/app_semantic_colors.dart';

/// Compact, text-and-icon status treatment for stock and financial states.
enum StatusTone { success, warning, error, info, neutral }

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.icon,
    required this.tone,
  });

  final String label;
  final IconData icon;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);
    final (Color foreground, Color background) = switch (tone) {
      StatusTone.success => (semantic.success, semantic.successContainer),
      StatusTone.warning => (semantic.warning, semantic.warningContainer),
      StatusTone.error => (semantic.error, semantic.errorContainer),
      StatusTone.info => (semantic.info, semantic.infoContainer),
      StatusTone.neutral => (
        theme.colorScheme.onSurfaceVariant,
        theme.colorScheme.surfaceContainerHigh,
      ),
    };

    return Container(
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: foreground),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}
