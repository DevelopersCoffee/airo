import 'package:equatable/equatable.dart';

import '../entities/transaction.dart';
import '../repositories/transaction_repository.dart';
import 'coins_extraction_schema.dart';
import 'coins_extraction_service.dart';
import 'date_range_resolver.dart';

/// The evaluated result of executing a natural language expense query (COINS-AI-4, #1647).
///
/// Guaranteed Invariant: Every financial figure ([aggregateAmountCents], [count], [groupBreakdown])
/// is computed code-side via deterministic query execution; no number is ever hallucinated
/// by the language model.
class ExpenseQueryResult extends Equatable {
  const ExpenseQueryResult({
    required this.isAnswerable,
    required this.formattedSummary,
    this.queryDsl,
    this.aggregateAmountCents,
    this.count = 0,
    this.matchingTransactions = const [],
    this.groupBreakdown = const {},
    this.suggestionChips = const [],
  });

  /// Factory for unmappable or out-of-scope queries.
  factory ExpenseQueryResult.unanswerable({
    String? reason,
    List<String>? suggestionChips,
  }) {
    return ExpenseQueryResult(
      isAnswerable: false,
      formattedSummary: reason ??
          "I can't answer that. I can help summarize your recorded expenses, categories, or merchants.",
      suggestionChips: suggestionChips ??
          const [
            'How much on food last month?',
            'Biggest expense this week',
            'Total spent on Uber',
            'Recent groceries',
          ],
    );
  }

  /// Whether the query was mapped to a valid, answerable filter DSL.
  final bool isAnswerable;

  /// The parsed DSL representation.
  final ExtractedExpenseQuery? queryDsl;

  /// The calculated aggregate amount in cents/paise (for sum, avg, max).
  final int? aggregateAmountCents;

  /// The count of matching transactions.
  final int count;

  /// The list of matching transactions (for list aggregate).
  final List<Transaction> matchingTransactions;

  /// Breakdown by category or merchant if group_by was requested.
  final Map<String, int> groupBreakdown;

  /// Natural language summary of the deterministic calculation.
  final String formattedSummary;

  /// Suggestion chips for follow-ups or fallback guidance.
  final List<String> suggestionChips;

  @override
  List<Object?> get props => [
        isAnswerable,
        queryDsl,
        aggregateAmountCents,
        count,
        matchingTransactions,
        groupBreakdown,
        formattedSummary,
        suggestionChips,
      ];
}

/// Natural language expense search & query engine (COINS-AI-4, #1647).
///
/// Converts free-form user questions into a small, closed filter DSL via
/// [CoinsExtractionService], then executes deterministic code-side aggregations
/// over the local [TransactionRepository].
class NlExpenseQueryEngine {
  NlExpenseQueryEngine({
    required CoinsExtractionService extractionService,
    required TransactionRepository transactionRepository,
    DateRangeResolver? dateRangeResolver,
  })  : _extractionService = extractionService,
        _transactionRepository = transactionRepository,
        _dateRangeResolver = dateRangeResolver ?? const DateRangeResolver();

  final CoinsExtractionService _extractionService;
  final TransactionRepository _transactionRepository;
  final DateRangeResolver _dateRangeResolver;

