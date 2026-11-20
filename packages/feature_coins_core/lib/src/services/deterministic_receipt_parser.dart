import '../intelligence/coins_extraction_schema.dart';

/// Pure Dart deterministic regex-based parser for receipt OCR text.
///
/// Preserves the baseline deterministic parsing path and acts as the first-pass
/// filter before engaging the LLM structuring layer (COINS-AI-3, #1646).
class DeterministicReceiptParser {
  const DeterministicReceiptParser();

  static const List<String> _knownVendors = [
    'Instamart',
    'Swiggy',
    'Zepto',
    'BigBasket',
    'Blinkit',
    'Amazon Fresh',
    'JioMart',
    'DMart',
    'Dunzo',
    'Zomato',
    'Urban Company',
    'Starbucks',
    'Blue Tokai',
    'Third Wave Coffee',
    'Whole Foods Market',
    "Trader Joe's",
  ];

  static const List<String> _excludePatterns = [
    'completed',
    'delivered',
    'order',
    'address',
    'floor',
    'survey',
    'payment',
    'paid',
    'thank',
    'invoice',
    'receipt',
    'bill',
    'customer',
    'phone',
    'mobile',
    'date',
    'time',
    'status',
    'help',
    'download',
  ];

  /// Parses OCR text into an [ExtractedReceipt].
  ///
  /// Returns null if no valid line items or totals could be parsed.
  ExtractedReceipt? parse(String ocrText) {
    final trimmed = ocrText.trim();
    if (trimmed.isEmpty) return null;

    final lines = trimmed
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final merchant = _detectMerchant(lines, trimmed);

    // Try Instamart-style parsing first (items and prices on separate lines)
    final instamartReceipt = _tryParseInstamartStyle(lines, merchant);
    if (instamartReceipt != null && instamartReceipt.items.isNotEmpty) {
      return instamartReceipt;
    }

    // Try inline line-by-line parsing ("Item Name 45.00")
    return _tryParseInlineStyle(lines, merchant);
  }

  String _detectMerchant(List<String> lines, String rawText) {
    for (final vendor in _knownVendors) {
      if (rawText.toLowerCase().contains(vendor.toLowerCase())) {
        return vendor;
      }
    }
    for (final line in lines) {
      final clean = line.replaceAll(RegExp(r'[^\w\s]'), '').trim();
      if (clean.length >= 3 && clean.length <= 30) {
        final lower = clean.toLowerCase();
        if (!_excludePatterns.any(lower.contains)) {
          return clean;
        }
      }
    }
    return 'Store';
  }

  ExtractedReceipt? _tryParseInstamartStyle(
    List<String> lines,
    String merchant,
  ) {
    final itemPattern = RegExp(
      r'^[Vv]\s*[l1]?\s*x?\s*(.+)$',
      caseSensitive: false,
    );
    final pricePattern = RegExp(r'^[FZTRIOЩ₹7]?(\d+)[.,](\d+)$');

    final itemNames = <String>[];
    final rawPrices = <int>[];
    int? grandTotal;
    var tax = 0;
    var tip = 0;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();

      final itemMatch = itemPattern.firstMatch(line);
      if (itemMatch != null) {
        final name = itemMatch.group(1)!.trim();
        if (name.length > 2 && !_excludePatterns.any(name.toLowerCase().contains)) {
          itemNames.add(name);
        }
        continue;
      }

      final priceMatch = pricePattern.firstMatch(line);
      if (priceMatch != null) {
        final amount = _parsePriceCents(line);
        if (amount > 0) {
          rawPrices.add(amount);
        }
        continue;
      }

      if (lower.contains('grand total') || (lower.contains('total') && !lower.contains('item'))) {
        final totalMatch = RegExp(r'(\d+[.,]\d{2})').firstMatch(line);
        if (totalMatch != null) {
          grandTotal = _parsePriceCents(totalMatch.group(1)!);
        }
      } else if (lower.contains('tax') || lower.contains('gst')) {
        final taxMatch = RegExp(r'(\d+[.,]\d{2})').firstMatch(line);
        if (taxMatch != null) {
          tax += _parsePriceCents(taxMatch.group(1)!);
        }
      } else if (lower.contains('tip')) {
        final tipMatch = RegExp(r'(\d+[.,]\d{2})').firstMatch(line);
        if (tipMatch != null) {
          tip += _parsePriceCents(tipMatch.group(1)!);
        }
      }
    }

