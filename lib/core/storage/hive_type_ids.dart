/// Reserved Hive type IDs for every persisted model.
///
/// **Compatibility contract**
/// * ID `0` is permanently reserved for [AppSettings] and must never change;
///   changing it would orphan every already-persisted settings object.
/// * An ID, once assigned, is **never reassigned** to a different model.
/// * New models take the next free ID. Existing IDs are appended to, never
///   renumbered.
/// * Field IDs inside an adapter follow the same rule: they are part of the
///   on-disk format and are only ever appended.
///
/// IDs are declared here rather than inline so the allocation is reviewable in
/// one place.
class HiveTypeIds {
  const HiveTypeIds._();

  /// Settings model. **Frozen** — assigned in the first shipped release.
  static const int appSettings = 0;

  /// Product catalogue entry.
  static const int product = 1;

  /// Customer account.
  static const int customer = 2;

  /// Supplier account.
  static const int supplier = 3;

  /// Sale invoice header.
  static const int sale = 4;

  /// A single line on a sale invoice.
  static const int saleItem = 5;

  /// Purchase invoice header.
  static const int purchase = 6;

  /// A single line on a purchase invoice.
  static const int purchaseItem = 7;

  /// Operating expense.
  static const int expense = 8;

  /// Payment against a sale or purchase.
  static const int payment = 9;

  /// Product category.
  static const int category = 10;

  /// A write queued for later synchronisation to the server.
  static const int pendingOperation = 11;

  /// Highest ID currently allocated. The next model takes this plus one.
  static const int highestAllocated = 11;
}
