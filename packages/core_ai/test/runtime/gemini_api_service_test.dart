import 'package:core_ai/core_ai.dart';
import 'package:core_data/core_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GeminiApiService SecureStore integration', () {
    late InMemorySecureStore secureStore;
    late GeminiApiService service;

    setUp(() {
      secureStore = InMemorySecureStore();
      service = GeminiApiService(secureStore: secureStore);
    });

    test('initializes with explicit API key and persists to SecureStore',
        () async {
      expect(service.isAvailable, isFalse);

      await service.initialize(apiKey: 'secret-gemini-key-123');

      expect(service.isAvailable, isTrue);
      final storedKey =
          await secureStore.read(key: SecureStoreKeys.geminiApiKey);
      expect(storedKey, 'secret-gemini-key-123');
    });

    test('reads existing key from SecureStore when initialize has no key',
        () async {
      await secureStore.write(
        key: SecureStoreKeys.geminiApiKey,
        value: 'pre-existing-secure-key',
      );

      await service.initialize();

      expect(service.isAvailable, isTrue);
    });

    test('isAvailable is false when no key exists in store or env', () async {
      await service.initialize();

      expect(service.isAvailable, isFalse);
    });

    test('setApiKey updates memory and persists to SecureStore', () async {
      await service.initialize();
      expect(service.isAvailable, isFalse);

      await service.setApiKey('updated-key-456');

      expect(service.isAvailable, isTrue);
      final stored = await secureStore.read(key: SecureStoreKeys.geminiApiKey);
      expect(stored, 'updated-key-456');
    });

    test('clearApiKey removes key from memory and deletes from SecureStore',
        () async {
      await service.initialize(apiKey: 'temp-key');
      expect(service.isAvailable, isTrue);

      await service.clearApiKey();

      expect(service.isAvailable, isFalse);
      final stored = await secureStore.read(key: SecureStoreKeys.geminiApiKey);
      expect(stored, isNull);
    });

    test('setApiKey with empty string clears key from SecureStore', () async {
      await service.initialize(apiKey: 'key-to-clear');
      expect(service.isAvailable, isTrue);

      await service.setApiKey('');

      expect(service.isAvailable, isFalse);
      final stored = await secureStore.read(key: SecureStoreKeys.geminiApiKey);
      expect(stored, isNull);
    });

    test('dispose scrubs in-memory key reference', () async {
      await service.initialize(apiKey: 'session-key');
      expect(service.isAvailable, isTrue);

      service.dispose();

      expect(service.isAvailable, isFalse);
      // Secure store still holds value until explicitly cleared
      final stored = await secureStore.read(key: SecureStoreKeys.geminiApiKey);
      expect(stored, 'session-key');
    });
  });
}
