import 'package:core_ai/core_ai.dart';
import 'package:feature_mind/src/bridges/mind_generation_bridge.dart';
import 'package:feature_mind/src/reasoning/reasoning_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppleFoundationMindGenerationBridge (#1828)', () {
    test('reports engine ready and model id without downloading assets', () {
      final bridge = AppleFoundationMindGenerationBridge();
      expect(bridge.isLoaded, isTrue);
      expect(bridge.isEngineReady, isTrue);
      expect(bridge.modelId(), 'apple-foundation-system');
      expect(bridge.stats().tokensPerSecond, greaterThan(0));
    });

    test('reasons through on-device Apple Foundation backend without raw CoT', () async {
      final fakeClient = AppleFoundationClient(
        availabilityChecker: () async => true,
        nativeSessionExecutor: (prompt, schema) async {
          return 'Plan approved: ship zero-download reasoning on iOS.';
        },
      );

      final bridge = AppleFoundationMindGenerationBridge(client: fakeClient);

      final events = await bridge.reason(
        const MindReasoningRequest(
          userQuery: 'Plan meeting schedule',
          intentKind: 'planning',
          intentComplexity: 0.8,
          maxReasoningLevel: MindReasoningLevel.standard,
        ),
      ).toList();

      expect(events, isNotEmpty);
      expect(events.first, isA<MindReasoningStarted>());
      expect(events.any((e) => e is MindReasoningAnswerDelta), isTrue);

      final completed = events.whereType<MindReasoningCompleted>().single;
      expect(completed.answer, contains('Plan approved'));
      expect(completed.reasoningSummary, contains('Apple Foundation'));
      expect(completed.toolCalls, isEmpty);
    });

    test('MindGenerationBridge.create provides valid instance', () {
      final bridge = MindGenerationBridge.create();
      expect(bridge, isNotNull);
      expect(bridge, isA<MindGenerationBridge>());
    });
  });
}
