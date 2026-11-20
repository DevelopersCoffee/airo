import 'package:equatable/equatable.dart';

/// Categories of failures that can occur during constrained LLM extraction.
enum ExtractionFailureKind {
  /// The current device tier is insufficient (e.g. tier `none`) or the
  /// Coins intelligence pro entitlement is absent.
  tierUnavailable,

  /// The necessary GGUF model is not downloaded or resident in inference memory.
  modelNotResident,

  /// The raw generation output violated the required JSON schema or GBNF grammar.
  schemaViolation,

  /// Generation exceeded the operation's time budget.
  timeout,

  /// Extraction was cancelled by caller before completing.
  cancelled,

  /// Underlying inference runtime or FFI bridge error.
  engineError,
}

/// A structured failure from [CoinsExtractionService].
///
/// Guaranteed free-text containment: [unparsedOutput] is recorded only for
/// diagnostic telemetry and is never rendered directly to the user as a
/// legitimate extraction result.
class ExtractionFailure extends Equatable {
  const ExtractionFailure({
    required this.kind,
    required this.message,
    this.unparsedOutput,
  });

  const ExtractionFailure.tierUnavailable([
    String message = 'On-device intelligence is unavailable on this device tier.',
  ]) : this(kind: ExtractionFailureKind.tierUnavailable, message: message);

  const ExtractionFailure.modelNotResident([
    String message = 'The required intelligence model is not loaded.',
  ]) : this(kind: ExtractionFailureKind.modelNotResident, message: message);

  const ExtractionFailure.schemaViolation({
    required String message,
    String? unparsedOutput,
  }) : this(
          kind: ExtractionFailureKind.schemaViolation,
          message: message,
          unparsedOutput: unparsedOutput,
        );

  const ExtractionFailure.timeout([
    String message = 'Extraction timed out before completion.',
  ]) : this(kind: ExtractionFailureKind.timeout, message: message);

  const ExtractionFailure.cancelled([
    String message = 'Extraction was cancelled.',
  ]) : this(kind: ExtractionFailureKind.cancelled, message: message);

  const ExtractionFailure.engineError(
    String message, [
    String? unparsedOutput,
  ]) : this(
          kind: ExtractionFailureKind.engineError,
          message: message,
          unparsedOutput: unparsedOutput,
        );

  final ExtractionFailureKind kind;
  final String message;

  /// Raw text emitted before validation failed, if any. Kept strictly for
  /// diagnostic logging, never for UI rendering.
  final String? unparsedOutput;

  @override
  List<Object?> get props => [kind, message, unparsedOutput];
}