  /// Executes an end-to-end natural language expense query.
  Future<ExpenseQueryResult> executeQuery(
    String utterance, {
    DateTime? referenceClock,
  }) async {
    final cleanUtterance = utterance.trim();
    if (cleanUtterance.isEmpty) {
      return ExpenseQueryResult.unanswerable(
        reason: 'Please enter a search query or question.',
      );
    }

    // Step 1: Check for obvious unmappable out-of-scope non-financial questions
    if (_isNonFinancialQuery(cleanUtterance)) {
      return ExpenseQueryResult.unanswerable();
    }

    // Step 2: Grammar-constrained DSL extraction via COINS-AI-1
    final prompt = _buildDslPrompt(cleanUtterance);
    final extractionResult = await _extractionService.extract(
      schema: CoinsExtractionSchemas.expenseQuery,
      prompt: prompt,
    );

    if (extractionResult.isFailure || extractionResult.data == null) {
      return ExpenseQueryResult.unanswerable();
    }

    final dsl = extractionResult.data!;
    if (!dsl.isAnswerable) {
      return ExpenseQueryResult.unanswerable(
        reason: dsl.unanswerableReason,
      );
    }

    // Step 3: Deterministic date resolution in code
    final dateRange = _resolveDateRange(dsl, referenceClock: referenceClock);

    // Step 4: Execute parameterized repository query
    final repoResult = await _transactionRepository.findByDateRange(
      dateRange.start,
      dateRange.end,
    );

    if (repoResult.error != null) {
      return ExpenseQueryResult.unanswerable(
        reason: "Couldn't retrieve transactions for this period.",
      );
    }

    final allTransactions = repoResult.data ?? const [];

    // Step 5: Deterministic code-side filtering (parameterized, zero vault exposure)
    final filtered = allTransactions.where((t) {
      if (t.isDeleted) return false;

      // Filter by category
      if (dsl.category != null && dsl.category!.isNotEmpty) {
        final catQuery = dsl.category!.toLowerCase();
        final catMatch = t.categoryId.toLowerCase().contains(catQuery) ||
            t.description.toLowerCase().contains(catQuery);
        if (!catMatch) return false;
      }

      // Filter by merchant
      if (dsl.merchant != null && dsl.merchant!.isNotEmpty) {
        final merchQuery = dsl.merchant!.toLowerCase();
        if (!t.description.toLowerCase().contains(merchQuery)) return false;
      }

      final absAmount = t.amountCents.abs();

      // Filter by min amount
      if (dsl.minAmountCents != null && absAmount < dsl.minAmountCents!) {
        return false;
      }

      // Filter by max amount
      if (dsl.maxAmountCents != null && absAmount > dsl.maxAmountCents!) {
        return false;
      }

      return true;
    }).toList();

    // Step 6: Code-side aggregation (zero model hallucination)
    int? aggregateAmount;
    final count = filtered.length;
    final breakdown = <String, int>{};

    switch (dsl.aggregate) {
      case ExpenseAggregate.sum:
        aggregateAmount = filtered.fold<int>(
          0,
          (sum, t) => sum + t.amountCents.abs(),
        );
      case ExpenseAggregate.count:
        aggregateAmount = count;
      case ExpenseAggregate.avg:
        if (count > 0) {
          final total = filtered.fold<int>(
            0,
            (sum, t) => sum + t.amountCents.abs(),
          );
          aggregateAmount = total ~/ count;
        } else {
          aggregateAmount = 0;
        }
      case ExpenseAggregate.max:
        if (filtered.isNotEmpty) {
          aggregateAmount = filtered
              .map((t) => t.amountCents.abs())
              .reduce((a, b) => a > b ? a : b);
        } else {
          aggregateAmount = 0;
        }
      case ExpenseAggregate.list:
        aggregateAmount = filtered.fold<int>(
          0,
          (sum, t) => sum + t.amountCents.abs(),
        );
    }

    // Handle group_by if requested
    if (dsl.groupBy != null) {
      final groupBy = dsl.groupBy!.toLowerCase();
      for (final t in filtered) {
        final key = groupBy == 'merchant' ? t.description : t.categoryId;
        breakdown[key] = (breakdown[key] ?? 0) + t.amountCents.abs();
      }
    }

    // Step 7: Natural language summary with exact calculated figures
    final summary = _formatSummary(dsl, aggregateAmount, count);

    return ExpenseQueryResult(
      isAnswerable: true,
      queryDsl: dsl,
      aggregateAmountCents: aggregateAmount,
      count: count,
      matchingTransactions: filtered,
      groupBreakdown: breakdown,
      formattedSummary: summary,
      suggestionChips: _generateFollowUpChips(dsl),
    );
  }

  bool _isNonFinancialQuery(String utterance) {
    final lower = utterance.toLowerCase();
    final nonFinancialKeywords = [
      'weather',
      'president',
      'capital of',
      'who is',
      'crypto price',
      'stock prediction',
      'write a poem',
      'joke',
      'recipe for',
    ];
    return nonFinancialKeywords.any(lower.contains);
  }

  String _buildDslPrompt(String utterance) {
    return '''

Map this user finance question into the closed filter DSL schema.
Aggregates: sum, count, avg, max, list.
Date ranges: today, yesterday, this_week, last_week, this_month, last_month, this_year, last_year, all_time.

User Question:
$utterance
''';
  }

  ResolvedDateRange _resolveDateRange(
    ExtractedExpenseQuery dsl, {
    DateTime? referenceClock,
  }) {
    if (dsl.relativeDateRange != null) {
      return _dateRangeResolver.resolve(
        dsl.relativeDateRange!,
        now: referenceClock,
      );
    }

    if (dsl.startDateIso != null && dsl.endDateIso != null) {
      final start = DateTime.tryParse(dsl.startDateIso!) ?? DateTime(1970);
      final end = DateTime.tryParse(dsl.endDateIso!) ?? DateTime(2100);
      return ResolvedDateRange(start: start, end: end);
    }

    return _dateRangeResolver.resolve(
      RelativeDateRange.allTime,
      now: referenceClock,
    );
  }

  String _formatSummary(
    ExtractedExpenseQuery dsl,
    int? aggregateAmountCents,
    int count,
  ) {
    if (count == 0) {
      return 'No transactions found matching your criteria.';
    }

    final formattedMoney =
        aggregateAmountCents != null ? (aggregateAmountCents / 100).toStringAsFixed(2) : '0.00';

    switch (dsl.aggregate) {
      case ExpenseAggregate.sum:
        return 'Total spent: $formattedMoney across $count transaction${count == 1 ? '' : 's'}.';
      case ExpenseAggregate.count:
        return 'Found $count matching transaction${count == 1 ? '' : 's'}.';
      case ExpenseAggregate.avg:
        return 'Average expense: $formattedMoney across $count transaction${count == 1 ? '' : 's'}.';
      case ExpenseAggregate.max:
        return 'Highest expense: $formattedMoney.';
      case ExpenseAggregate.list:
        return 'Found $count transaction${count == 1 ? '' : 's'} totaling $formattedMoney.';
    }
  }

  List<String> _generateFollowUpChips(ExtractedExpenseQuery dsl) {
    if (dsl.aggregate == ExpenseAggregate.sum) {
      return const [
        'Show transactions',
        'Breakdown by merchant',
        'Compare to previous month',
      ];
    }
    return const [
      'Total amount spent',
      'Highest purchase',
      'Show spending by category',
    ];
  }
}
