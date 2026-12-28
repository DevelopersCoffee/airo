import 'dart:async';

import 'package:core_ai/core_ai.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mimics `GeminiNanoPlugin.kt`: chunks sent while nobody is listening are
/// dropped, and the method call is answered only once generation is over.
class _FakeNanoPlugin {
  _FakeNanoPlugin(this.messenger, {this.generate}) {
    messenger
      ..setMockMethodCallHandler(methodChannel, _onMethodCall)
      ..setMockMethodCallHandler(_eventControl, (call) async {
        hasListener = call.method == 'listen';
        return null;
      });
  }

  static const methodChannel = MethodChannel('com.airo.gemini_nano');
  static const _codec = StandardMethodCodec();

  /// Where an `EventChannel` sends its listen and cancel calls.
  static const _eventControl = MethodChannel('com.airo.gemini_nano/stream');

  final TestDefaultBinaryMessenger messenger;
  final Future<void> Function(_FakeNanoPlugin plugin)? generate;
  bool hasListener = false;
  Object? lastArguments;

  void chunk(String text) => _send(_codec.encodeSuccessEnvelope(text));
  void error(String message) => _send(
    _codec.encodeErrorEnvelope(code: 'GENERATION_ERROR', message: message),
  );
  void end() => _send(null);

  void _send(ByteData? event) {
    if (!hasListener) return;
    unawaited(
      messenger.handlePlatformMessage(_eventControl.name, event, (_) {}),
    );
  }

  Future<Object?> _onMethodCall(MethodCall call) async {
    if (call.method == 'generateContentStream') {
      lastArguments = call.arguments;
      await generate?.call(this);
    }
    return true;
  }

  void dispose() {
    messenger
      ..setMockMethodCallHandler(methodChannel, null)
      ..setMockMethodCallHandler(_eventControl, null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<GeminiNanoService> readyService({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final service = GeminiNanoService.forTesting(operationTimeout: timeout);
    expect(await service.initialize(), isTrue);
    return service;
  }

  _FakeNanoPlugin plugin(Future<void> Function(_FakeNanoPlugin) generate) {
    final fake = _FakeNanoPlugin(messenger, generate: generate);
    addTearDown(fake.dispose);
    return fake;
  }

  Future<void> hello(_FakeNanoPlugin fake) async {
    fake.chunk('Hel');
    await Future<void>.delayed(Duration.zero);
    fake.chunk('Hello');
    fake.end();
  }

  test('delivers every chunk sent before the method call returns', () async {
    plugin(hello);
    final service = await readyService();

    expect(await service.generateContentStreamStrict('hi').toList(), [
      'Hel',
      'Hello',
    ]);
  });

  test('asks for a reply length only when the caller sets one', () async {
    final fake = plugin(hello);
    final service = await readyService();

    await service
        .generateContentStreamStrict('hi', maxOutputTokens: 900)
        .drain<void>();
    expect(fake.lastArguments, {'prompt': 'hi', 'maxOutputTokens': 900});

    await service.generateContentStreamStrict('hi').drain<void>();
    expect(fake.lastArguments, {'prompt': 'hi'});
  });

  test('a second reply streams after the first', () async {
    plugin(hello);
    final service = await readyService();

    await service.generateContentStreamStrict('one').drain<void>();

    expect(await service.generateContentStreamStrict('two').last, 'Hello');
  });

  test('GeminiNanoClient delivers the reply', () async {
    plugin(hello);
    final client = GeminiNanoClient();
    expect(await client.initialize(skipMemoryCheck: true), isTrue);

    expect(await client.generateStream('hi').last, 'Hello');
  });

  test('surfaces a native generation error', () async {
    plugin((fake) async => fake.error('model busy'));
    final service = await readyService();

    await expectLater(
      service.generateContentStreamStrict('hi').drain<void>(),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.message,
          'message',
          'model busy',
        ),
      ),
    );
  });

  test('surfaces a method call failure with no stream event', () async {
    plugin(
      (_) async => throw PlatformException(
        code: 'NOT_INITIALIZED',
        message: 'Gemini Nano not initialized',
      ),
    );
    final service = await readyService();

    await expectLater(
      service.generateContentStreamStrict('hi').drain<void>(),
      throwsA(isA<PlatformException>()),
    );
  });

  test('ends with a timeout when the model goes silent', () async {
    plugin((fake) async => fake.chunk('Hel'));
    final service = await readyService(
      timeout: const Duration(milliseconds: 50),
    );

    final received = <String>[];
    await expectLater(
      service.generateContentStreamStrict('hi').forEach(received.add),
      throwsA(isA<TimeoutException>()),
    );
    expect(received, ['Hel']);
  });

  test('stops listening when the reply is abandoned', () async {
    final fake = plugin((fake) async => fake.chunk('Hel'));
    final service = await readyService();

    expect(await service.generateContentStreamStrict('hi').first, 'Hel');
    await Future<void>.delayed(Duration.zero);

    expect(fake.hasListener, isFalse);
  });
}
