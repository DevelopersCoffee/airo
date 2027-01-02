import 'package:core_native/core_native.dart';
import 'package:core_orchestration_storage/core_orchestration_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTransport implements AiroSyncTransport {
  _FakeTransport(this.envelopes);

  final List<AiroSyncEnvelope> envelopes;

  @override
  AiroSyncTransportKind get kind => AiroSyncTransportKind.cloud;

  @override
  AiroSyncTransportSecurity get security => const AiroSyncTransportSecurity(
        encrypted: true,
        compressed: true,
        pairedIdentityRef: 'peer-node-1',
      );

  @override
  Future<List<AiroSyncEnvelope>> pull() async => envelopes;

  @override
  Future<void> push(AiroSyncEnvelope envelope) async {}
}

void main() {
  final baseTime = DateTime.utc(2026, 7, 27, 12);
  const comparator = AiroNativeSyncClockComparator(
    engine: DartAiroNativeEngine(),
  );
  const resolver = AiroSyncConflictResolver(comparator: comparator);

  AiroSyncVectorClock clock(Map<String, int> values) =>
      AiroSyncVectorClock(values);

  AiroSyncField field(
    Object? value,
    Map<String, int> counters, {
    String origin = 'phone',
  }) {
    return AiroSyncField(
      value: value,
      clock: clock(counters),
      updatedAt: baseTime,
      originNodeId: origin,
    );
  }

  AiroSyncEntity entity({
    required String uuid,
    required Map<String, AiroSyncField> fields,
    Map<String, int> counters = const {'base': 1},
    DateTime? deletedAt,
    AiroSyncVectorClock? deletionClock,
  }) {
    return AiroSyncEntity(
      uuid: uuid,
      type: AiroSyncEntityType.favorite,
      version: 1,
      clock: clock(counters),
      fields: fields,
      updatedAt: baseTime,
      deletedAt: deletedAt,
      deletionClock: deletionClock,
    );
  }

  group('AiroMaterializedView', () {
    test('maintains in-memory collection reactively from deltas', () {
      final view = AiroMaterializedView<AiroSyncEntity>(
        idExtractor: (e) => e.uuid,
      );

      final e1 = entity(
        uuid: 'e1',
        fields: {'name': field('Channel 1', const {'base': 1})},
      );
      final e2 = entity(
        uuid: 'e2',
        fields: {'name': field('Channel 2', const {'base': 1})},
      );

      // Add deltas
      view.apply([
        AiroDeltaAdd(id: e1.uuid, data: e1),
        AiroDeltaAdd(id: e2.uuid, data: e2),
      ]);
      expect(view.length, 2);
      expect(view.get('e1'), e1);
      expect(view.get('e2'), e2);

      // Update delta
      final e1Updated = entity(
        uuid: 'e1',
        fields: {'name': field('Channel 1 HD', const {'base': 2})},
      );
      view.apply([
        AiroDeltaUpdate(id: 'e1', data: e1Updated, changedFields: const {'name'}),
      ]);
      expect(view.length, 2);
      expect(view.get('e1'), e1Updated);

      // Delete delta
      view.apply([
        const AiroDeltaDelete(id: 'e2'),
      ]);
      expect(view.length, 1);
      expect(view.get('e2'), isNull);
      expect(view.contains('e1'), isTrue);
    });
  });

  group('AiroSyncEngine deltaStream', () {
    test('emits Add, Update, and Delete deltas as sync reconciles', () async {
      final engine = AiroSyncEngine(resolver: resolver);
      final emittedBatches = <List<AiroDeltaOp<AiroSyncEntity>>>[];

      final sub = engine.deltaStream.listen(emittedBatches.add);

      // 1. Initial sync with two new entities -> emits Add
      final e1 = entity(
        uuid: 'fav-1',
        fields: {'title': field('News 24', const {'base': 1})},
      );
      final e2 = entity(
        uuid: 'fav-2',
        fields: {'title': field('Movie Plus', const {'base': 1})},
      );

      final transport1 = _FakeTransport([
        AiroSyncEnvelope(
          envelopeId: 'env-1',
          entity: e1,
          createdAt: baseTime,
        ),
        AiroSyncEnvelope(
          envelopeId: 'env-2',
          entity: e2,
          createdAt: baseTime,
        ),
      ]);

      await engine.synchronize(transport1);
      await Future<void>.delayed(Duration.zero);
      expect(emittedBatches.length, 1);
      expect(emittedBatches[0].length, 2);
      expect(emittedBatches[0][0], isA<AiroDeltaAdd<AiroSyncEntity>>());
      expect(emittedBatches[0][1], isA<AiroDeltaAdd<AiroSyncEntity>>());

      // 2. Second sync updating fav-1 in place -> emits Update
      final e1Updated = entity(
        uuid: 'fav-1',
        counters: const {'base': 1, 'phone': 1},
        fields: {'title': field('News 24 Live', const {'base': 1, 'phone': 1})},
      );

      final transport2 = _FakeTransport([
        AiroSyncEnvelope(
          envelopeId: 'env-3',
          entity: e1Updated,
          createdAt: baseTime,
        ),
      ]);

      await engine.synchronize(transport2);
      await Future<void>.delayed(Duration.zero);
      expect(emittedBatches.length, 2);
      expect(emittedBatches[1].length, 1);
      final updateOp = emittedBatches[1][0] as AiroDeltaUpdate<AiroSyncEntity>;
      expect(updateOp.id, 'fav-1');
      expect(updateOp.changedFields, contains('title'));

      // 3. Third sync deleting fav-2 -> emits Delete
      final e2Deleted = entity(
        uuid: 'fav-2',
        counters: const {'base': 2},
        fields: {'title': field('Movie Plus', const {'base': 1})},
        deletedAt: baseTime.add(const Duration(seconds: 10)),
        deletionClock: clock(const {'base': 2}),
      );

      final transport3 = _FakeTransport([
        AiroSyncEnvelope(
          envelopeId: 'env-4',
          entity: e2Deleted,
          createdAt: baseTime,
        ),
      ]);

      await engine.synchronize(transport3);
      await Future<void>.delayed(Duration.zero);
      expect(emittedBatches.length, 3);
      expect(emittedBatches[2].length, 1);
      expect(emittedBatches[2][0], isA<AiroDeltaDelete<AiroSyncEntity>>());
      expect(emittedBatches[2][0].id, 'fav-2');

      await sub.cancel();
      engine.dispose();
    });
  });
}
