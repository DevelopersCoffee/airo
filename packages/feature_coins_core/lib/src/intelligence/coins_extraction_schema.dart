import 'package:equatable/equatable.dart';

/// One participant's split share extracted by the LLM.
class ExtractedParticipantShare extends Equatable {
  const ExtractedParticipantShare({
    required this.name,
    required this.shareCents,
  });

  final String name;
  final int shareCents;

  @override
  List<Object?> get props => [name, shareCents];
}

/// A structured bill-split extracted from natural language (COINS-AI-2, #1645).
class ExtractedBillSplit extends Equatable {
  const ExtractedBillSplit({
    required this.description,
    required this.totalAmountCents,
    required this.participants,
    this.isRecurring = false,
  });

  final String description;
  final int totalAmountCents;
  final List<ExtractedParticipantShare> participants;
  final bool isRecurring;

  @override
  List<Object?> get props => [
        description,
        totalAmountCents,
        participants,
        isRecurring,
      ];
}

/// One line item extracted from a receipt (COINS-AI-3, #1646).
class ExtractedReceiptItem extends Equatable {
  const ExtractedReceiptItem({
    required this.name,
    required this.amountCents,
    this.quantity = 1,
    this.unitPriceCents,
    this.category,
  });

  final String name;
  final int amountCents;
  final int quantity;
  final int? unitPriceCents;
  final String? category;

  @override
  List<Object?> get props => [
        name,
        amountCents,
        quantity,
        unitPriceCents,
        category,
      ];
}

/// Structured receipt items and merchant metadata extracted from OCR text.
class ExtractedReceipt extends Equatable {
  const ExtractedReceipt({
    required this.merchant,
    required this.totalAmountCents,
    required this.items,
    this.taxCents = 0,
    this.tipCents = 0,
    this.dateIso,
  });

  final String merchant;
  final int totalAmountCents;
  final List<ExtractedReceiptItem> items;
  final int taxCents;
  final int tipCents;
  final String? dateIso;

  /// Sum of all line items in cents/paise.
  int get itemsSumCents =>
      items.fold<int>(0, (sum, item) => sum + item.amountCents);

  /// Calculated total: sum(items) + tax + tip.
  int get calculatedTotalCents => itemsSumCents + taxCents + tipCents;

  /// Default tolerance for rounding or fractional cents/paise (5 cents).
  static const int defaultToleranceCents = 5;

  /// Code-side validation: Σ(items) + tax + tip ≈ total (within tolerance).
  bool isSumValid({int toleranceCents = defaultToleranceCents}) {
    if (items.isEmpty && totalAmountCents == 0) return true;
    if (items.isEmpty) return false;
    final diff = (calculatedTotalCents - totalAmountCents).abs();
    return diff <= toleranceCents;
  }

  @override
  List<Object?> get props => [
        merchant,
        totalAmountCents,
        items,
        taxCents,
        tipCents,
        dateIso,
      ];
}

/// A semantic expense query extracted from a user question (COINS-AI-4, #1647).
class ExtractedExpenseQuery extends Equatable {
  const ExtractedExpenseQuery({
    required this.queryType,
    this.categoryId,
    this.merchantQuery,
    this.minAmountCents,
    this.maxAmountCents,
    this.startDateIso,
    this.endDateIso,
  });

  final String queryType;
  final String? categoryId;
  final String? merchantQuery;
  final int? minAmountCents;
  final int? maxAmountCents;
  final String? startDateIso;
  final String? endDateIso;

  @override
  List<Object?> get props => [
        queryType,
        categoryId,
        merchantQuery,
        minAmountCents,
        maxAmountCents,
        startDateIso,
        endDateIso,
      ];
}

/// Schema and GBNF grammar definition for a typed single-turn extraction call.
class ExtractionSchema<T> {
  const ExtractionSchema({
    required this.name,
    required this.jsonSchema,
    required this.grammarGbnf,
    required this.parse,
  });

  final String name;
  final Map<String, dynamic> jsonSchema;
  final String grammarGbnf;
  final T Function(Map<String, dynamic> json) parse;
}

/// Fixed registry of schema definitions for Coins on-device intelligence.
class CoinsExtractionSchemas {
  const CoinsExtractionSchemas._();

  /// Schema for natural language bill splitting.
  static final billSplit = ExtractionSchema<ExtractedBillSplit>(
    name: 'coins.bill_split.v1',
    jsonSchema: {
      'type': 'object',
      'required': ['description', 'total_amount_cents', 'participants'],
      'properties': {
        'description': {'type': 'string'},
        'total_amount_cents': {'type': 'integer'},
        'participants': {
          'type': 'array',
          'items': {
            'type': 'object',
            'required': ['name', 'share_cents'],
            'properties': {
              'name': {'type': 'string'},
              'share_cents': {'type': 'integer'},
            },
          },
        },
        'is_recurring': {'type': 'boolean'},
      },
    },
    grammarGbnf: r'''root ::= "{" ws "\"description\":" ws string "," ws "\"total_amount_cents\":" ws integer "," ws "\"participants\":" ws "[" ws (participant ("," ws participant)*)? "]" ("," ws "\"is_recurring\":" ws boolean)? ws "}"
participant ::= "{" ws "\"name\":" ws string "," ws "\"share_cents\":" ws integer ws "}"
string ::= "\"" [^\"]* "\""
integer ::= [0-9]+
boolean ::= "true" | "false"
ws ::= [ \t\n\r]*''',
    parse: (json) {
      final desc = json['description'] as String? ?? 'Expense';
      final total = (json['total_amount_cents'] as num?)?.toInt() ?? 0;
      final isRecurring = json['is_recurring'] as bool? ?? false;
      final rawParticipants = json['participants'] as List<dynamic>? ?? const [];
      final participants = rawParticipants.map((p) {
        final map = p as Map<String, dynamic>;
        return ExtractedParticipantShare(
          name: map['name'] as String? ?? 'Friend',
          shareCents: (map['share_cents'] as num?)?.toInt() ?? 0,
        );
      }).toList();

      return ExtractedBillSplit(
        description: desc,
        totalAmountCents: total,
        participants: participants,
        isRecurring: isRecurring,
      );
    },
  );

