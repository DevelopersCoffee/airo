import 'package:equatable/equatable.dart';

/// Delta operations inspired by `juspay/streamgres` (src/ivm/update.rs).
///
/// Instead of transmitting full tables or invalidating queries,
/// subscriptions receive incremental deltas: Add, Update, or Delete.
sealed class AiroDeltaOp<T> extends Equatable {
  const AiroDeltaOp();

  String get id;
}

/// An entity was created or entered the subscription's query view.
class AiroDeltaAdd<T> extends AiroDeltaOp<T> {
  const AiroDeltaAdd({required this.id, required this.data});

  @override
  final String id;
  final T data;

  @override
  List<Object?> get props => [id, data];
}

/// An entity already in the subscription view was updated in place.
class AiroDeltaUpdate<T> extends AiroDeltaOp<T> {
  const AiroDeltaUpdate({
    required this.id,
    required this.data,
    this.changedFields = const {},
  });

  @override
  final String id;
  final T data;
  final Set<String> changedFields;

  @override
  List<Object?> get props => [id, data, changedFields];
}

/// An entity was deleted or fell out of the subscription's query view.
class AiroDeltaDelete<T> extends AiroDeltaOp<T> {
  const AiroDeltaDelete({required this.id});

  @override
  final String id;

  @override
  List<Object?> get props => [id];
}

/// A client-side in-memory materialized view maintained by delta streams.
///
/// Inspired by Streamgres' SingleTableIVM client frame:
/// The view applies incoming delta operations to maintain a locally consistent
/// collection with O(1) lookups and predictable iteration without scanning or disk I/O.
class AiroMaterializedView<T> {
  AiroMaterializedView({required this.idExtractor});

  final String Function(T item) idExtractor;
  final Map<String, T> _rows = {};

  int get length => _rows.length;
  bool get isEmpty => _rows.isEmpty;
  bool get isNotEmpty => _rows.isNotEmpty;

  List<T> get items => List.unmodifiable(_rows.values);

  T? get(String id) => _rows[id];
  bool contains(String id) => _rows.containsKey(id);

  /// Applies a list of delta operations to update the materialized view.
  void apply(List<AiroDeltaOp<T>> deltas) {
    for (final op in deltas) {
      switch (op) {
        case AiroDeltaAdd<T>(id: final id, data: final data):
          _rows[id] = data;
        case AiroDeltaUpdate<T>(id: final id, data: final data):
          _rows[id] = data;
        case AiroDeltaDelete<T>(id: final id):
          _rows.remove(id);
      }
    }
  }

  /// Clears the in-memory view.
  void clear() => _rows.clear();
}
