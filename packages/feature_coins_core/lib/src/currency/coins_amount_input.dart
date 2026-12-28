import '../models/currency.dart';

/// Locale-tolerant parsing for quick-capture amount fields.
abstract final class CoinsAmountInput {
  /// Digits and common decimal/group separators — not currency symbols.
  static final RegExp allowedInputCharacters = RegExp(r'[0-9.,\s\u00A0]');

  static int? parseToCents(String raw) {
    var normalized = raw.trim();
    if (normalized.isEmpty) return null;

    for (final code in CurrencyCode.values) {
      normalized = normalized.replaceAll(code.symbol, '');
    }
    normalized = normalized.replaceAll(RegExp(r'[\s\u00A0]'), '');
    if (normalized.isEmpty) return null;

    normalized = _normalizeDecimalSeparators(normalized);
    final value = double.tryParse(normalized);
    if (value == null || value <= 0) return null;
    return (value * 100).round();
  }

  static String _normalizeDecimalSeparators(String value) {
    // A comma is a decimal separator only when it is the last separator and one
    // or two digits follow it (300,50 or 1.234,56). Otherwise it groups digits,
    // including the Indian style: 12,500 and 1,25,000.
    final commaDecimal = RegExp(r'^[\d.]*,\d{1,2}$').hasMatch(value);
    if (commaDecimal) {
      return value.replaceAll('.', '').replaceAll(',', '.');
    }
    final withoutCommas = value.replaceAll(',', '');
    final dotCount = '.'.allMatches(withoutCommas).length;
    return dotCount > 1 ? withoutCommas.replaceAll('.', '') : withoutCommas;
  }
}
