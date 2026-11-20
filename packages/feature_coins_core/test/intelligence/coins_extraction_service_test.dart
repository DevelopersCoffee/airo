import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

void main() {
  group('CoinsExtractionService contracts and schemas (COINS-AI-1)', () {
    test('billSplit schema extracts valid typed struct from wire json', () async {
      final service = MockCoinsExtractionService();
      service.injectResponse('coins.bill_split.v1', {
        'description': 'Dinner at Olive Garden',
        'total_amount_cents': 9600,
        'is_recurring': false,
        'participants': [
          {'name': 'Alex', 'share_cents': 3200},
          {'name': 'Taylor', 'share_cents': 3200},
          {'name': 'Jordan', 'share_cents': 3200},
        ],
      });

      final result = await service.extract(
        prompt: 'Split dinner at Olive Garden 96 with Alex, Taylor, and Jordan',
        schema: CoinsExtractionSchemas.billSplit,
      );

      expect(result.isSuccess, isTrue);
      final split = result.data!;
      expect(split.description, 'Dinner at Olive Garden');
      expect(split.totalAmountCents, 9600);
      expect(split.participants.length, 3);
      expect(split.participants[0].name, 'Alex');
      expect(split.participants[0].shareCents, 3200);
    });

    test('receiptItemization schema extracts merchant and line items', () async {
      final service = MockCoinsExtractionService();
      service.injectResponse('coins.receipt_itemization.v1', {
        'merchant': 'Whole Foods Market',
        'total_amount_cents': 4520,
        'date_iso': '2026-08-16',
        'items': [
          {'name': 'Organic Milk', 'amount_cents': 599, 'category': 'groceries'},
          {'name': 'Almond Butter', 'amount_cents': 899, 'category': 'groceries'},
          {'name': 'Coffee Beans', 'amount_cents': 1499, 'category': 'groceries'},
        ],
      });

      final result = await service.extract(
        prompt: 'Raw OCR lines from receipt image',
        schema: CoinsExtractionSchemas.receiptItemization,
      );

      expect(result.isSuccess, isTrue);
      final receipt = result.data!;
      expect(receipt.merchant, 'Whole Foods Market');
      expect(receipt.totalAmountCents, 4520);
      expect(receipt.items.length, 3);
      expect(receipt.items[0].name, 'Organic Milk');
      expect(receipt.items[0].amountCents, 599);
    });

    test('expenseQuery schema extracts semantic query parameters', () async {
      final service = MockCoinsExtractionService();
      service.injectResponse('coins.expense_query.v1', {
        'query_type': 'category_total',
        'category_id': 'dining',
        'min_amount_cents': 1000,
        'start_date_iso': '2026-07-01',
        'end_date_iso': '2026-07-31',
      });

      final result = await service.extract(
        prompt: 'How much did I spend on dining over 10 dollars last month',
        schema: CoinsExtractionSchemas.expenseQuery,
      );

      expect(result.isSuccess, isTrue);
      final query = result.data!;
      expect(query.queryType, 'category_total');
      expect(query.categoryId, 'dining');
      expect(query.minAmountCents, 1000);
    });

    test('returns schemaViolation failure when output violates grammar or format', () async {
      final service = MockCoinsExtractionService(simulateSchemaViolation: true);

      final result = await service.extract(
        prompt: 'Ill-formed generation',
        schema: CoinsExtractionSchemas.billSplit,
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.failure!.kind, ExtractionFailureKind.schemaViolation);
      expect(result.failure!.message, contains('GBNF grammar'));
      // Verifies unparsed text is not returned as data
      expect(result.data, isNull);
    });

    test('returns tierUnavailable failure when device tier is below threshold', () async {
      final service = MockCoinsExtractionService(isAvailable: false);

      final result = await service.extract(
        prompt: 'Dinner 50',
        schema: CoinsExtractionSchemas.billSplit,
      );

      expect(result.isFailure, isTrue);
      expect(result.failure!.kind, ExtractionFailureKind.tierUnavailable);

      // Caller can degrade gracefully to deterministic regex parser
      final fallbackDraft = const QuickAddExpenseParser().parse('Dinner 50');
      expect(fallbackDraft, isNotNull);
      expect(fallbackDraft!.amountCents, 5000);
    });

    test('returns timeout failure when inference latency budget is exceeded', () async {
      final service = MockCoinsExtractionService(simulateTimeout: true);

      final result = await service.extract(
        prompt: 'Very long utterance',
        schema: CoinsExtractionSchemas.billSplit,
      );

      expect(result.isFailure, isTrue);
      expect(result.failure!.kind, ExtractionFailureKind.timeout);
    });

    test('when helper decomposes result cleanly into success and failure', () async {
      final success = ExtractionResult<String>.success('ok');
      final fail = ExtractionResult<String>.failure(
        const ExtractionFailure.tierUnavailable(),
      );

      final sText = success.when(
        success: (d) => 'success: $d',
        failure: (f) => 'fail: ${f.kind}',
      );
      final fText = fail.when(
        success: (d) => 'success: $d',
        failure: (f) => 'fail: ${f.kind}',
      );

      expect(sText, 'success: ok');
      expect(fText, 'fail: ExtractionFailureKind.tierUnavailable');
    });
  });
}
