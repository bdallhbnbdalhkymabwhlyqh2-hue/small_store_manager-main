import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/core/offline/pending_operation.dart';
import 'package:small_store_manager/features/reports/application/sale_return_report_data.dart';
import 'package:small_store_manager/features/reports/domain/report_series.dart';
import 'package:small_store_manager/features/reports/domain/report_summary.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';
import 'package:small_store_manager/features/sales/domain/sale_return_report_entry.dart';

void main() {
  final sale = Sale(
    id: 'sale-1',
    invoiceNumber: 'INV-1',
    customerId: 'customer-1',
    items: const [
      SaleItem(
        productId: 'product-1',
        productName: 'Item',
        quantity: 2,
        serverItemId: 7,
        unitPrice: Money(100),
        unitCost: Money(30),
      ),
    ],
    discount: const Money(20),
    createdAt: DateTime(2026, 10, 1),
  );

  test('confirmed return rows aggregate exact refund and returned cost', () {
    final entries = buildSaleReturnReportEntries(
      persistedItems: [
        {
          'sale_return_id': 'return-1',
          'sale_id': sale.id,
          'sale_item_id': 7,
          'product_id': 'product-1',
          'quantity': 1,
          'refund_amount': 90,
          'created_at': '2026-10-10T09:00:00Z',
        },
        {
          'sale_return_id': 'return-1',
          'sale_id': sale.id,
          'sale_item_id': 7,
          'product_id': 'product-1',
          'quantity': 1,
          'refund_amount': 90,
          'created_at': '2026-10-10T09:00:00Z',
        },
      ],
      pendingOperations: const [],
      sales: [sale],
    );

    expect(entries, hasLength(1));
    expect(entries.single.refundAmount, const Money(180));
    expect(entries.single.costReturned, const Money(60));
    expect(entries.single.productIds, {'product-1'});
    expect(entries.single.isPending, isFalse);
  });

  test(
    'queued return is an estimate and duplicate queued ID is suppressed',
    () {
      final pending = PendingOperation(
        id: 'operation-1',
        entity: 'sale_returns',
        entityId: 'return-pending',
        type: PendingOperationType.create,
        createdAt: DateTime(2026, 10, 10, 10),
        payload: {
          'id': 'return-pending',
          'saleId': sale.id,
          'createdAt': '2026-10-10T10:00:00Z',
          'items': [
            {'saleItemId': 7, 'quantity': 1},
          ],
        },
      );
      final entries = buildSaleReturnReportEntries(
        persistedItems: [
          {
            'sale_return_id': 'return-1',
            'sale_id': sale.id,
            'sale_item_id': 7,
            'product_id': 'product-1',
            'quantity': 1,
            'refund_amount': 90,
            'created_at': '2026-10-10T09:00:00Z',
          },
        ],
        pendingOperations: [
          pending,
          PendingOperation(
            id: 'operation-2',
            entity: 'sale_returns',
            entityId: 'return-1',
            type: PendingOperationType.create,
            createdAt: pending.createdAt,
            payload: {
              'id': 'return-1',
              'saleId': sale.id,
              'items': [
                {'saleItemId': 7, 'quantity': 1},
              ],
            },
          ),
        ],
        sales: [sale],
      );

      expect(entries, hasLength(2));
      final queued = entries.singleWhere((entry) => entry.isPending);
      expect(queued.refundAmount, const Money(90));
      expect(queued.costReturned, const Money(30));
      expect(queued.productIds, {'product-1'});
    },
  );

  test('pending estimates stay separate from confirmed net sales', () {
    final confirmed = buildSaleReturnReportEntries(
      persistedItems: [
        {
          'sale_return_id': 'return-1',
          'sale_id': sale.id,
          'sale_item_id': 7,
          'product_id': 'product-1',
          'quantity': 1,
          'refund_amount': 90,
          'created_at': '2026-10-10T09:00:00Z',
        },
      ],
      pendingOperations: const [],
      sales: [sale],
    );
    final pending = SaleReturnReportEntry(
      id: 'return-pending',
      saleId: confirmed.single.saleId,
      invoiceNumber: confirmed.single.invoiceNumber,
      createdAt: DateTime(2026, 10, 10, 10),
      refundAmount: confirmed.single.refundAmount,
      costReturned: confirmed.single.costReturned,
      isPending: true,
      productIds: confirmed.single.productIds,
    );
    final summary = ReportSummary(
      sales: [sale],
      purchases: const [],
      expenses: const [],
      lowStock: const [],
      saleReturns: [confirmed.single, pending],
    );

    expect(summary.salesRevenue, const Money(180));
    expect(summary.returnedSalesRevenue, const Money(90));
    expect(summary.pendingReturnEstimate, const Money(90));
    expect(summary.netSalesRevenue, const Money(90));
    final netByDay = ReportSeries.netSalesByDay([sale], [pending]);
    expect(netByDay.single.amount, const Money(180));
  });

  test('refund estimator safely handles invoices without line items', () {
    final emptySale = Sale(
      id: 'empty',
      invoiceNumber: 'INV-empty',
      items: const [],
      createdAt: DateTime(2026, 10, 1),
    );
    final item = sale.items.single;

    expect(
      estimateSaleReturnRefund(
        sale: emptySale,
        item: item,
        priorQuantity: 0,
        quantity: 1,
      ),
      0,
    );
  });
}
