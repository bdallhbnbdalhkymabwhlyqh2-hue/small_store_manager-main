import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/offline/sync_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../application/category_providers.dart';
import '../domain/product.dart';

/// Category administration backed by the existing offline sync collection.
class CategoryListScreen extends ConsumerStatefulWidget {
  const CategoryListScreen({super.key});

  @override
  ConsumerState<CategoryListScreen> createState() => _CategoryListScreenState();
}

class _CategoryListScreenState extends ConsumerState<CategoryListScreen> {
  bool _showArchived = false;
  final Set<String> _saving = <String>{};

  Future<void> _edit(Category? category) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _CategoryNameDialog(initialName: category?.name ?? ''),
    );
    if (value == null || !mounted) return;
    final key = category?.id ?? 'new';
    setState(() => _saving.add(key));
    try {
      final repository = ref.read(categoryRepositoryProvider);
      if (category == null) {
        await repository.create(value);
      } else {
        await repository.rename(category, value);
      }
      ref.read(categoryRevisionProvider.notifier).bump();
      ref.read(syncDataRevisionProvider.notifier).bump();
    } on Object catch (error) {
      _showError('تعذر حفظ الفئة: $error');
    } finally {
      if (mounted) setState(() => _saving.remove(key));
    }
  }

  Future<void> _archive(Category category) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('أرشفة الفئة؟'),
        content: Text('ستبقى منتجات الفئة وسجلاتها محفوظة: ${category.name}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('أرشفة'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving.add(category.id));
    try {
      await ref.read(categoryRepositoryProvider).archive(category);
      ref.read(categoryRevisionProvider.notifier).bump();
      ref.read(syncDataRevisionProvider.notifier).bump();
    } on Object catch (error) {
      _showError('تعذر أرشفة الفئة: $error');
    } finally {
      if (mounted) setState(() => _saving.remove(category.id));
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    final pending = ref.watch(pendingCategoryIdsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة الفئات'),
        actions: [
          IconButton(
            tooltip: 'تحديث الفئات',
            onPressed: () {
              ref.invalidate(categoriesProvider);
              ref.invalidate(pendingCategoryIdsProvider);
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(null),
        icon: const Icon(Icons.add),
        label: const Text('فئة جديدة'),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.screenPadding,
              8,
              AppTheme.screenPadding,
              0,
            ),
            child: SyncStatusBanner(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.screenPadding,
              vertical: 8,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilterChip(
                label: const Text('إظهار المؤرشفة'),
                selected: _showArchived,
                onSelected: (value) => setState(() => _showArchived = value),
              ),
            ),
          ),
          Expanded(
            child: categories.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _RetryPanel(
                message: '$error',
                onRetry: () => ref.invalidate(categoriesProvider),
              ),
              data: (values) {
                final visible = values
                    .where((category) => _showArchived || category.isActive)
                    .toList();
                if (visible.isEmpty) {
                  return EmptyState(
                    title: _showArchived ? 'لا توجد فئات' : 'لا توجد فئات نشطة',
                    message:
                        'أنشئ فئات لاختيارها عند إضافة المنتجات وتصفيتها في التقارير.',
                    icon: Icons.category_outlined,
                    action: FilledButton.icon(
                      onPressed: () => _edit(null),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة فئة'),
                    ),
                  );
                }
                final pendingIds = pending.asData?.value ?? const <String>{};
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppTheme.screenPadding,
                    4,
                    AppTheme.screenPadding,
                    96,
                  ),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final category = visible[index];
                    final busy = _saving.contains(category.id);
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          category.isActive
                              ? Icons.category_outlined
                              : Icons.archive_outlined,
                        ),
                        title: Text(category.name),
                        subtitle: Text(
                          !category.isActive
                              ? 'مؤرشفة'
                              : pending.isLoading
                              ? 'جارٍ التحقق من المزامنة'
                              : pending.hasError
                              ? 'تعذر التحقق من حالة المزامنة'
                              : pendingIds.contains(category.id)
                              ? 'محفوظة محليًا · بانتظار المزامنة'
                              : 'مزامنتها مؤكدة',
                        ),
                        trailing: busy
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : PopupMenuButton<String>(
                                onSelected: (value) {
                                  if (value == 'edit') _edit(category);
                                  if (value == 'archive') _archive(category);
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('تعديل / استعادة'),
                                  ),
                                  if (category.isActive)
                                    const PopupMenuItem(
                                      value: 'archive',
                                      child: Text('أرشفة'),
                                    ),
                                ],
                              ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryNameDialog extends StatefulWidget {
  const _CategoryNameDialog({required this.initialName});
  final String initialName;
  @override
  State<_CategoryNameDialog> createState() => _CategoryNameDialogState();
}

class _CategoryNameDialogState extends State<_CategoryNameDialog> {
  late final TextEditingController _controller;
  String? _error;
  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initialName.isEmpty ? 'فئة جديدة' : 'تعديل الفئة'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 80,
      decoration: InputDecoration(labelText: 'اسم الفئة', errorText: _error),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      FilledButton(onPressed: _submit, child: const Text('حفظ')),
    ],
  );
  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'أدخل اسم الفئة');
      return;
    }
    Navigator.pop(context, name);
  }
}

class _RetryPanel extends StatelessWidget {
  const _RetryPanel({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, textAlign: TextAlign.center),
        TextButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
      ],
    ),
  );
}
