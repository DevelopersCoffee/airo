import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

import 'golden/receipt_ocr_golden_fixtures.dart';

void main() {
  group('ReceiptSplitExtractor (COINS-AI-3, #1646)', () {
    late MockCoinsExtractionService mockExtractionService;
    late ReceiptSplitExtractor extractor;

    setUp(() {
      mockExtractionService = MockCoinsExtractionService();
      extractor = ReceiptSplitExtractor(
        extractionService: mockExtractionService,
      );
    });

    test('deterministic parser short-circuits clean receipt with matching sum', () async {
      const cleanReceiptOcr = '''
Blue Tokai
Flat White 260.00
Almond Croissant 210.00
Total: 470.00
''';

      final outcome = await extractor.extractReceipt(cleanReceiptOcr);

      expect(outcome.isSuccess, isTrue);
      expect(outcome.source, ReceiptExtractionSource.deterministic);
      expect(outcome.sumValidationPassed, isTrue);
      expect(outcome.receipt!.merchant, 'Blue Tokai');
      expect(outcome.receipt!.items.length, 2);
      expect(outcome.receipt!.totalAmountCents, 47000);
      expect(outcome.repromptCount, 0);
      expect(mockExtractionService.invocationCount, 0);
    });

    test('LLM structuring layer succeeds on first try when deterministic parser fails', () async {
      const messyOcr = '''
ZEPTO QUICK COMMERCE
Delivered in 8 mins
l x Amul Taaza Milk 500ml
Z58.00
lx Harvest Gold Sourdough
T95.00
Delivery Fee: 15.00
Grand Total: 168.00
''';

      mockExtractionService.injectResponse('coins.receipt_itemization.v1', {
        'merchant': 'Zepto',
        'total_amount_cents': 16800,
        'tax_cents': 1500,
        'tip_cents': 0,
        'items': [
          {'name': 'Amul Taaza Milk 500ml', 'amount_cents': 5800},
          {'name': 'Harvest Gold Sourdough', 'amount_cents': 9500},
        ],
      });

      final outcome = await extractor.extractReceipt(
        messyOcr,
        deterministicFirst: false,
      );

      expect(outcome.isSuccess, isTrue);
      expect(outcome.source, ReceiptExtractionSource.llmFirstTry);
      expect(outcome.sumValidationPassed, isTrue);
      expect(outcome.repromptCount, 0);
      expect(outcome.receipt!.items.length, 2);
      expect(outcome.receipt!.calculatedTotalCents, 16800);
      expect(outcome.receipt!.totalAmountCents, 16800);
      expect(mockExtractionService.invocationCount, 1);
    });

    test('re-prompt ladder recovers from sum-validation mismatch', () async {
      const ocr = '''
Cafe Coffee
Latte 200.00
Croissant 150.00
Tax 35.00
Total: 385.00
''';

      // First try returns hallucinated/wrong total or missing item sum: 200 + 35 != 385
      mockExtractionService
        ..injectResponse('coins.receipt_itemization.v1', {
          'merchant': 'Cafe Coffee',
          'total_amount_cents': 38500,
          'tax_cents': 3500,
          'tip_cents': 0,
          'items': [
            {'name': 'Latte', 'amount_cents': 20000},
            // Missing Croissant! Sum is 23500 != 38500
          ],
        })
        ..injectPromptResponse(
          'Validation failure',
          {
            'merchant': 'Cafe Coffee',
            'total_amount_cents': 38500,
            'tax_cents': 3500,
            'tip_cents': 0,
            'items': [
              {'name': 'Latte', 'amount_cents': 20000},
              {'name': 'Croissant', 'amount_cents': 15000},
            ],
          },
        );

      final outcome = await extractor.extractReceipt(
        ocr,
        deterministicFirst: false,
      );

      expect(outcome.isSuccess, isTrue);
      expect(outcome.source, ReceiptExtractionSource.llmAfterReprompt);
      expect(outcome.sumValidationPassed, isTrue);
      expect(outcome.repromptCount, 1);
      expect(outcome.receipt!.items.length, 2);
      expect(outcome.receipt!.calculatedTotalCents, 38500);
      expect(mockExtractionService.invocationCount, 2);
    });

    test('re-prompt ladder rejects persistent sum-validation failure (zero escapes)', () async {
      const ocr = '''
Shady Cafe
Latte 200.00
Croissant 150.00
Total: 999.00
''';

      // First response has invalid math
      mockExtractionService
        ..injectResponse('coins.receipt_itemization.v1', {
          'merchant': 'Shady Cafe',
          'total_amount_cents': 99900,
          'tax_cents': 0,
          'tip_cents': 0,
          'items': [
            {'name': 'Latte', 'amount_cents': 20000},
            {'name': 'Croissant', 'amount_cents': 15000},
          ],
        })
        ..injectPromptResponse(
          'Validation failure',
          {
            'merchant': 'Shady Cafe',
            'total_amount_cents': 99900,
            'tax_cents': 0,
            'tip_cents': 0,
            'items': [
              {'name': 'Latte', 'amount_cents': 20000},
              {'name': 'Croissant', 'amount_cents': 15000},
            ],
          },
        );

      final outcome = await extractor.extractReceipt(
        ocr,
        deterministicFirst: false,
      );

      // Must NOT escape into ledger
      expect(outcome.isSuccess, isFalse);
      expect(outcome.sumValidationPassed, isFalse);
      expect(outcome.source, ReceiptExtractionSource.fallbackManual);
      expect(outcome.repromptCount, 1);
      expect(outcome.failureReason, contains('Sum validation failed after re-prompt'));
    });

    test('evaluates fixture set (Urban Company + 10 messy photo receipts)', () async {
      var deterministicSuccessfulCount = 0;
      var llmSuccessfulCount = 0;
      var sumEscapesCount = 0;

      for (final fixture in kReceiptGoldenFixtures) {
        // Run deterministic parser alone
        const deterministicParser = DeterministicReceiptParser();
        final detResult = deterministicParser.parse(fixture.ocrText);
        final detPassed = detResult != null &&
            detResult.items.isNotEmpty &&
            detResult.isSumValid();
        if (detPassed) {
          deterministicSuccessfulCount++;
        }

        // Run with LLM structuring layer
        final fixtureService = MockCoinsExtractionService()
          ..injectResponse(
            'coins.receipt_itemization.v1',
            fixture.llmResponseJson,
          );

        final hybridExtractor = ReceiptSplitExtractor(
          extractionService: fixtureService,
          deterministicParser: deterministicParser,
        );

        final outcome = await hybridExtractor.extractReceipt(
          fixture.ocrText,
        );

        if (outcome.isSuccess && outcome.sumValidationPassed) {
          llmSuccessfulCount++;
        }

        // Check if an invalid sum escaped
        if (outcome.isSuccess && outcome.receipt != null) {
          if (!outcome.receipt!.isSumValid()) {
            sumEscapesCount++;
          }
        }
      }

      final totalFixtures = kReceiptGoldenFixtures.length;
      expect(totalFixtures, 11);

      // Deterministic parser succeeds on clean fixtures but fails on messy/table/OCR-corrupted ones
      // LLM structuring layer must achieve 100% success on all 11 fixtures
      expect(
        llmSuccessfulCount,
        equals(totalFixtures),
        reason: 'LLM structuring layer should successfully parse all 11 fixtures',
      );
      expect(
        llmSuccessfulCount,
        greaterThan(deterministicSuccessfulCount),
        reason: 'LLM structuring layer strictly improves itemization rate vs deterministic-only baseline',
      );
      expect(
        sumEscapesCount,
        equals(0),
        reason: 'Zero sum-validation escapes allowed into financial ledger',
      );
    });

    test('empty OCR input returns immediate fallback without invoking LLM', () async {
      final outcome = await extractor.extractReceipt('   \n  ');

      expect(outcome.isSuccess, isFalse);
      expect(outcome.source, ReceiptExtractionSource.fallbackManual);
      expect(outcome.receipt, isNull);
      expect(mockExtractionService.invocationCount, 0);
    });
  });
}
