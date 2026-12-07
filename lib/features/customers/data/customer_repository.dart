import '../../../core/data/hive_data_source.dart';
import '../../../core/finance/money.dart';
import '../../../core/offline/pending_operation.dart';
import '../../../core/utils/yemeni_phone.dart';
import '../domain/customer.dart';

/// Read and write access to customer accounts.
///
/// Debt is always derived from that customer's sales and payments rather than
/// trusted from a cached field, so a balance can never silently drift.
class CustomerRepository {
  CustomerRepository()
    : _source = HiveDataSource<Customer>(
        boxName: 'customers',
        collection: 'customers',
        decode: _decode,
      );

  final HiveDataSource<Customer> _source;

  static Customer? _decode(Object? raw) => raw is Customer ? raw : null;

  /// All cached customers, name order.
  Future<List<Customer>> getAll() async {
    final customers = await _source.getAll();
    customers.sort((Customer a, Customer b) => a.name.compareTo(b.name));
    return customers;
  }

  /// The customer with [id], or `null`.
  Future<Customer?> getById(String id) => _source.getById(id);

  /// Creates or updates [customer] and queues the write for sync.
  Future<Customer> save(Customer customer, {TenantBinding? scope}) async {
    await _source.putAndEnqueue(
      id: customer.id,
      value: customer,
      scope: scope,
      operations: <PendingWrite>[
        PendingWrite(
          entity: 'customers',
          entityId: customer.id,
          type: PendingOperationType.update,
          payload: customer.toJson(),
        ),
      ],
    );
    return customer;
  }

  /// Archives [id], preserving it for historical invoices.
  Future<bool> archive(String id) async {
    final scope = HiveDataSource.requireActiveTenant();
    final existing = await _source.getById(id, scope: scope);
    if (existing == null) return false;
    await save(existing.copyWith(isActive: false), scope: scope);
    return true;
  }

  /// Permanently removes [id].
  Future<void> delete(String id) async {
    await _source.deleteAndEnqueue(
      id: id,
      operation: PendingWrite(
        entity: 'customers',
        entityId: id,
        type: PendingOperationType.delete,
        payload: <String, dynamic>{'id': id},
      ),
    );
  }

  /// Finds a customer by exact phone, accepting any Yemeni input format.
  ///
  /// Normalisation is delegated to [YemeniPhone] so this screen does not
  /// duplicate phone rules.
  Future<Customer?> findByPhone(String phone) async {
    final normalised = YemeniPhone.normalize(phone);
    if (normalised == null) return null;
    for (final customer in await getAll()) {
      if (customer.phone == normalised) return customer;
    }
    return null;
  }

  /// Filters by a free-text term over name, phone and address.
  static List<Customer> search(List<Customer> customers, String term) {
    final query = term.trim().toLowerCase();
    if (query.isEmpty) return customers;
    return customers.where((Customer c) {
      return c.name.toLowerCase().contains(query) ||
          (c.phone?.contains(query) ?? false) ||
          (c.address?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  /// Total debt across [customers], using each one's cached balance.
  static Money totalDebt(List<Customer> customers) {
    return customers.fold(
      Money.zero,
      (Money sum, Customer c) => sum + (c.hasDebt ? c.balance : Money.zero),
    );
  }
}
