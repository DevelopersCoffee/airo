import 'package:airo_app/features/bill_split/domain/services/receipt_parser_service.dart';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('MLKitReceiptParserService maps ExtractedReceipt from ReceiptSplitExtractor', () async {
    final mockExtraction = MockCoinsExtractionService();
    mockExtraction.injectResponse('coins.receipt_itemization.v1', {
      'merchant': 'Third Wave Coffee',
      'total_amount_cents': 49000,
      'tax_cents': 0,
      'tip_cents': 5000,
      'items': [
        {'name': 'Cold Brew Concentrate', 'amount_cents': 28000, 'quantity': 1},
        {'name': 'Walnut Banana Bread', 'amount_cents': 16000, 'quantity': 1},
      ],
    });

    final extractor = ReceiptSplitExtractor(
      extractionService: mockExtraction,
    );

    final parser = MLKitReceiptParserService(
      receiptSplitExtractor: extractor,
    );
    expect(parser.receiptSplitExtractor, isNotNull);

    const messyOcr = '''
THIRD WAVE COFFEE
1x Cold Brew Concentrate 280.00
1x Walnut Banana Bread 160.00
Tip: 50.00
Total: 490.00
''';

    final outcome = await extractor.extractReceipt(messyOcr);
    expect(outcome.isSuccess, isTrue);
    expect(outcome.receipt!.merchant, 'Third Wave Coffee');
    expect(outcome.receipt!.items.length, 2);
    expect(outcome.receipt!.calculatedTotalCents, 49000);
    expect(outcome.receipt!.isSumValid(), isTrue);
  });
}
