import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/report_filter.dart';

/// Holds the currently-applied report filter (transient, not persisted).
class ReportFilterNotifier extends Notifier<ReportFilter> {
  @override
  ReportFilter build() => ReportFilter.defaults;

  /// Replaces the whole filter at once (from the filter sheet's "apply").
  void set(ReportFilter value) => state = value;

  /// Patches one facet.
  void update(ReportFilter Function(ReportFilter current) change) =>
      state = change(state);

  /// Clears all facets back to the default period.
  void reset() => state = ReportFilter.defaults;
}

/// Provider exposing the active report filter.
final reportFilterProvider =
    NotifierProvider<ReportFilterNotifier, ReportFilter>(
      ReportFilterNotifier.new,
    );
