import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/finance/money.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../inventory/application/product_providers.dart';
import '../../sales/application/sale_providers.dart';
import '../application/cart_providers.dart';
import '../domain/cart.dart';
import 'receipt_screen.dart';

/// Review the cart, take payment, and complete the sale.
class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  final _paidController = TextEditingController();
  final _discountController = TextEditingController();
  bool _discountIsPercentage = false;
  bool _busy = false;

  @override
  void dispose() {
    _paidController.dispose();
    _discountController.dispose();
    super.dispose();
  }

  /// Completes the sale and shows the receipt.
  Future<void> _checkout() async {
    final cart = ref.read(cartProvider);
    setState(() => _busy = true);
    try {
      final sale = await ref.read(checkoutServiceProvider).complete(cart);
      ref.read(cartProvider.notifier).clear();
      ref.read(productRevisionProvider.notifier).bump();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => ReceiptScreen(sale: sale)),
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر إتمام البيع. بقيت السلة محفوظة؛ حاول مرة أخرى.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final theme = Theme.of(context);

    if (cart.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('السلة')),
        body: const EmptyState(
          message: 'السلة فارغة',
          icon: Icons.shopping_cart_outlined,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('السلة'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'إفراغ السلة',
            onPressed: () => ref.read(cartProvider.notifier).clear(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTheme.screenPadding,
          8,
          AppTheme.screenPadding,
          AppTheme.screenPadding,
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          for (final line in cart.lines) ...[
            Card(
              clipBehavior: Clip.antiAlias,
              child: _CartLineTile(line: line),
            ),
            const SizedBox(height: 8),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _moneyRow(theme, 'المجموع', cart.subtotal),
                  _moneyRow(theme, 'الخصم', cart.appliedDiscount),
                  const Divider(height: 20),
                  _moneyRow(theme, 'الإجمالي', cart.total, bold: true),
                  _moneyRow(theme, 'المدفوع', cart.paid, bold: cart.isCredit),
                  _moneyRow(theme, 'المتبقي', cart.remaining, bold: true),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _discountField()),
                      const SizedBox(width: 8),
                      Expanded(child: _paidField()),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            _paidController.text = '${cart.total.units}';
                            ref.read(cartProvider.notifier).payInFull();
                          },
                          child: const Text('نقدي كامل'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            _paidController.clear();
                            ref.read(cartProvider.notifier).setPaid(Money.zero);
                          },
                          child: const Text('آجل'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          padding: const EdgeInsets.all(AppTheme.screenPadding),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الإجمالي',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      MoneyFormatter.format(cart.total.units),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _checkout,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(_busy ? 'جارٍ الحفظ...' : 'إتمام البيع'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Invoice discount input; the suffix toggles amount vs percentage.
  Widget _discountField() {
    return TextField(
      controller: _discountController,
      keyboardType: TextInputType.number,
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
      ],
      decoration: InputDecoration(
        labelText: 'خصم',
        suffixIcon: IconButton(
          icon: Icon(_discountIsPercentage ? Icons.percent : Icons.money),
          onPressed: () {
            setState(() => _discountIsPercentage = !_discountIsPercentage);
            ref
                .read(cartProvider.notifier)
                .setInvoiceDiscount(
                  Money.tryParse(_discountController.text) ?? Money.zero,
                  isPercentage: _discountIsPercentage,
                );
          },
        ),
      ),
      onChanged: (String value) => ref
          .read(cartProvider.notifier)
          .setInvoiceDiscount(
            Money.tryParse(value) ?? Money.zero,
            isPercentage: _discountIsPercentage,
          ),
    );
  }

  /// Amount tendered so far.
  Widget _paidField() {
    return TextField(
      controller: _paidController,
      keyboardType: TextInputType.number,
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
      ],
      decoration: const InputDecoration(
        labelText: 'المدفوع',
        suffixText: 'ر.ي',
      ),
      onChanged: (String value) => ref
          .read(cartProvider.notifier)
          .setPaid(Money.tryParse(value) ?? Money.zero),
    );
  }

  Widget _moneyRow(
    ThemeData theme,
    String label,
    Money value, {
    bool bold = false,
  }) {
    final style = bold
        ? theme.textTheme.titleMedium
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(MoneyFormatter.format(value.units), style: style),
        ],
      ),
    );
  }
}

/// A single cart line with quantity controls.
class _CartLineTile extends ConsumerWidget {
  const _CartLineTile({required this.line});

  final CartLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(cartProvider.notifier);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  line.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              IconButton(
                tooltip: 'حذف الصنف',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => notifier.removeLine(line.productId),
              ),
            ],
          ),
          Text(
            '${MoneyFormatter.format(line.unitPrice.units)} × ${line.quantity}'
            ' = ${MoneyFormatter.format(line.total.units)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'تقليل الكمية',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove, size: 18),
                onPressed: () => notifier.decrement(line.productId),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '${line.quantity}',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              IconButton.outlined(
                tooltip: 'زيادة الكمية',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add, size: 18),
                onPressed: () {
                  try {
                    notifier.increment(line.productId);
                  } on Object {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'لا يمكن تجاوز الكمية المتاحة في المخزون.',
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
