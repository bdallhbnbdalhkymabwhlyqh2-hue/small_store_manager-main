import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/local_id.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/sync_status_banner.dart';
import '../application/expense_providers.dart';
import '../data/expense_repository.dart';
import '../domain/expense.dart';

/// Expense history with a per-category breakdown.
class ExpenseListScreen extends ConsumerWidget {
  const ExpenseListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expenses = ref.watch(expensesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('المصروفات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => const _ExpenseFormSheet(),
        ),
        icon: const Icon(Icons.add),
        label: const Text('مصروف جديد'),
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
          Expanded(
            child: expenses.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) => ErrorState(
                message: '$error',
                onRetry: () => ref.invalidate(expensesProvider),
              ),
              data: (List<Expense> items) {
          if (items.isEmpty) {
            return const EmptyState(
              message: 'لا توجد مصروفات',
              icon: Icons.receipt_outlined,
            );
          }
          final total = ExpenseRepository.total(
            items.map((Expense e) => e.amount),
          );
          final byCategory = ExpenseRepository.totalsByCategory(items);

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.screenPadding,
              8,
              AppTheme.screenPadding,
              96,
            ),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'إجمالي المصروفات',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        MoneyFormatter.format(total.units),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('حسب التصنيف', style: Theme.of(context).textTheme.titleMedium),
              for (final entry in byCategory.entries)
                Card(
                  child: ListTile(
                    title: Text(entry.key.arabicLabel),
                    trailing: Text(
                      MoneyFormatter.format(entry.value.units),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text('الحركات الأخيرة', style: Theme.of(context).textTheme.titleMedium),
              for (final expense in items)
                Card(
                  child: ListTile(
                    title: Text(
                      expense.description ?? expense.category.arabicLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${expense.category.arabicLabel} · '
                      '${expense.createdAt.year}/${expense.createdAt.month.toString().padLeft(2, '0')}/'
                      '${expense.createdAt.day.toString().padLeft(2, '0')}',
                    ),
                    trailing: Text(
                      MoneyFormatter.format(expense.amount.units),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
            ],
          );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Create form for an expense, shown as a bottom sheet.
class _ExpenseFormSheet extends ConsumerStatefulWidget {
  const _ExpenseFormSheet();

  @override
  ConsumerState<_ExpenseFormSheet> createState() => _ExpenseFormSheetState();
}

class _ExpenseFormSheetState extends ConsumerState<_ExpenseFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();
  ExpenseCategory _category = ExpenseCategory.other;
  bool _saving = false;

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      await ref
          .read(expenseRepositoryProvider)
          .save(
            Expense(
              id: newLocalId('expense'),
              amount: Money(int.parse(_amountController.text.trim())),
              category: _category,
              description: _descriptionController.text.trim().isEmpty
                  ? null
                  : _descriptionController.text.trim(),
              createdAt: now,
            ),
          );
      ref.read(expenseRevisionProvider.notifier).bump();
      ref.invalidate(expensesProvider);
      ref.invalidate(expensesOnDayProvider);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error, stackTrace) {
      debugPrint('Could not save expense: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر حفظ المصروف. بياناتك ما زالت موجودة.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppTheme.screenPadding,
          AppTheme.screenPadding,
          AppTheme.screenPadding,
          AppTheme.screenPadding + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مصروف جديد',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              decoration: const InputDecoration(
                labelText: 'المبلغ',
                suffixText: 'ر.ي',
              ),
              validator: (String? value) {
                final amount = Money.tryParse(value ?? '');
                if (amount == null) return 'أدخل مبلغاً صحيحاً';
                if (amount.isNegative) return 'المبلغ لا يمكن أن يكون سالباً';
                if (amount.isZero) return 'أدخل مبلغاً أكبر من صفر';
                return null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ExpenseCategory>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'التصنيف'),
              items: [
                for (final category in ExpenseCategory.values)
                  DropdownMenuItem<ExpenseCategory>(
                    value: category,
                    child: Text(category.arabicLabel),
                  ),
              ],
              onChanged: (ExpenseCategory? value) =>
                  setState(() => _category = value ?? ExpenseCategory.other),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _descriptionController,
              decoration: const InputDecoration(labelText: 'الوصف'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
