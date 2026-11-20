import 'package:airo_app/core/auth/auth_service.dart';
import 'package:core_ai/core_ai.dart';
import 'package:core_data/core_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthService logout and credential cleanup', () {
    late InMemorySecureStore secureStore;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      secureStore = InMemorySecureStore();
      geminiApiService.secureStore = secureStore;
    });

    test('logout clears gemini API key from memory and secure storage',
        () async {
      await geminiApiService.initialize(apiKey: 'secret-gemini-key');
      expect(geminiApiService.isAvailable, isTrue);

      final authService = AuthService.instance;
      await authService.logout();

      expect(geminiApiService.isAvailable, isFalse);
      final storedKey =
          await secureStore.read(key: SecureStoreKeys.geminiApiKey);
      expect(storedKey, isNull);
    });
  });
}
