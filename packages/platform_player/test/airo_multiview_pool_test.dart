import 'package:flutter_test/flutter_test.dart';
import 'package:platform_player/platform_player.dart';

void main() {
  test('standard cap rejects a fifth session without opening it', () async {
    final opened = <_FakeSession>[];
    final pool = AiroMultiviewPool(decoderBudget: kAiroMultiviewStandardCap);

    for (var index = 0; index < 4; index++) {
      final id = 'channel-$index';
      expect(
        await pool.add(
          id: id,
          openSession: () async {
            final session = _FakeSession(id);
            opened.add(session);
            return session;
          },
        ),
        AiroMultiviewAddResult.added,
      );
    }
    var fifthFactoryCalled = false;
    expect(
      await pool.add(
        id: 'channel-4',
        openSession: () async {
          fifthFactoryCalled = true;
          return _FakeSession('channel-4');
        },
      ),
      AiroMultiviewAddResult.capacityReached,
    );

    expect(pool.capacity, kAiroMultiviewStandardCap);
    expect(pool.state.count, 4);
    expect(fifthFactoryCalled, isFalse);
    expect(opened.where((session) => session.audible), [opened.first]);
    await pool.close();
  });

  test('high tier allows up to 9 sessions and rejects the tenth', () async {
    final pool = AiroMultiviewPool(decoderBudget: 99);
    expect(pool.capacity, kAiroMultiviewHardCap);
    for (var index = 0; index < 9; index++) {
      final id = 'channel-$index';
      expect(
        await pool.add(
          id: id,
          openSession: () async => _FakeSession(id),
        ),
        AiroMultiviewAddResult.added,
      );
    }
    expect(pool.state.count, 9);
    var tenthCalled = false;
    expect(
      await pool.add(
        id: 'channel-9',
        openSession: () async {
          tenthCalled = true;
          return _FakeSession('channel-9');
        },
      ),
      AiroMultiviewAddResult.capacityReached,
    );
    expect(tenthCalled, isFalse);
    await pool.close();
  });

  test('lower decoder budget rejects excess sessions', () async {
    final pool = AiroMultiviewPool(decoderBudget: 2);
    var factoryCalls = 0;

    for (final id in ['one', 'two']) {
      expect(
        await pool.add(
          id: id,
          openSession: () async {
            factoryCalls++;
            return _FakeSession(id);
          },
        ),
        AiroMultiviewAddResult.added,
      );
    }
    expect(
      await pool.add(
        id: 'three',
        openSession: () async {
          factoryCalls++;
          return _FakeSession('three');
        },
      ),
      AiroMultiviewAddResult.capacityReached,
    );
    expect(factoryCalls, 2);
    await pool.close();
  });

  test('promote with routeAudio false keeps mixed volumes', () async {
    final sessions = <String, _FakeSession>{};
    final pool = AiroMultiviewPool(decoderBudget: 4);
    for (final id in ['one', 'two']) {
      await pool.add(
        id: id,
        openSession: () async =>
            sessions.putIfAbsent(id, () => _FakeSession(id)),
      );
    }

    await sessions['one']!.setVolume(0.7);
    await sessions['two']!.setVolume(0.7);

    await pool.promote('two', routeAudio: false);

    expect(pool.state.featuredSessionId, 'two');
    expect(sessions['one']!.volume, 0.7);
    expect(sessions['two']!.volume, 0.7);
    expect(sessions['one']!.audible, isTrue);
    expect(sessions['two']!.audible, isTrue);
    await pool.close();
  });

  test('promotion keeps exactly one session audible', () async {
    final sessions = <String, _FakeSession>{};
    final pool = AiroMultiviewPool(decoderBudget: 4);
    for (final id in ['one', 'two', 'three']) {
      await pool.add(
        id: id,
        openSession: () async =>
            sessions.putIfAbsent(id, () => _FakeSession(id)),
      );
    }

    await pool.promote('three');

    expect(pool.state.featuredSessionId, 'three');
    expect(
      sessions.values.where((session) => session.audible).single.id,
      'three',
    );
    await pool.close();
  });

  test('muteAll silences every session and clears featuredSessionId', () async {
    final sessions = <String, _FakeSession>{};
    final pool = AiroMultiviewPool(decoderBudget: 4);
    for (final id in ['one', 'two', 'three']) {
      await pool.add(
        id: id,
        openSession: () async =>
            sessions.putIfAbsent(id, () => _FakeSession(id)),
      );
    }
    expect(pool.state.featuredSessionId, isNotNull);

    await pool.muteAll();

    expect(pool.state.featuredSessionId, isNull);
    expect(sessions.values.every((session) => !session.audible), isTrue);
    await pool.close();
  });

  test('rapid focus promotions serialize to the latest audible tile', () async {
    final sessions = <String, _FakeSession>{};
    final pool = AiroMultiviewPool(decoderBudget: 4);
    for (final id in ['one', 'two', 'three']) {
      await pool.add(
        id: id,
        openSession: () async =>
            sessions.putIfAbsent(id, () => _FakeSession(id)),
      );
    }

    await Future.wait([pool.promote('two'), pool.promote('three')]);

    expect(pool.state.featuredSessionId, 'three');
    expect(
      sessions.values.where((session) => session.audible).single.id,
      'three',
    );
    await pool.close();
  });

  test('swap reorders existing sessions without reopening them', () async {
    final sessions = <String, _FakeSession>{};
    var openCalls = 0;
    final pool = AiroMultiviewPool(decoderBudget: 4);
    for (final id in ['one', 'two', 'three']) {
      await pool.add(
        id: id,
        openSession: () async {
          openCalls++;
          return sessions.putIfAbsent(id, () => _FakeSession(id));
        },
      );
    }

    pool.swap('one', 'three');

    expect(pool.state.sessions.map((session) => session.id), [
      'three',
      'two',
      'one',
    ]);
    expect(pool.state.sessions.first, same(sessions['three']));
    expect(pool.state.sessions.last, same(sessions['one']));
    expect(pool.state.featuredSessionId, 'one');
    expect(openCalls, 3);
    await pool.close();
  });

  test('removing featured promotes next and close disposes all', () async {
    final sessions = <String, _FakeSession>{};
    final pool = AiroMultiviewPool(decoderBudget: 4);
    for (final id in ['one', 'two', 'three']) {
      await pool.add(
        id: id,
        openSession: () async =>
            sessions.putIfAbsent(id, () => _FakeSession(id)),
      );
    }

    await pool.remove('one');

    expect(pool.state.featuredSessionId, 'two');
    expect(sessions['one']!.closed, isTrue);
    expect(
      sessions.values.where((session) => session.audible).single.id,
      'two',
    );

    await pool.close();
    expect(sessions.values.every((session) => session.closed), isTrue);
    expect(sessions.values.every((session) => !session.audible), isTrue);
  });

  test('open failure leaves pool unchanged', () async {
    final pool = AiroMultiviewPool(decoderBudget: 4);

    expect(
      await pool.add(
        id: 'broken',
        openSession: () async => throw StateError('decoder failed'),
      ),
      AiroMultiviewAddResult.openFailed,
    );
    expect(pool.state.count, 0);
    await pool.close();
  });
}

class _FakeSession implements AiroMultiviewSession {
  _FakeSession(this.id);

  @override
  final String id;
  bool audible = false;
  double volume = 0;
  bool closed = false;

  @override
  Future<void> setVolume(double value) async {
    volume = value;
    audible = value > 0;
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}
