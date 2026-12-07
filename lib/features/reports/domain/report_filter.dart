import '../../purchases/domain/purchase.dart';
import '../../payments/domain/payment.dart';
import '../../sales/domain/sale.dart';

/// A predefined reporting window.
///
/// Each preset resolves to a concrete inclusive `[start, end]` day range
/// relative to a reference "today", so the UI never recomputes boundaries.
enum ReportPeriod {
  today,
  yesterday,
  last7Days,
  last30Days,
  thisMonth,
  lastMonth,
  custom;

  /// Stable value persisted in a bottom sheet's transient state.
  String get storageValue => name;

  /// Parses a stored value, defaulting to [today] for unknown input.
  static ReportPeriod fromStorage(Object? value) =>
      ReportPeriod.values.firstWhere(
        (ReportPeriod p) => p.name == value,
        orElse: () => ReportPeriod.today,
      );
}

/// Which payment state an invoice must be in to be included.
///
/// Derived from an invoice's own `paid`/`remaining`; not a stored field.
enum PaymentState {
  paid,
  partial,
  unpaid;

  String get storageValue => name;

  static PaymentState fromStorage(Object? value) =>
      PaymentState.values.firstWhere(
        (PaymentState s) => s.name == value,
        orElse: () => PaymentState.paid,
      );
}

/// The kind of records a report focuses on.
enum ReportType {
  overview,
  sales,
  purchases,
  expenses,
  profit,
  inventory,
  customerDebt,
  supplierBalance;

  String get storageValue => name;

  static ReportType fromStorage(Object? value) => ReportType.values.firstWhere(
    (ReportType t) => t.name == value,
    orElse: () => ReportType.overview,
  );
}

/// The complete, immutable set of criteria a report is built from.
///
/// Filters combine with logical AND: a record must satisfy every active filter
/// to appear in results, exports, and printed documents. Empty fields mean "no
/// constraint", so [isActive] is false only when nothing is set beyond the
/// default period.
class ReportFilter {
  const ReportFilter({
    this.period = ReportPeriod.today,
    this.startDate,
    this.endDate,
    this.type = ReportType.overview,
    this.saleStatus,
    this.purchaseStatus,
    this.paymentState,
    this.customerId,
    this.supplierId,
    this.productId,
    this.categoryId,
  });

  /// The default filter: today, whole-business overview.
  static const ReportFilter defaults = ReportFilter();

  /// Predefined or custom window selector.
  final ReportPeriod period;

  /// Whether a custom range is present.
  bool get hasCustomRange =>
      period == ReportPeriod.custom && startDate != null && endDate != null;

  /// Whether a custom range is invalid (end before start).
  bool get hasInvalidCustomRange {
    if (period != ReportPeriod.custom) return false;
    if (startDate == null || endDate == null) return false;
    return _dayKey(endDate!).compareTo(_dayKey(startDate!)) < 0;
  }

  /// Whether any filter beyond the default period is active.
  bool get isActive =>
      period != ReportPeriod.today ||
      type != ReportType.overview ||
      saleStatus != null ||
      purchaseStatus != null ||
      paymentState != null ||
      customerId != null ||
      supplierId != null ||
      productId != null ||
      categoryId != null;

  /// Resolves the effective inclusive `[start, end]` day range for [now].
  ({DateTime start, DateTime end}) resolveRange(DateTime now) {
    final today = _startOfDay(now);
    switch (period) {
      case ReportPeriod.today:
        return (start: today, end: _endOfDay(today));
      case ReportPeriod.yesterday:
        final y = today.subtract(const Duration(days: 1));
        return (start: y, end: _endOfDay(y));
      case ReportPeriod.last7Days:
        final start = today.subtract(const Duration(days: 6));
        return (start: start, end: _endOfDay(today));
      case ReportPeriod.last30Days:
        final start = today.subtract(const Duration(days: 29));
        return (start: start, end: _endOfDay(today));
      case ReportPeriod.thisMonth:
        final start = DateTime(now.year, now.month);
        final end = DateTime(now.year, now.month + 1, 0);
        return (start: start, end: _endOfDay(end));
      case ReportPeriod.lastMonth:
        final start = DateTime(now.year, now.month - 1);
        final end = DateTime(now.year, now.month, 0);
        return (start: start, end: _endOfDay(end));
      case ReportPeriod.custom:
        final start = startDate != null ? _startOfDay(startDate!) : today;
        final end = endDate != null ? _endOfDay(endDate!) : _endOfDay(today);
        return (start: start, end: end);
    }
  }

  /// Whether [when] falls inside the resolved range for [now] (inclusive).
  bool includesDate(DateTime when, DateTime now) {
    final range = resolveRange(now);
    final key = _dayKey(when);
    return key.compareTo(_dayKey(range.start)) >= 0 &&
        key.compareTo(_dayKey(range.end)) <= 0;
  }

