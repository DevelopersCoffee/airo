import 'dart:async';
import 'dart:typed_data';

import 'package:core_protocol/core_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const codec = AiroSubscriptionCodec();

  group('AiroSubscriptionCodec', () {
    test('round-trips AiroSubscribeMessage', () {
      const msg = AiroSubscribeMessage(
        queryId: 'q-101',
        table: 'channels',
        filter: {'genre': 'News', 'country': 'US'},
        limit: 50,
      );

      final bytes = codec.encode(msg);
      final decoded = codec.decode(bytes);

      expect(decoded, equals(msg));
    });

    test('round-trips AiroUnsubscribeMessage', () {
      const msg = AiroUnsubscribeMessage(queryId: 'q-101');

      final bytes = codec.encode(msg);
      final decoded = codec.decode(bytes);

      expect(decoded, equals(msg));
    });

    test('round-trips AiroSnapshotMessage', () {
      const msg = AiroSnapshotMessage(
        queryId: 'q-101',
        rows: [
          {'id': 'c1', 'name': 'BBC News'},
          {'id': 'c2', 'name': 'CNN'},
        ],
      );

      final bytes = codec.encode(msg);
      final decoded = codec.decode(bytes);

      expect(decoded, equals(msg));
    });

    test('round-trips AiroDeltaBatchMessage with Add, Update, Delete', () {
      const msg = AiroDeltaBatchMessage(
        queryId: 'q-101',
        deltas: [
          AiroWireDelta(
            type: AiroWireDeltaType.add,
            id: 'c3',
            data: {'id': 'c3', 'name': 'Sky News'},
          ),
          AiroWireDelta(
            type: AiroWireDeltaType.update,
            id: 'c1',
            data: {'id': 'c1', 'name': 'BBC News HD'},
            changedFields: ['name'],
          ),
          AiroWireDelta(
            type: AiroWireDeltaType.delete,
            id: 'c2',
          ),
        ],
      );

      final bytes = codec.encode(msg);
      final decoded = codec.decode(bytes);

      expect(decoded, equals(msg));
    });

    test('handles invalid or corrupted payloads gracefully without throwing', () {
      expect(codec.decode(Uint8List.fromList([])), isNull);
      expect(codec.decode(Uint8List.fromList([1, 2, 3])), isNull);
      expect(
        codec.decode(Uint8List.fromList('{"type":"unknown"}'.codeUnits)),
        isNull,
      );
    });

    test('streams subscription messages over AiroWebSocketTransportEngine', () async {
      final engine = AiroWebSocketTransportEngine();
      final streamController = StreamController<dynamic>(sync: true);
      final receivedData = <dynamic>[];
      final sinkController = StreamController<dynamic>(sync: true);
      sinkController.stream.listen(receivedData.add);

      engine.bind(
        rawInputStream: streamController.stream,
        outgoingSink: sinkController.sink,
      );

      const msg = AiroDeltaBatchMessage(
        queryId: 'sub-live',
        deltas: [
          AiroWireDelta(
            type: AiroWireDeltaType.add,
            id: 'row-1',
            data: {'title': 'Breaking News'},
          ),
        ],
      );

      final encoded = codec.encode(msg);
      final sent = engine.send(encoded);
      expect(sent, isTrue);
      expect(receivedData.isNotEmpty, isTrue);

      // Simulate loopback: feed the framed outgoing chunk back into the input stream
      final incomingMessages = <AiroSubscriptionMessage>[];
      final sub = engine.incomingStream.listen((chunk) {
        final decoded = codec.decode(chunk);
        if (decoded != null) {
          incomingMessages.add(decoded);
        }
      });

      for (final chunk in receivedData) {
        streamController.add(chunk);
      }

      await Future<void>.delayed(Duration.zero);
      expect(incomingMessages, [msg]);

      await sub.cancel();
      await engine.close();
      await streamController.close();
      await sinkController.close();
    });
  });
}
