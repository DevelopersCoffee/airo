import 'coins_extraction_schema.dart';

/// Resolved start and end timestamps.
class ResolvedDateRange {
  const ResolvedDateRange({
    required this.start,
    required this.end,
  });

  final DateTime start;
  final DateTime end;
}

/// Deterministic relative-date resolver in code with locale/clock awareness (COINS-AI-4, #1647).
///
/// Keeps date math strictly out of the language model to prevent hallucinated
/// date calculations or timezone drifts.
class DateRangeResolver {
  const DateRangeResolver();

  /// Resolves a [RelativeDateRange] into exact [start] and [end] [DateTime] boundaries.
  ResolvedDateRange resolve(
    RelativeDateRange range, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    switch (range) {
      case RelativeDateRange.today:
        final start = DateTime(current.year, current.month, current.day);
        final end = DateTime(current.year, current.month, current.day, 23, 59, 59, 999);
        return ResolvedDateRange(start: start, end: end);

      case RelativeDateRange.yesterday:
        final y = current.subtract(const Duration(days: 1));
        final start = DateTime(y.year, y.month, y.day);
        final end = DateTime(y.year, y.month, y.day, 23, 59, 59, 999);
        return ResolvedDateRange(start: start, end: end);

      case RelativeDateRange.thisWeek:
        // Week starts Monday (ISO 8601)
        final weekday = current.weekday;
        final monday = current.subtract(Duration(days: weekday - 1));
        final sunday = monday.add(const Duration(days: 6));
        final start = DateTime(monday.year, monday.month, monday.day);
        final end = DateTime(sunday.year, sunday.month, sunday.day, 23, 59, 59, 999);
        return ResolvedDateRange(start: start, end: end);

      case RelativeDateRange.lastWeek:
        final weekday = current.weekday;
        final lastMonday = current.subtract(Duration(days: weekday + 6));
        final lastSunday = lastMonday.add(const Duration(days: 6));
        final start = DateTime(lastMonday.year, lastMonday.month, lastMonday.day);
        final end = DateTime(lastSunday.year, lastSunday.month, lastSunday.day, 23, 59, 59, 999);
        return ResolvedDateRange(start: start, end: end);

      case RelativeDateRange.thisMonth:
        final start = DateTime(current.year, current.month);
        final nextMonth = DateTime(current.year, current.month + 1);
        final end = nextMonth.subtract(const Duration(milliseconds: 1));
        return ResolvedDateRange(start: start, end: end);

      case RelativeDateRange.lastMonth:
        final start = DateTime(current.year, current.month - 1);
        final thisMonth = DateTime(current.year, current.month);
        final end = thisMonth.subtract(const Duration(milliseconds: 1));
        return ResolvedDateRange(start: start, end: end);

      case RelativeDateRange.thisYear:
        final start = DateTime(current.year);
        final end = DateTime(current.year, 12, 31, 23, 59, 59, 999);
        return ResolvedDateRange(start: start, end: end);

      case RelativeDateRange.lastYear:
        final start = DateTime(current.year - 1);
        final end = DateTime(current.year - 1, 12, 31, 23, 59, 59, 999);
        return ResolvedDateRange(start: start, end: end);

      case RelativeDateRange.allTime:
        final start = DateTime(1970);
        final end = DateTime(2100);
        return ResolvedDateRange(start: start, end: end);
    }
  }
}
