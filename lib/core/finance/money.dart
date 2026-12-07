/// An exact monetary amount, stored as an integer number of Rials.
///
/// **Why integers.** Binary floating point cannot represent most decimal
/// fractions exactly, so repeated `+`/`-` on `double` accumulates error
/// (0.1 + 0.2 == 0.30000000000000004). Every amount in this app is therefore
/// held as an `int` of whole Rials. The Yemeni Rial is also conventionally
/// traded in whole units — see `YemenConfig.currencyDecimalDigits` — so this
/// matches how money is actually handled.
///
/// Because the underlying value is an `int`, a [Money] can never be `NaN` or
/// infinite; those states are unrepresentable rather than merely avoided.
class Money implements Comparable<Money> {
  const Money(this.units);

  /// Zero Rials.
  static const Money zero = Money(0);

  /// Builds a [Money] from a whole-Rial count.
  factory Money.fromUnits(int units) => Money(units);

  /// Builds a [Money] from a possibly-fractional [value].
  ///
  /// Rounds half-away-from-zero, which is deterministic and symmetric for
  /// negative values. Used only at input boundaries (parsing user input or an
  /// API payload); internal arithmetic stays in integer units.
  factory Money.from(num value) {
    if (value.isNaN || value.isInfinite) return Money.zero;
    return Money(value.round());
  }

  /// Parses a [Money] from an API value that may be a number or a string.
  ///
  /// Returns `null` for values that cannot be interpreted, so malformed server
  /// data surfaces as a parse failure rather than a silent zero.
  static Money? tryParse(Object? value) {
    if (value is Money) return value;
    if (value is int) return Money(value);
    if (value is double || value is num) {
      if ((value as num).isNaN || value.isInfinite) return null;
      return Money(value.round());
    }
    if (value is String) {
      final cleaned = value.trim().replaceAll(',', '');
      if (cleaned.isEmpty) return null;
      final parsed = num.tryParse(cleaned);
      if (parsed == null || parsed.isNaN || parsed.isInfinite) return null;
      return Money(parsed.round());
    }
    return null;
  }

  /// The exact amount in whole Rials.
  final int units;

  /// Whether this amount is exactly zero.
  bool get isZero => units == 0;

  /// Whether this amount is greater than zero.
  bool get isPositive => units > 0;

  /// Whether this amount is less than zero.
  bool get isNegative => units < 0;

  /// The absolute value.
  Money get absolute => Money(units.abs());

  /// Sum of two amounts. Exact.
  Money operator +(Money other) => Money(units + other.units);

  /// Difference of two amounts. Exact.
  Money operator -(Money other) => Money(units - other.units);

  /// Negates the amount.
  Money operator -() => Money(-units);

  /// Scales by an integer factor, e.g. unit price times quantity.
  ///
  /// Takes an [int] deliberately: multiplying money by a fractional factor
  /// would reintroduce the rounding ambiguity this class exists to remove.
  Money operator *(int factor) => Money(units * factor);

  /// Whether both amounts are exactly equal.
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Money && other.units == units;

  /// Whether [other] is strictly greater than this amount.
  bool operator >(Money other) => units > other.units;

  /// Whether [other] is greater than or equal to this amount.
  bool operator >=(Money other) => units >= other.units;

  /// Whether [other] is strictly less than this amount.
  bool operator <(Money other) => units < other.units;

  /// Whether [other] is less than or equal to this amount.
  bool operator <=(Money other) => units <= other.units;

  @override
  int get hashCode => units.hashCode;

  @override
  int compareTo(Money other) => units.compareTo(other.units);

  /// Serialises to an integer, safe for JSON APIs.
  int toJson() => units;

  /// Converts to a `num` for display only — never for arithmetic.
  num toDisplay() => units;

  @override
  String toString() => '$units ر.ي';
}
