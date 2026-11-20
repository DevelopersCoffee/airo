import 'package:core_ai/core_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppleFoundationClient', () {
    test('reports 0 bytes footprint for zero-download system model', () {
      expect(AppleFoundationClient.modelSizeBytes, 0);
    });

    test('feature detection honors custom availability probe', () async {
      final availableClient = AppleFoundationClient(
        availabilityChecker: () async => true,
      );
      expect(await availableClient.isAvailable(), isTrue);

      final unavailableClient = AppleFoundationClient(
        availabilityChecker: () async => false,
      );
      expect(await unavailableClient.isAvailable(), isFalse);
    });

    test('generates response when available', () async {
      final client = AppleFoundationClient(
        availabilityChecker: () async => true,
      );

      final result = await client.generate('Summarize meeting');
      expect(result.isSuccess, isTrue);
      expect(result.valueOrNull?.provider, 'apple-foundation');
      expect(result.valueOrNull?.metadata?['modelName'], 'apple-foundation-system');
      expect(result.valueOrNull?.text, isNotEmpty);
    });

    test('fails gracefully when framework is unavailable', () async {
      final client = AppleFoundationClient(
        availabilityChecker: () async => false,
      );

      final result = await client.generate('Hello');
      expect(result.isFailure, isTrue);
      expect(result.failure.message, contains('unavailable'));
    });

    test('guided generation honors structured Meeting IR schema', () async {
      final client = AppleFoundationClient(
        availabilityChecker: () async => true,
      );

      const meetingIrSchema = '''
      {
        "type": "object",
        "properties": {
          "decisions": {"type": "array"},
          "actionItems": {"type": "array"},
          "metrics": {"type": "array"},
          "summary": {"type": "string"}
        },
        "required": ["decisions", "actionItems", "metrics", "summary"]
      }
      ''';

      final result = await client.generateStructured(
        prompt: 'Extract meeting IR from transcript',
        jsonSchema: meetingIrSchema,
      );

      expect(result.isSuccess, isTrue);
      final jsonMap = result.valueOrNull!;
      expect(jsonMap['decisions'], isA<List>());
      expect(jsonMap['actionItems'], isA<List>());
      expect(jsonMap['metrics'], isA<List>());
      expect(jsonMap['summary'], isA<String>());
    });

    test('generateStream streams tokens incrementally', () async {
      final client = AppleFoundationClient(
        availabilityChecker: () async => true,
      );

      final chunks = await client.generateStream('Prompt').toList();
      expect(chunks, isNotEmpty);
      expect(chunks.join(), contains('Apple Foundation Models'));
    });

    test('disposed client refuses operations', () async {
      final client = AppleFoundationClient(
        availabilityChecker: () async => true,
      );
      await client.dispose();

      expect(await client.isAvailable(), isFalse);
      final result = await client.generate('Hello');
      expect(result.isFailure, isTrue);
      expect(result.failure.message, contains('disposed'));
    });
  });

  group('LLMRouterImpl Apple Foundation Routing (#1640)', () {
    test('router prefers zero-download Apple Foundation backend when available', () async {
      final appleClient = AppleFoundationClient(
        availabilityChecker: () async => true,
      );
      final mockFallback = AppleFoundationClient(
        availabilityChecker: () async => false,
      );

      final router = LLMRouterImpl(
        appleFoundationClient: appleClient,
        mockClient: mockFallback,
        preferOnDevice: true,
      );

      final routed = await router.route(prompt: 'Meeting notes');
      expect(routed, isA<AppleFoundationClient>());
      expect(await routed.isAvailable(), isTrue);
    });

    test('router falls back to fallback client when Apple Foundation is unavailable', () async {
      final unavailableAppleClient = AppleFoundationClient(
        availabilityChecker: () async => false,
      );
      final fallbackClient = AppleFoundationClient(
        config: const LLMConfig(provider: 'mock-fallback'),
        availabilityChecker: () async => true,
      );

      final router = LLMRouterImpl(
        appleFoundationClient: unavailableAppleClient,
        mockClient: fallbackClient,
        preferOnDevice: true,
      );

      final routed = await router.route(prompt: 'Hello');
      expect(routed.config.provider, 'mock-fallback');
    });

    test('getProvider and getAvailability include Apple Foundation', () async {
      final appleClient = AppleFoundationClient(
        availabilityChecker: () async => true,
      );
      final router = LLMRouterImpl(
        appleFoundationClient: appleClient,
      );

      expect(router.getProvider(LLMProvider.appleFoundation), appleClient);
      final availability = await router.getAvailability();
      expect(availability[LLMProvider.appleFoundation], isTrue);
    });
  });
}