    if (itemNames.isEmpty || rawPrices.isEmpty) return null;

    final count = itemNames.length <= rawPrices.length ? itemNames.length : rawPrices.length;
    final items = <ExtractedReceiptItem>[];
    for (var i = 0; i < count; i++) {
      items.add(
        ExtractedReceiptItem(
          name: itemNames[i],
          amountCents: rawPrices[i],
          unitPriceCents: rawPrices[i],
        ),
      );
    }

    final total = grandTotal ?? items.fold<int>(0, (s, it) => s + it.amountCents) + tax + tip;

    return ExtractedReceipt(
      merchant: merchant,
      totalAmountCents: total,
      taxCents: tax,
      tipCents: tip,
      items: items,
    );
  }

  ExtractedReceipt? _tryParseInlineStyle(
    List<String> lines,
    String merchant,
  ) {
    final items = <ExtractedReceiptItem>[];
    int? grandTotal;
    var tax = 0;
    var tip = 0;

    final priceRegex = RegExp(
      r'(?:₹|Rs\.?|\$)\s*(\d+(?:[.,]\d{2})?)|(\d+[.,]\d{2})\s*$',
      caseSensitive: false,
    );

    for (final line in lines) {
      final lower = line.toLowerCase();

      if (lower.contains('grand total') || lower.contains('total amount') || lower.startsWith('total:')) {
        final match = priceRegex.firstMatch(line);
        if (match != null) {
          grandTotal = _parsePriceCents(match.group(1) ?? match.group(2) ?? '0');
        }
        continue;
      }

      if (lower.contains('tax') || lower.contains('gst') || lower.contains('cgst') || lower.contains('sgst')) {
        final match = priceRegex.firstMatch(line);
        if (match != null) {
          tax += _parsePriceCents(match.group(1) ?? match.group(2) ?? '0');
        }
        continue;
      }

      if (lower.contains('tip') || lower.contains('gratuity')) {
        final match = priceRegex.firstMatch(line);
        if (match != null) {
          tip += _parsePriceCents(match.group(1) ?? match.group(2) ?? '0');
        }
        continue;
      }

      if (_excludePatterns.any(lower.contains)) continue;

      final match = priceRegex.firstMatch(line);
      if (match != null) {
        final amount = _parsePriceCents(match.group(1) ?? match.group(2) ?? '0');
        if (amount > 0) {
          var name = line.substring(0, match.start).trim();
          name = name
              .replaceAll(RegExp(r'[₹Rs\.INR\$\d,\.\-x×\|]+$'), '')
              .replaceAll(RegExp(r'^\d+\s*[x×]\s*'), '')
              .trim();

          if (name.length > 1 && !_excludePatterns.any(name.toLowerCase().contains)) {
            items.add(
              ExtractedReceiptItem(
                name: name,
                amountCents: amount,
                unitPriceCents: amount,
              ),
            );
          }
        }
      }
    }

    if (items.isEmpty && grandTotal == null) return null;

    final total = grandTotal ?? items.fold<int>(0, (s, it) => s + it.amountCents) + tax + tip;

    return ExtractedReceipt(
      merchant: merchant,
      totalAmountCents: total,
      taxCents: tax,
      tipCents: tip,
      items: items,
    );
  }

  int _parsePriceCents(String text) {
    final clean = text.replaceAll(RegExp(r'[^\d.]'), '');
    final numVal = double.tryParse(clean);
    if (numVal == null) return 0;
    return (numVal * 100).round();
  }
}
