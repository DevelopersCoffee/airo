import 'package:equatable/equatable.dart';

import '../services/deterministic_receipt_parser.dart';
import 'coins_extraction_schema.dart';
import 'coins_extraction_service.dart';

/// Provenance of the receipt itemization extraction.
enum ReceiptExtractionSource {
  /// Deterministic regex parser succeeded with high confidence (valid sum).
  deterministic,

  /// LLM structuring layer succeeded on the first pass and passed sum validation.
  llmFirstTry,

  /// LLM structuring layer succeeded after a corrective re-prompt.
  llmAfterReprompt,

  /// Extraction could not pass sum validation; fell back to deterministic/manual.
  fallbackManual,
}

/// The result of an itemized receipt extraction.
class ReceiptExtractionOutcome extends Equatable {
  const ReceiptExtractionOutcome({
    required this.receipt,
    required this.source,
    required this.sumValidationPassed,
    this.repromptCount = 0,
    this.failureReason,
  });

  /// The extracted receipt, or null / partial fallback if extraction failed.
  final ExtractedReceipt? receipt;

  /// Provenance source indicating which stage produced this outcome.
  final ReceiptExtractionSource source;

  /// Whether code-side sum validation: Σ(items) + tax + tip ≈ total passed.
  final bool sumValidationPassed;

  /// Number of corrective re-prompts attempted.
  final int repromptCount;

  /// Optional failure reason explaining a validation or extraction failure.
  final String? failureReason;

  /// Whether extraction is completely successful with a validated sum.
  bool get isSuccess => receipt != null && sumValidationPassed;

  @override
  List<Object?> get props => [
        receipt,
        source,
        sumValidationPassed,
        repromptCount,
        failureReason,
      ];
}

/// Receipt structuring layer over the OCR pipeline (COINS-AI-3, #1646).
///
/// Implements the tiered ladder:
/// 1. Fast, offline deterministic regex parsing (first-pass filter).
/// 2. If deterministic parsing fails or yields low confidence (sum mismatch, 0 items),
///    engages the grammar-constrained LLM layer behind [CoinsExtractionService].
/// 3. Code-side sum validation: Σ(items) + tax + tip ≈ total (tolerance).
/// 4. On mismatch: triggers one corrective re-prompt.
/// 5. If still invalid: falls back to manual entry or deterministic fallback,
///    guaranteeing ZERO sum-validation escapes into the financial ledger.
class ReceiptSplitExtractor {
  ReceiptSplitExtractor({
    required CoinsExtractionService extractionService,
    DeterministicReceiptParser? deterministicParser,
  })  : _extractionService = extractionService,
        _deterministicParser =
            deterministicParser ?? const DeterministicReceiptParser();

  final CoinsExtractionService _extractionService;
  final DeterministicReceiptParser _deterministicParser;

  /// Extracts structured receipt line items, tax, tip, and total from OCR text.
  Future<ReceiptExtractionOutcome> extractReceipt(
    String ocrText, {
    bool deterministicFirst = true,
    int maxReprompts = 1,
    int toleranceCents = ExtractedReceipt.defaultToleranceCents,
  }) async {
    final cleanOcr = ocrText.trim();
    if (cleanOcr.isEmpty) {
      return const ReceiptExtractionOutcome(
        receipt: null,
        source: ReceiptExtractionSource.fallbackManual,
        sumValidationPassed: false,
        failureReason: 'OCR text is empty',
      );
    }

    // Step 1: Deterministic parser remains first-pass (cheaper & preserves tested path)
    ExtractedReceipt? deterministicResult;
    if (deterministicFirst) {
      deterministicResult = _deterministicParser.parse(cleanOcr);
      if (deterministicResult != null &&
          deterministicResult.items.isNotEmpty &&
          deterministicResult.isSumValid(toleranceCents: toleranceCents)) {
        return ReceiptExtractionOutcome(
          receipt: deterministicResult,
          source: ReceiptExtractionSource.deterministic,
          sumValidationPassed: true,
        );
      }
    }

    // Step 2: Deterministic failed or low confidence. Engage LLM structuring layer.
    final prompt = _buildPrompt(cleanOcr);
    final firstResult = await _extractionService.extract(
      schema: CoinsExtractionSchemas.receiptItemization,
      prompt: prompt,
    );

    if (firstResult.isSuccess && firstResult.data != null) {
      final receipt = firstResult.data!;
      if (receipt.isSumValid(toleranceCents: toleranceCents)) {
        return ReceiptExtractionOutcome(
          receipt: receipt,
          source: ReceiptExtractionSource.llmFirstTry,
          sumValidationPassed: true,
        );
      }

      // Step 3: Code-side sum validation mismatch -> Trigger one corrective re-prompt
      if (maxReprompts > 0) {
        final reprompt = _buildReprompt(cleanOcr, receipt);
        final secondResult = await _extractionService.extract(
          schema: CoinsExtractionSchemas.receiptItemization,
          prompt: reprompt,
        );

        if (secondResult.isSuccess && secondResult.data != null) {
          final repromptReceipt = secondResult.data!;
          if (repromptReceipt.isSumValid(toleranceCents: toleranceCents)) {
            return ReceiptExtractionOutcome(
              receipt: repromptReceipt,
              source: ReceiptExtractionSource.llmAfterReprompt,
              sumValidationPassed: true,
              repromptCount: 1,
            );
          }

          // Step 4: Re-prompt still failed sum validation.
          // Zero sum-validation escapes: Reject LLM output and fall back!
          return ReceiptExtractionOutcome(
            receipt: deterministicResult,
            source: ReceiptExtractionSource.fallbackManual,
            sumValidationPassed: false,
            repromptCount: 1,
            failureReason:
                'Sum validation failed after re-prompt: calculated ${repromptReceipt.calculatedTotalCents} != total ${repromptReceipt.totalAmountCents}',
          );
        }
      }

      // Sum validation failed and no re-prompts remaining
      return ReceiptExtractionOutcome(
        receipt: deterministicResult,
        source: ReceiptExtractionSource.fallbackManual,
        sumValidationPassed: false,
        failureReason:
            'Sum validation failed on first attempt: calculated ${receipt.calculatedTotalCents} != total ${receipt.totalAmountCents}',
      );
    }

    // LLM extraction call failed (timeout, schema violation, model unavailable)
    return ReceiptExtractionOutcome(
      receipt: deterministicResult,
      source: ReceiptExtractionSource.fallbackManual,
      sumValidationPassed: false,
      failureReason: firstResult.failure?.message ?? 'LLM extraction failed',
    );
  }

  String _buildPrompt(String ocrText) {
    return '''

Extract the store/merchant, individual purchasable line items with amounts, tax, tip, and total from this receipt OCR text.
Amounts must be in integer cents/paise (e.g. \$45.00 or ₹45.00 is 4500).

Receipt OCR Text:
$ocrText
''';
  }

  String _buildReprompt(String ocrText, ExtractedReceipt invalidReceipt) {
    return '''

Validation failure: The sum of line items (${invalidReceipt.itemsSumCents}) + tax (${invalidReceipt.taxCents}) + tip (${invalidReceipt.tipCents}) = ${invalidReceipt.calculatedTotalCents} cents, which does not match total_amount_cents (${invalidReceipt.totalAmountCents}).
Please re-examine the receipt OCR lines carefully and ensure all line-item amounts, tax, tip, and total are strictly consistent with the receipt numbers.

Receipt OCR Text:
$ocrText
''';
  }
}
