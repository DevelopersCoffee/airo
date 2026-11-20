import 'dart:convert';

import 'coins_extraction_failure.dart';
import 'coins_extraction_result.dart';
import 'coins_extraction_schema.dart';
import 'coins_extraction_service.dart';

/// Test double and simulator for [CoinsExtractionService].
///
/// Enables verifying schema constraint adherence, round-trip struct conversion,
/// and failure taxonomy handling without requiring native GGUF engine linkage.
class MockCoinsExtractionService implements CoinsExtractionService {
  MockCoinsExtractionService({
    this.isAvailable = true,
    this.simulateTimeout = false,
    this.simulateSchemaViolation = false,
    Map<String, dynamic>? defaultJson,
  }) : _defaultJson = defaultJson;

  @override
  bool isAvailable;

  bool simulateTimeout;
  bool simulateSchemaViolation;
  Map<String, dynamic>? _defaultJson;

  final Map<String, Map<String, dynamic>> _injectedResponses = {};
  final Map<String, Map<String, dynamic>> _injectedPromptResponses = {};
  int invocationCount = 0;

  void injectResponse(String schemaName, Map<String, dynamic> json) {
    _injectedResponses[schemaName] = json;
  }

  void injectPromptResponse(String promptSubstring, Map<String, dynamic> json) {
    _injectedPromptResponses[promptSubstring] = json;
  }

  @override
  Future<ExtractionResult<T>> extract<T>({
    required String prompt,
    required ExtractionSchema<T> schema,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    invocationCount++;
    if (!isAvailable) {
      return const ExtractionResult.failure(
        ExtractionFailure.tierUnavailable(),
      );
    }

    if (simulateTimeout) {
      return const ExtractionResult.failure(
        ExtractionFailure.timeout(),
      );
    }

    if (simulateSchemaViolation) {
      return const ExtractionResult.failure(
        ExtractionFailure.schemaViolation(
          message: 'Output violated GBNF grammar constraints.',
          unparsedOutput: '{"unclosed_string: 123',
        ),
      );
    }

    Map<String, dynamic>? rawJson;
    for (final entry in _injectedPromptResponses.entries) {
      if (prompt.contains(entry.key)) {
        rawJson = entry.value;
        break;
      }
    }
    rawJson ??= _injectedResponses[schema.name] ?? _defaultJson;
    if (rawJson == null) {
      return ExtractionResult.failure(
        ExtractionFailure.schemaViolation(
          message: 'No schema response configured for ${schema.name}',
        ),
      );
    }

    try {
      // Simulate JSON serialization round-trip to verify valid wire format
      final encoded = jsonEncode(rawJson);
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      final parsed = schema.parse(decoded);
      return ExtractionResult.success(parsed);
    } catch (e) {
      return ExtractionResult.failure(
        ExtractionFailure.schemaViolation(
          message: 'Schema parsing failed: $e',
          unparsedOutput: rawJson.toString(),
        ),
      );
    }
  }
}
