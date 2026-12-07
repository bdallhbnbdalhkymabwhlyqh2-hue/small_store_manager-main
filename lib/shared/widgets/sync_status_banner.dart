import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_semantic_colors.dart';
import '../../core/offline/sync_providers.dart';

/// Compact offline and synchronization status for authenticated workflows.
class SyncStatusBanner extends ConsumerStatefulWidget {
  const SyncStatusBanner({super.key});

  @override
  ConsumerState<SyncStatusBanner> createState() => _SyncStatusBannerState();
}

class _SyncStatusBannerState extends ConsumerState<SyncStatusBanner> {
  StreamSubscription<bool>? _subscription;
  bool? _online;

  @override
  void initState() {
    super.initState();
    final monitor = ref.read(networkMonitorProvider);
    monitor.isOnline().then((bool online) {
      if (mounted) setState(() => _online = online);
    });
    _subscription = monitor.onStatusChange.listen(
      (bool online) {
        if (mounted) setState(() => _online = online);
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Could not update the connection indicator: $error');
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);
    final isOnline = _online;

    final (String label, IconData icon, Color color) = switch ((
      isOnline,
      sync,
    )) {
      (false, SyncState(lastError: String(), pending: final count)) => (
        count > 0
            ? 'محفوظ محلياً · تعذرت مزامنة $count عملية'
            : 'غير متصل · تعذر التحقق من المزامنة',
        Icons.sync_problem_outlined,
        semantic.syncFailed,
      ),
      (false, SyncState(pending: final count)) when count > 0 => (
        'محفوظ محلياً · بانتظار مزامنة $count عملية',
        Icons.cloud_upload_outlined,
        semantic.syncPending,
      ),
      (false, _) => (
        'غير متصل · ستتم مزامنة العمليات عند عودة الشبكة',
        Icons.cloud_off_outlined,
        semantic.info,
      ),
      (_, SyncState(isSyncing: true)) => (
        'جارٍ مزامنة البيانات',
        Icons.sync,
        semantic.syncPending,
      ),
      (_, SyncState(lastError: String())) => (
        'تعذرت المزامنة',
        Icons.sync_problem_outlined,
        semantic.syncFailed,
      ),
      (_, SyncState(pending: final count)) when count > 0 => (
        'بانتظار المزامنة: $count عملية',
        Icons.cloud_upload_outlined,
        semantic.syncPending,
      ),
      (true, _) => (
        'لا توجد عمليات بانتظار المزامنة',
        Icons.cloud_done_outlined,
        semantic.success,
      ),
      _ => (
        'جارٍ التحقق من الاتصال',
        Icons.cloud_queue_outlined,
        theme.colorScheme.onSurfaceVariant,
      ),
    };

    final canRetry =
        isOnline == true &&
        !sync.isSyncing &&
        (sync.pending > 0 || sync.lastError != null);

    return Card(
      color: color.withValues(
        alpha: theme.brightness == Brightness.light ? 0.08 : 0.16,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            if (sync.isSyncing && isOnline != false)
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else
              Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (canRetry)
              TextButton(
                onPressed: () =>
                    ref.read(syncControllerProvider.notifier).syncNow(),
                child: const Text('مزامنة'),
              ),
          ],
        ),
      ),
    );
  }
}
