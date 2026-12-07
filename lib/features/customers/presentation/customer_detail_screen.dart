import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../application/customer_providers.dart';
import '../domain/customer.dart';
import 'customer_form_screen.dart';
import '../../payments/domain/payment.dart';
import '../../payments/presentation/payment_list_screen.dart';

/// Customer details with a running account statement.
class CustomerDetailScreen extends ConsumerWidget {
  const CustomerDetailScreen({super.key, required this.customerId});

  /// Identifier of the customer to display.
  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(customerByIdProvider(customerId));
    final statement = ref.watch(customerTransactionsProvider(customerId));

    return Scaffold(
      appBar: AppBar(title: const Text('ملف العميل')),
      body: customer.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) =>
            ErrorState(message: '$error'),
        data: (Customer? value) {
          if (value == null) {
            return const EmptyState(message: 'العميل غير موجود');
          }
          return ListView(
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            children: [
              Text(
                value.name,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              if (value.phone != null) Text('جوال: ${value.phone}'),
              if (value.address != null) Text('العنوان: ${value.address}'),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => PaymentFormScreen(
                      initialPartyType: PaymentPartyType.customer,
                      initialPartyId: value.id,
                    ),
                  ),
                ),
                icon: const Icon(Icons.call_received_outlined),
                label: const Text('تسجيل تحصيل من العميل'),
              ),
              const SizedBox(height: 16),
              statement.when(
                loading: () => const SizedBox.shrink(),
                error: (Object error, StackTrace stack) => ErrorState(
                  message: '$error',
                  onRetry: () =>
                      ref.invalidate(customerTransactionsProvider(customerId)),
                ),
                data: (List<CustomerTransaction> entries) {
                  final balance = statementBalance(entries);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Card(
                        color: balance.isPositive
                            ? Theme.of(context).colorScheme.errorContainer
                            : Theme.of(context).colorScheme.primaryContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                balance.isPositive
                                    ? 'الرصيد المستحق'
                                    : 'لا يوجد مبلغ مستحق',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                MoneyFormatter.format(balance.units),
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
                      Text(
                        'كشف الحساب',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (entries.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text('لا توجد حركات'),
                        )
                      else
                        ...entries.map(
                          (CustomerTransaction t) => ListTile(
                            title: Text(t.description),
                            subtitle: Text(
                              '${t.date.year}/${t.date.month.toString().padLeft(2, '0')}/'
                              '${t.date.day.toString().padLeft(2, '0')}',
                            ),
                            trailing: SizedBox(
                              width: 112,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    MoneyFormatter.format(t.net.units),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(
                                          color: t.net.isPositive
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.error
                                              : Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                        ),
                                  ),
                                  Text(
                                    t.net.isPositive ? 'مستحق' : 'مدفوع',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
      floatingActionButton: customer.maybeWhen(
        data: (Customer? value) => value == null
            ? null
            : FloatingActionButton.extended(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CustomerFormScreen(customer: value),
                  ),
                ),
                icon: const Icon(Icons.edit),
                label: const Text('تعديل'),
              ),
        orElse: () => null,
      ),
    );
  }
}
