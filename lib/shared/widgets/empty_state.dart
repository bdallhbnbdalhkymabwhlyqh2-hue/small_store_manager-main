import 'package:flutter/material.dart';

/// Placeholder shown when a list has no rows.
///
/// Shared so every screen renders an empty state the same way.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.icon = Icons.inventory_2_outlined,
    this.action,
    this.title,
  });

  /// Arabic-first explanation of why the list is empty.
  final String message;

  /// Illustrative icon.
  final IconData icon;

  /// Optional call to action, typically an "add" button.
  final Widget? action;

  /// Optional short heading displayed above [message].
  final String? title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: theme.colorScheme.primary),
            ),
            const SizedBox(height: 16),
            if (title != null) ...[
              Text(
                title!,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// Inline error state for a failed load, with a retry affordance.
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = 'إعادة المحاولة',
  });

  /// Error text to display.
  final String message;

  /// Invoked when the user asks to try again.
  final VoidCallback? onRetry;

  /// Label for the retry button.
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final displayMessage = _isTechnicalMessage(message)
        ? 'تعذر تحميل البيانات. حاول مرة أخرى.'
        : message;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 44,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              displayMessage,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(retryLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool _isTechnicalMessage(String value) {
    final normalized = value.toLowerCase();
    return normalized.contains('exception') ||
        normalized.contains('error:') ||
        normalized.startsWith('bad state:') ||
        normalized.contains('postgrest') ||
        normalized.contains('socketexception') ||
        normalized.contains('failed host lookup');
  }
}