  /// Schema for receipt itemization from OCR lines (COINS-AI-3, #1646).
  static final receiptItemization = ExtractionSchema<ExtractedReceipt>(
    name: 'coins.receipt_itemization.v1',
    jsonSchema: {
      'type': 'object',
      'required': ['merchant', 'total_amount_cents', 'items'],
      'properties': {
        'merchant': {'type': 'string'},
        'total_amount_cents': {'type': 'integer'},
        'tax_cents': {'type': 'integer'},
        'tip_cents': {'type': 'integer'},
        'date_iso': {'type': 'string'},
        'items': {
          'type': 'array',
          'items': {
            'type': 'object',
            'required': ['name', 'amount_cents'],
            'properties': {
              'name': {'type': 'string'},
              'quantity': {'type': 'integer'},
              'unit_price_cents': {'type': 'integer'},
              'amount_cents': {'type': 'integer'},
              'category': {'type': 'string'},
            },
          },
        },
      },
    },
    grammarGbnf: r'''root ::= "{" ws "\"merchant\":" ws string "," ws "\"total_amount_cents\":" ws integer ("," ws "\"tax_cents\":" ws integer)? ("," ws "\"tip_cents\":" ws integer)? "," ws "\"items\":" ws "[" ws (item ("," ws item)*)? "]" ("," ws "\"date_iso\":" ws string)? ws "}"
item ::= "{" ws "\"name\":" ws string ("," ws "\"quantity\":" ws integer)? ("," ws "\"unit_price_cents\":" ws integer)? "," ws "\"amount_cents\":" ws integer ("," ws "\"category\":" ws string)? ws "}"
string ::= "\"" [^\"]* "\""
integer ::= [0-9]+
ws ::= [ \t\n\r]*''',
    parse: (json) {
      final merchant = json['merchant'] as String? ?? 'Store';
      final total = (json['total_amount_cents'] as num?)?.toInt() ?? 0;
      final tax = (json['tax_cents'] as num?)?.toInt() ?? 0;
      final tip = (json['tip_cents'] as num?)?.toInt() ?? 0;
      final dateIso = json['date_iso'] as String?;
      final rawItems = json['items'] as List<dynamic>? ?? const [];
      final items = rawItems.map((item) {
        final map = item as Map<String, dynamic>;
        final qty = (map['quantity'] as num?)?.toInt() ?? 1;
        final amount = (map['amount_cents'] as num?)?.toInt() ?? 0;
        final unitPrice = (map['unit_price_cents'] as num?)?.toInt() ??
            (qty > 0 ? amount ~/ qty : amount);
        return ExtractedReceiptItem(
          name: map['name'] as String? ?? 'Item',
          quantity: qty,
          unitPriceCents: unitPrice,
          amountCents: amount,
          category: map['category'] as String?,
        );
      }).toList();

      return ExtractedReceipt(
        merchant: merchant,
        totalAmountCents: total,
        taxCents: tax,
        tipCents: tip,
        items: items,
        dateIso: dateIso,
      );
    },
  );

  /// Schema for NL expense search querying.
  static final expenseQuery = ExtractionSchema<ExtractedExpenseQuery>(
    name: 'coins.expense_query.v1',
    jsonSchema: {
      'type': 'object',
      'required': ['query_type'],
      'properties': {
        'query_type': {'type': 'string'},
        'category_id': {'type': 'string'},
        'merchant_query': {'type': 'string'},
        'min_amount_cents': {'type': 'integer'},
        'max_amount_cents': {'type': 'integer'},
        'start_date_iso': {'type': 'string'},
        'end_date_iso': {'type': 'string'},
      },
    },
    grammarGbnf: r'''root ::= "{" ws "\"query_type\":" ws string ("," ws "\"category_id\":" ws string)? ("," ws "\"merchant_query\":" ws string)? ("," ws "\"min_amount_cents\":" ws integer)? ("," ws "\"max_amount_cents\":" ws integer)? ("," ws "\"start_date_iso\":" ws string)? ("," ws "\"end_date_iso\":" ws string)? ws "}"
string ::= "\"" [^\"]* "\""
integer ::= [0-9]+
ws ::= [ \t\n\r]*''',
    parse: (json) {
      return ExtractedExpenseQuery(
        queryType: json['query_type'] as String? ?? 'search',
        categoryId: json['category_id'] as String?,
        merchantQuery: json['merchant_query'] as String?,
        minAmountCents: (json['min_amount_cents'] as num?)?.toInt(),
        maxAmountCents: (json['max_amount_cents'] as num?)?.toInt(),
        startDateIso: json['start_date_iso'] as String?,
        endDateIso: json['end_date_iso'] as String?,
      );
    },
  );
}