  /// Whether [sale] passes every active filter.
  bool matchesSale(
    Sale sale,
    DateTime now, {
    Map<String, String?> categoryByProductId = const <String, String?>{},
    Iterable<Payment> payments = const <Payment>[],
  }) {
    if (!includesDate(sale.createdAt, now)) return false;
    return matchesSaleCriteria(
      sale,
      categoryByProductId: categoryByProductId,
      payments: payments,
    );
  }

  /// Applies sale facets without checking invoice creation date. This is used
  /// for payments and returns dated independently from the original invoice.
  bool matchesSaleCriteria(
    Sale sale, {
    Map<String, String?> categoryByProductId = const <String, String?>{},
    Iterable<Payment> payments = const <Payment>[],
  }) {
    if (saleStatus != null && sale.status != saleStatus) return false;
    if (paymentState != null &&
        _paymentStateOf(sale, payments) != paymentState) {
      return false;
    }
    if (customerId != null && sale.customerId != customerId) return false;
    if (!_matchesItems(
      sale.items.map((item) => item.productId),
      categoryByProductId,
    )) {
      return false;
    }
    return true;
  }

  /// Whether [purchase] passes every active filter.
  bool matchesPurchase(
    Purchase purchase,
    DateTime now, {
    Map<String, String?> categoryByProductId = const <String, String?>{},
    Iterable<Payment> payments = const <Payment>[],
  }) {
    if (!includesDate(purchase.createdAt, now)) return false;
    return matchesPurchaseCriteria(
      purchase,
      categoryByProductId: categoryByProductId,
      payments: payments,
    );
  }

  /// Applies purchase facets without checking the original invoice date.
  bool matchesPurchaseCriteria(
    Purchase purchase, {
    Map<String, String?> categoryByProductId = const <String, String?>{},
    Iterable<Payment> payments = const <Payment>[],
  }) {
    if (purchaseStatus != null && purchase.status != purchaseStatus) {
      return false;
    }
    if (paymentState != null &&
        _purchasePaymentState(purchase, payments) != paymentState) {
      return false;
    }
    if (supplierId != null && purchase.supplierId != supplierId) return false;
    if (!_matchesItems(
      purchase.items.map((item) => item.productId),
      categoryByProductId,
    )) {
      return false;
    }
    return true;
  }

  /// Whether a payment is relevant to this report's selected party and period.
  /// Product facets require a linked invoice so unrelated payments do not leak
  /// into an item-filtered report.
  bool matchesPayment(
    Payment payment,
    DateTime now, {
    Map<String, String?> categoryByProductId = const <String, String?>{},
    Map<String, Sale> salesById = const <String, Sale>{},
    Map<String, Purchase> purchasesById = const <String, Purchase>{},
    Iterable<Payment> payments = const <Payment>[],
  }) {
    if (!includesDate(payment.createdAt, now)) return false;
    if (payment.partyType == PaymentPartyType.customer) {
      if (customerId != null && payment.partyId != customerId) return false;
      if (saleStatus != null ||
          paymentState != null ||
          productId != null ||
          categoryId != null) {
        final sale = payment.saleId == null ? null : salesById[payment.saleId];
        if (sale == null ||
            !matchesSaleCriteria(
              sale,
              categoryByProductId: categoryByProductId,
              payments: payments,
            )) {
          return false;
        }
      }
    } else {
      if (supplierId != null && payment.partyId != supplierId) return false;
      if (purchaseStatus != null ||
          paymentState != null ||
          productId != null ||
          categoryId != null) {
        final purchase = payment.purchaseId == null
            ? null
            : purchasesById[payment.purchaseId];
        if (purchase == null ||
            !matchesPurchaseCriteria(
              purchase,
              categoryByProductId: categoryByProductId,
              payments: payments,
            )) {
          return false;
        }
      }
    }
    return true;
  }

  /// Matches a return by its own date, invoice party/status, and returned item.
  bool matchesSaleReturn(
    Sale sale,
    Iterable<String> returnedProductIds,
    DateTime returnDate,
    DateTime now, {
    Map<String, String?> categoryByProductId = const <String, String?>{},
    Iterable<Payment> payments = const <Payment>[],
  }) {
    if (!includesDate(returnDate, now)) return false;
    if (saleStatus != null && sale.status != saleStatus) return false;
    if (paymentState != null &&
        _paymentStateOf(sale, payments) != paymentState) {
      return false;
    }
    if (customerId != null && sale.customerId != customerId) return false;
    if (productId == null && categoryId == null) return true;
    return returnedProductIds.any((id) {
      if (productId != null && id != productId) return false;
      if (categoryId != null && categoryByProductId[id] != categoryId) {
        return false;
      }
      return true;
    });
  }

  /// Applies the filter to a list of sales.
  List<Sale> applyToSales(
    List<Sale> sales,
    DateTime now, {
    Map<String, String?> categoryByProductId = const <String, String?>{},
  }) => sales
      .where(
        (Sale s) =>
            matchesSale(s, now, categoryByProductId: categoryByProductId),
      )
      .toList();

  /// Applies the filter to a list of purchases.
  List<Purchase> applyToPurchases(
    List<Purchase> purchases,
    DateTime now, {
    Map<String, String?> categoryByProductId = const <String, String?>{},
  }) => purchases
      .where(
        (Purchase p) =>
            matchesPurchase(p, now, categoryByProductId: categoryByProductId),
      )
      .toList();

