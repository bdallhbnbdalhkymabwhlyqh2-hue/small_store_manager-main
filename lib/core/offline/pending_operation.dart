import 'dart:convert';

import 'package:hive/hive.dart';

import '../../../core/storage/hive_field_codec.dart';
import '../../../core/storage/hive_type_ids.dart';
import '../../../core/utils/json_parsing.dart';

/// What a queued operation does to a record.
enum PendingOperationType { create, update, delete }

/// A local write that has not yet reached the server.
///
/// Offline work is never dropped: each mutation is appended here with the
/// entity payload, and the sync layer replays and clears the queue once the
/// device is back online.
class PendingOperation {
  const PendingOperation({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.type,
    required this.payload,
    required this.createdAt,
    this.userId,
    this.storeId,
    this.branchId,
  });

  /// Unique identifier for this queued operation.
  final String id;

  /// Logical collection the record belongs to, e.g. `products`.
  final String entity;

  /// Identifier of the affected record.
  final String entityId;

  /// Whether this creates, updates or deletes the record.
  final PendingOperationType type;

  /// The record as a JSON map, retained so a replay needs no re-read.
  final Map<String, dynamic> payload;

  /// When the operation was queued locally.
  final DateTime createdAt;

  /// Immutable identity and tenant binding captured when the operation queued.
  /// Null legacy bindings are retained locally but never replayed automatically.
  final String? userId;
  final String? storeId;
  final String? branchId;

  /// Parses an API or stored payload.
  static PendingOperation? fromJson(Map<String, dynamic> json) {
    final id = asNonEmptyString(json['id']);
    final entity = asNonEmptyString(json['entity']);
    final entityId = asNonEmptyString(json['entityId']);
    if (id == null || entity == null || entityId == null) return null;

    final rawType = asInt(json['type'], fallback: 0);
    final type = rawType >= 0 && rawType < PendingOperationType.values.length
        ? PendingOperationType.values[rawType]
        : PendingOperationType.update;

    return PendingOperation(
      id: id,
      entity: entity,
      entityId: entityId,
      type: type,
      payload:
          (json['payload'] as Map?)?.cast<String, dynamic>() ??
          <String, dynamic>{},
      createdAt: asDateTimeOrNull(json['createdAt']) ?? DateTime.now(),
      userId: asNonEmptyString(json['userId']),
      storeId: asNonEmptyString(json['storeId']),
      branchId: asNonEmptyString(json['branchId']),
    );
  }

  /// Serialises for persistence and replay.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'entity': entity,
    'entityId': entityId,
    'type': type.index,
    'payload': payload,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'userId': userId,
    'storeId': storeId,
    'branchId': branchId,
  };

  /// Encodes the payload for a compact stored representation.
  String encodePayload() => jsonEncode(payload);
}

/// Hive adapter for [PendingOperation].
class PendingOperationAdapter extends TypeAdapter<PendingOperation> {
  @override
  int get typeId => HiveTypeIds.pendingOperation;

  @override
  PendingOperation read(BinaryReader reader) {
    final fields = HiveFieldReader(reader);
    final rawPayload = fields.string(4);
    Map<String, dynamic> payload;
    try {
      payload = (jsonDecode(rawPayload) as Map).cast<String, dynamic>();
    } on Object {
      payload = <String, dynamic>{};
    }

    final rawType = fields.integer(3);
    final type = rawType >= 0 && rawType < PendingOperationType.values.length
        ? PendingOperationType.values[rawType]
        : PendingOperationType.update;

    return PendingOperation(
      id: fields.string(0),
      entity: fields.string(1),
      entityId: fields.string(2),
      type: type,
      payload: payload,
      createdAt: fields.dateTime(5),
      userId: fields.stringOrNull(6),
      storeId: fields.stringOrNull(7),
      branchId: fields.stringOrNull(8),
    );
  }

  @override
  void write(BinaryWriter writer, PendingOperation obj) {
    final fields = HiveFieldWriter(writer, 9);
    fields
      ..string(0, obj.id)
      ..string(1, obj.entity)
      ..string(2, obj.entityId)
      ..integer(3, obj.type.index)
      ..string(4, obj.encodePayload())
      ..dateTime(5, obj.createdAt)
      ..stringOrNull(6, obj.userId)
      ..stringOrNull(7, obj.storeId)
      ..stringOrNull(8, obj.branchId);
  }
}
