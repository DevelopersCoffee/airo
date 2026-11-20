import 'dart:convert';
import 'dart:io';
import 'package:core_data/core_data.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Gemini API Service for cloud-based AI processing.
///
/// Securely resolves and stores API keys via [SecureStore] (Keystore/Keychain),
/// with fallback to compile-time defines for local development.
///
/// Target: Gemini Nano on-device with cloud fallback for complex tasks.
class GeminiApiService {
  GeminiApiService({SecureStore? secureStore, Dio? dio})
      : _secureStore = secureStore ?? SecureStoreFactory.createSecure(),
        _dio = dio ?? Dio();

  static const String _baseUrl =
      'https://generativelanguage.googleapis.com/v1beta';

  SecureStore _secureStore;
  final Dio _dio;
  String? _apiKey;

  @visibleForTesting
  set secureStore(SecureStore store) {
    _secureStore = store;
  }

  /// Initialize with API key from secure storage, explicit argument, or compile-time define.
  ///
  /// If [apiKey] is provided and non-empty, it is persisted to secure storage.
  /// If not provided, the key is resolved from [SecureStore].
  /// If secure storage has no key, it falls back to the compile-time define `GEMINI_API_KEY`.
  Future<void> initialize({
    String? apiKey,
    bool warnIfMissing = false,
    SecureStore? secureStore,
  }) async {
    if (secureStore != null) {
      _secureStore = secureStore;
    }

    if (apiKey != null && apiKey.trim().isNotEmpty) {
      _apiKey = apiKey.trim();
      await _secureStore.write(
        key: SecureStoreKeys.geminiApiKey,
        value: _apiKey!,
      );
    } else {
      final storedKey =
          await _secureStore.read(key: SecureStoreKeys.geminiApiKey);
      if (storedKey != null && storedKey.trim().isNotEmpty) {
        _apiKey = storedKey.trim();
      } else {
        const envKey = String.fromEnvironment('GEMINI_API_KEY');
        if (envKey.isNotEmpty) {
          _apiKey = envKey;
          await _secureStore.write(
            key: SecureStoreKeys.geminiApiKey,
            value: envKey,
          );
        } else {
          _apiKey = null;
        }
      }
    }

    if (warnIfMissing && (_apiKey == null || _apiKey!.isEmpty)) {
      debugPrint(
        'Warning: GEMINI_API_KEY not set. Gemini API features disabled.',
      );
    }
  }

  bool get isAvailable => _apiKey != null && _apiKey!.isNotEmpty;

  /// Sets and persists a new API key into secure storage.
  Future<void> setApiKey(String apiKey) async {
    if (apiKey.trim().isEmpty) {
      await clearApiKey();
    } else {
      _apiKey = apiKey.trim();
      await _secureStore.write(
        key: SecureStoreKeys.geminiApiKey,
        value: _apiKey!,
      );
    }
  }

  /// Clears the API key from memory and deletes it from secure storage.
  /// Should be invoked during logout or app state reset.
  Future<void> clearApiKey() async {
    _apiKey = null;
    await _secureStore.delete(key: SecureStoreKeys.geminiApiKey);
  }

  /// Clears in-memory API key without deleting the secure storage value.
  void dispose() {
    _apiKey = null;
  }

  /// Parse receipt image using Gemini Vision API
  ///
  /// TODO: OPTIMIZATION - Use on-device ML Kit + Gemini Nano instead:
  /// 1. ML Kit for OCR (on-device, fast)
  /// 2. Gemini Nano for parsing (on-device, private)
  /// Only fall back to cloud for complex/unclear receipts
  Future<Map<String, dynamic>?> parseReceiptImage(File imageFile) async {
    if (!isAvailable) {
      debugPrint('Gemini API not available, falling back to local parsing');
      return null;
    }

    try {
      final bytes = await imageFile.readAsBytes();
      final base64Image = base64Encode(bytes);

      final response = await _dio.post(
        '$_baseUrl/models/gemini-1.5-flash:generateContent?key=$_apiKey',
        options: Options(headers: {'Content-Type': 'application/json'}),
        data: {
          'contents': [
            {
              'parts': [
                {
                  'text': '''Extract items from this receipt image.
Return ONLY valid JSON with this structure:
{
  "vendor": "store name or null",
  "items": [{"name": "item name", "price": 45.00, "quantity": 1}],
  "subtotal": 123.00,
  "tax": 10.00,
  "total": 133.00,
  "date": "2024-01-15 or null"
}
Be accurate with prices. Extract currency values as decimal numbers without currency symbols.''',
                },
                {
                  'inline_data': {
                    'mime_type': 'image/jpeg',
                    'data': base64Image,
                  },
                },
              ],
            },
          ],
        },
      );

      if (response.statusCode == 200) {
        final data = response.data;
        final text = data['candidates']?[0]?['content']?['parts']?[0]?['text'];
        if (text != null) {
          // Extract JSON from response
          final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(text);
          if (jsonMatch != null) {
            return jsonDecode(jsonMatch.group(0)!);
          }
        }
      } else {
        debugPrint(
          'Gemini API error: ${response.statusCode} - ${response.data}',
        );
      }
    } catch (e) {
      debugPrint('Gemini API exception: $e');
    }
    return null;
  }

  /// Generate text using Gemini API (for RAG, summaries, etc.)
  ///
  /// TODO: OPTIMIZATION - Use on-device Gemini Nano for:
  /// - Simple queries (< 1024 tokens)
  /// - Privacy-sensitive content
  /// - Offline scenarios
  Future<String?> generateText(String prompt) async {
    if (!isAvailable) return null;

    try {
      final response = await _dio.post(
        '$_baseUrl/models/gemini-1.5-flash:generateContent?key=$_apiKey',
        options: Options(headers: {'Content-Type': 'application/json'}),
        data: {
          'contents': [
            {
              'parts': [
                {'text': prompt},
              ],
            },
          ],
          'generationConfig': {
            'temperature': 0.3, // Lower for factual extraction
            'maxOutputTokens': 1024,
          },
        },
      );

      if (response.statusCode == 200) {
        final data = response.data;
        return data['candidates']?[0]?['content']?['parts']?[0]?['text'];
      }
    } catch (e) {
      debugPrint('Gemini generateText error: $e');
    }
    return null;
  }
}

/// Singleton instance
final geminiApiService = GeminiApiService();