  bool _matchesItems(
    Iterable<String> productIds,
    Map<String, String?> categoryByProductId,
  ) {
    if (productId == null && categoryId == null) return true;
    return productIds.any((id) {
      if (productId != null && id != productId) return false;
      if (categoryId != null && categoryByProductId[id] != categoryId) {
        return false;
      }
      return true;
    });
  }

  /// Inclusive start day for a [ReportPeriod.custom] range. Time-of-day is
  /// ignored; only the calendar day matters.
  final DateTime? startDate;

  /// Inclusive end day.
  final DateTime? endDate;

  /// Which slice of the business the report emphasises.
  final ReportType type;

  /// Restrict sales to one lifecycle state, or `null` for all.
  final SaleStatus? saleStatus;

  /// Restrict purchases to one lifecycle state, or `null` for all.
  final PurchaseStatus? purchaseStatus;

  /// Restrict to invoices in a given payment state, or `null` for all.
  final PaymentState? paymentState;

  /// Restrict sales / customer debt to one customer, or `null` for all.
  final String? customerId;

  /// Restrict purchases / supplier balance to one supplier, or `null` for all.
  final String? supplierId;

  /// Restrict item-level reports to one product, or `null` for all.
  final String? productId;

  /// Restrict item-level reports to one category, or `null` for all.
  final String? categoryId;

  /// A copy with the given fields replaced.
  ReportFilter copyWith({
    ReportPeriod? period,
    DateTime? startDate,
    DateTime? endDate,
    ReportType? type,
    SaleStatus? saleStatus,
    PurchaseStatus? purchaseStatus,
    PaymentState? paymentState,
    String? customerId,
    String? supplierId,
    String? productId,
    String? categoryId,
    bool clearStartDate = false,
    bool clearEndDate = false,
    bool clearSaleStatus = false,
    bool clearPurchaseStatus = false,
    bool clearPaymentState = false,
    bool clearCustomer = false,
    bool clearSupplier = false,
    bool clearProduct = false,
    bool clearCategory = false,
  }) {
    return ReportFilter(
      period: period ?? this.period,
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      type: type ?? this.type,
      saleStatus: clearSaleStatus ? null : (saleStatus ?? this.saleStatus),
      purchaseStatus: clearPurchaseStatus
          ? null
          : (purchaseStatus ?? this.purchaseStatus),
      paymentState: clearPaymentState
          ? null
          : (paymentState ?? this.paymentState),
      customerId: clearCustomer ? null : (customerId ?? this.customerId),
      supplierId: clearSupplier ? null : (supplierId ?? this.supplierId),
      productId: clearProduct ? null : (productId ?? this.productId),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReportFilter &&
          other.period == period &&
          _dayEq(other.startDate, startDate) &&
          _dayEq(other.endDate, endDate) &&
          other.type == type &&
          other.saleStatus == saleStatus &&
          other.purchaseStatus == purchaseStatus &&
          other.paymentState == paymentState &&
          other.customerId == customerId &&
          other.supplierId == supplierId &&
          other.productId == productId &&
          other.categoryId == categoryId;

  @override
  int get hashCode => Object.hash(
    period,
    startDate,
    endDate,
    type,
    saleStatus,
    purchaseStatus,
    paymentState,
    customerId,
    supplierId,
    productId,
    categoryId,
  );

  static PaymentState _paymentStateOf(Sale sale, Iterable<Payment> payments) {
    final laterPaid = payments
        .where(
          (payment) =>
              payment.partyType == PaymentPartyType.customer &&
              payment.saleId == sale.id,
        )
        .fold(0, (sum, payment) => sum + payment.amount.units);
    final remaining = (sale.total.units - sale.paid.units - laterPaid).clamp(
      0,
      sale.total.units,
    );
    if (remaining == 0) return PaymentState.paid;
    if (sale.paid.units + laterPaid > 0) return PaymentState.partial;
    return PaymentState.unpaid;
  }

  static PaymentState _purchasePaymentState(
    Purchase purchase,
    Iterable<Payment> payments,
  ) {
    final laterPaid = payments
        .where(
          (payment) =>
              payment.partyType == PaymentPartyType.supplier &&
              payment.purchaseId == purchase.id,
        )
        .fold(0, (sum, payment) => sum + payment.amount.units);
    final remaining =
        (purchase.netTotal.units - purchase.paid.units - laterPaid).clamp(
          0,
          purchase.netTotal.units,
        );
    if (remaining == 0) return PaymentState.paid;
    if (purchase.paid.units + laterPaid > 0) return PaymentState.partial;
    return PaymentState.unpaid;
  }

  static DateTime _startOfDay(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static DateTime _endOfDay(DateTime value) =>
      DateTime(value.year, value.month, value.day, 23, 59, 59, 999);

  /// A comparable calendar-day key (ignores time-of-day).
  static DateTime _dayKey(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static bool _dayEq(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return _dayKey(a) == _dayKey(b);
  }
}
