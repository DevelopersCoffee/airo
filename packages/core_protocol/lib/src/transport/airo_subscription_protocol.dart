import 'dart:convert';
import 'dart:typed_data';

/// Wire delta operation types inspired by `juspay/streamgres` and Rocicorp Zero protocol.
enum AiroWireDeltaType {
  add,
  update,
  delete,
}

class AiroWireDelta {
  const AiroWireDelta({
    required this.type,
    required this.id,
    this.data,
    this.changedFields = const [],
  });

  final AiroWireDeltaType type;
  final String id;
  final Map<String, dynamic>? data;
  final List<String> changedFields;

  Map<String, dynamic> toJson() => {
        'op': type.name,
        'id': id,
        if (data != null) 'data': data,
        if (changedFields.isNotEmpty) 'changed': changedFields,
      };

  factory AiroWireDelta.fromJson(Map<String, dynamic> json) {
    final opStr = json['op'] as String?;
    final type = switch (opStr) {
      'add' => AiroWireDeltaType.add,
      'update' => AiroWireDeltaType.update,
      'delete' => AiroWireDeltaType.delete,
      _ => throw FormatException('Unknown delta operation: $opStr'),
    };
    final id = json['id'] as String;
    final data = json['data'] != null ? Map<String, dynamic>.from(json['data'] as Map) : null;
    final changed = (json['changed'] as List?)?.map((e) => e.toString()).toList() ?? const [];

    return AiroWireDelta(
      type: type,
      id: id,
      data: data,
      changedFields: changed,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiroWireDelta &&
          runtimeType == other.runtimeType &&
          type == other.type &&
          id == other.id &&
          jsonEncode(data) == jsonEncode(other.data) &&
          changedFields.length == other.changedFields.length &&
          changedFields.join(',') == other.changedFields.join(',');

  @override
  int get hashCode => Object.hash(type, id, jsonEncode(data));
}

/// Abstract wire message for subscription-native sync.
sealed class AiroSubscriptionMessage {
  const AiroSubscriptionMessage();

  String get queryId;
}

/// Client registers a subscription to a query.
class AiroSubscribeMessage extends AiroSubscriptionMessage {
  const AiroSubscribeMessage({
    required this.queryId,
    required this.table,
    this.filter = const {},
    this.limit,
  });

  @override
  final String queryId;
  final String table;
  final Map<String, dynamic> filter;
  final int? limit;

  Map<String, dynamic> toJson() => {
        'type': 'subscribe',
        'query_id': queryId,
        'table': table,
        if (filter.isNotEmpty) 'filter': filter,
        if (limit != null) 'limit': limit,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiroSubscribeMessage &&
          runtimeType == other.runtimeType &&
          queryId == other.queryId &&
          table == other.table &&
          jsonEncode(filter) == jsonEncode(other.filter) &&
          limit == other.limit;

  @override
  int get hashCode => Object.hash(queryId, table, limit);
}

/// Client unregisters an active subscription.
class AiroUnsubscribeMessage extends AiroSubscriptionMessage {
  const AiroUnsubscribeMessage({required this.queryId});

  @override
  final String queryId;

  Map<String, dynamic> toJson() => {
        'type': 'unsubscribe',
        'query_id': queryId,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiroUnsubscribeMessage &&
          runtimeType == other.runtimeType &&
          queryId == other.queryId;

  @override
  int get hashCode => queryId.hashCode;
}

/// Server responds with the initial snapshot for a subscription query.
class AiroSnapshotMessage extends AiroSubscriptionMessage {
  const AiroSnapshotMessage({
    required this.queryId,
    required this.rows,
  });

  @override
  final String queryId;
  final List<Map<String, dynamic>> rows;

  Map<String, dynamic> toJson() => {
        'type': 'snapshot',
        'query_id': queryId,
        'rows': rows,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiroSnapshotMessage &&
          runtimeType == other.runtimeType &&
          queryId == other.queryId &&
          jsonEncode(rows) == jsonEncode(other.rows);

  @override
  int get hashCode => Object.hash(queryId, rows.length);
}

/// Server pushes a batch of delta operations for a subscription query.
class AiroDeltaBatchMessage extends AiroSubscriptionMessage {
  const AiroDeltaBatchMessage({
    required this.queryId,
    required this.deltas,
  });

  @override
  final String queryId;
  final List<AiroWireDelta> deltas;

  Map<String, dynamic> toJson() => {
        'type': 'delta_batch',
        'query_id': queryId,
        'deltas': deltas.map((d) => d.toJson()).toList(),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiroDeltaBatchMessage &&
          runtimeType == other.runtimeType &&
          queryId == other.queryId &&
          deltas.length == other.deltas.length &&
          jsonEncode(deltas.map((d) => d.toJson()).toList()) ==
              jsonEncode(other.deltas.map((d) => d.toJson()).toList());

  @override
  int get hashCode => Object.hash(queryId, deltas.length);
}

/// Codec for encoding/decoding subscription wire messages over binary transports.
class AiroSubscriptionCodec {
  const AiroSubscriptionCodec();

  /// Encodes a subscription message to binary payload.
  Uint8List encode(AiroSubscriptionMessage message) {
    Map<String, dynamic> json;
    switch (message) {
      case AiroSubscribeMessage m:
        json = m.toJson();
      case AiroUnsubscribeMessage m:
        json = m.toJson();
      case AiroSnapshotMessage m:
        json = m.toJson();
      case AiroDeltaBatchMessage m:
        json = m.toJson();
    }
    final rawJson = jsonEncode(json);
    return Uint8List.fromList(utf8.encode(rawJson));
  }

  /// Decodes binary payload into a typed subscription message, or null if invalid.
  AiroSubscriptionMessage? decode(Uint8List bytes) {
    try {
      final decodedString = utf8.decode(bytes);
      final map = jsonDecode(decodedString);
      if (map is! Map<String, dynamic>) return null;

      final type = map['type'] as String?;
      final queryId = map['query_id'] as String?;
      if (queryId == null || type == null) return null;

      return switch (type) {
        'subscribe' => AiroSubscribeMessage(
            queryId: queryId,
            table: map['table'] as String? ?? '',
            filter: (map['filter'] as Map?)?.cast<String, dynamic>() ?? const {},
            limit: map['limit'] as int?,
          ),
        'unsubscribe' => AiroUnsubscribeMessage(queryId: queryId),
        'snapshot' => AiroSnapshotMessage(
            queryId: queryId,
            rows: (map['rows'] as List?)
                    ?.map((e) => (e as Map).cast<String, dynamic>())
                    .toList() ??
                const [],
          ),
        'delta_batch' => AiroDeltaBatchMessage(
            queryId: queryId,
            deltas: (map['deltas'] as List?)
                    ?.map((e) => AiroWireDelta.fromJson((e as Map).cast<String, dynamic>()))
                    .toList() ??
                const [],
          ),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }
}
