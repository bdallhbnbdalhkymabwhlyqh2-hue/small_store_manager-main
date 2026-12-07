import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/offline/sync_providers.dart';
import '../../sales/application/sales_list_providers.dart';
import '../../sales/domain/sale_return_report_entry.dart';
import 'sale_return_report_data.dart';

/// Local confirmed sale-return rows plus estimates for queued offline returns.
final saleReturnReportEntriesProvider =
    FutureProvider<List<SaleReturnReportEntry>>((ref) async {
      ref.watch(syncDataRevisionProvider);
      final scope = HiveDataSource.requireActiveTenant();
      final source = HiveDataSource<Map<String, dynamic>>(
        boxName: 'sale_return_items',
        collection: 'sale_return_items',
        decode: (raw) => raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
      final persisted = await source.getAll(scope: scope);
      final sales = await ref.watch(allSalesProvider.future);
      final queued = await HiveDataSource.pendingOperations(scope: scope);
      if (!HiveDataSource.isCurrentTenant(scope)) {
        throw StateError('تغير المتجر أو الفرع أثناء تحميل مردودات المبيعات.');
      }
      return buildSaleReturnReportEntries(
        persistedItems: persisted,
        pendingOperations: queued,
        sales: sales,
      );
    });
