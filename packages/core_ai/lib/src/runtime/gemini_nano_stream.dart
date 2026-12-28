import 'dart:async';

import 'package:flutter/services.dart';

/// Runs one streaming generation on the Gemini Nano platform channels.
///
/// Emits the text generated so far each time it grows, so the last event is
/// the full reply.
///
/// The Android side answers `generateContentStream` only once generation has
/// finished, and drops chunks while nobody listens on [eventChannel]. So the
/// listener is attached before generation starts, and the method call is never
/// awaited ahead of the chunks.
///
/// [idleTimeout] bounds the silence between chunks, not the whole reply: a long
/// answer that keeps producing text is allowed to finish.
Stream<String> streamGeminiNanoContent({
  required MethodChannel methodChannel,
  required EventChannel eventChannel,
  required String prompt,
  int? maxOutputTokens,
  required Duration idleTimeout,
}) {
  late final StreamController<String> controller;
  StreamSubscription<dynamic>? chunks;
  Timer? idleTimer;

  Future<void> finish([Object? error, StackTrace? stackTrace]) async {
    if (controller.isClosed) return;
    idleTimer?.cancel();
    if (error != null) controller.addError(error, stackTrace);
    unawaited(controller.close());
    await chunks?.cancel();
  }

  void restartIdleTimer() {
    idleTimer?.cancel();
    idleTimer = Timer(idleTimeout, () {
      unawaited(
        finish(
          TimeoutException('Gemini Nano stopped responding', idleTimeout),
          StackTrace.current,
        ),
      );
    });
  }

  controller = StreamController<String>(
    onListen: () {
      restartIdleTimer();
      chunks = eventChannel.receiveBroadcastStream().listen(
        (chunk) {
          if (controller.isClosed) return;
          restartIdleTimer();
          if (chunk is String) controller.add(chunk);
        },
        onError: (Object error, StackTrace stackTrace) =>
            unawaited(finish(error, stackTrace)),
        onDone: () => unawaited(finish()),
      );
      // Success is signalled by the end of the event stream; only a failure to
      // generate has to be picked up from the method call itself.
      methodChannel
          .invokeMethod<void>('generateContentStream', {
            'prompt': prompt,
            'maxOutputTokens': ?maxOutputTokens,
          })
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stackTrace) =>
                finish(error, stackTrace),
          );
    },
    onCancel: () async {
      idleTimer?.cancel();
      await chunks?.cancel();
    },
  );
  return controller.stream;
}
