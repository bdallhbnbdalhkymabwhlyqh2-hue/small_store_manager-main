import '../../../core/data/hive_data_source.dart';
import '../../../core/offline/pending_operation.dart';
import '../domain/payment.dart';

/// Read and write access to payments received from customers or made to
/// suppliers.
class PaymentRepository {
  PaymentRepository()
    : _source = HiveDataSource<Payment>(
        boxName: 'payments',
        collection: 'payments',
        decode: _decode,
      );

  final HiveDataSource<Payment> _source;

  static Payment? _decode(Object? raw) => raw is Payment ? raw : null;

  /// All cached payments, newest first.
  Future<List<Payment>> getAll() async {
    final payments = await _source.getAll();
    payments.sort((Payment a, Payment b) => b.createdAt.compareTo(a.createdAt));
    return payments;
  }

  /// The payment with [id], or `null`.
  Future<Payment?> getById(String id) => _source.getById(id);

  /// Records [payment] and queues it for sync.
  Future<void> save(Payment payment) async {
    await _source.putAndEnqueue(
      id: payment.id,
      value: payment,
      operations: <PendingWrite>[
        PendingWrite(
          entity: 'payments',
          entityId: payment.id,
          type: PendingOperationType.update,
          payload: payment.toJson(),
        ),
      ],
    );
  }

  /// Payments received from customers.
  Future<List<Payment>> paymentsFrom(String customerId) async {
    final payments = await getAll();
    return payments
        .where(
          (Payment p) =>
              p.partyType == PaymentPartyType.customer &&
              p.partyId == customerId,
        )
        .toList();
  }

  /// Payments made to suppliers.
  Future<List<Payment>> paymentsTo(String supplierId) async {
    final payments = await getAll();
    return payments
        .where(
          (Payment p) =>
              p.partyType == PaymentPartyType.supplier &&
              p.partyId == supplierId,
        )
        .toList();
  }

  /// Removes [id].
  Future<void> delete(String id) async {
    await _source.deleteAndEnqueue(
      id: id,
      operation: PendingWrite(
        entity: 'payments',
        entityId: id,
        type: PendingOperationType.delete,
        payload: <String, dynamic>{'id': id},
      ),
    );
  }
}
