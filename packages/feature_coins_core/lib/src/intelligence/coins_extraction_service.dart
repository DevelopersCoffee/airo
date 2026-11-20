import 'dart:async';

import 'coins_extraction_result.dart';
import 'coins_extraction_schema.dart';

/// Contract for on-device LLM constrained extraction in Coins (COINS-AI-1, #1644).
///
/// Consumes the shared Mind runtime (`LlmBackend` / model manager) rather than
/// running a duplicate engine.
///
/// Invariants:
/// - Single-turn extraction calls only.
/// - Every call is constrained to an [ExtractionSchema] with strict GBNF grammar
///   enforcement by the engine sampler.
/// - Returns [ExtractionResult.success] with a typed struct or [ExtractionResult.failure];
///   free-text output is never leaked.
/// - Callers MUST handle [ExtractionResult.isFailure] with a deterministic rule-based
///   or manual fallback.
abstract interface class CoinsExtractionService {
  /// Performs a schema-constrained extraction from [prompt].
  Future<ExtractionResult<T>> extract<T>({
    required String prompt,
    required ExtractionSchema<T> schema,
    Duration timeout = const Duration(seconds: 15),
  });

  /// Whether the device hardware tier and loaded model are available for extraction.
  bool get isAvailable;
}
