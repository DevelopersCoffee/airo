import '../../entities/transaction.dart';
import '../../repositories/transaction_repository.dart';

enum CsvFormatType {
  ynab('YNAB'),
  actual('Actual Budget'),
  coins('Coins Generic'),
  unknown('Unknown');

  final String label;
  const CsvFormatType(this.label);
}

class ParsedCsvRow {
  final String id;
  final DateTime date;
  final String payee;
  final String category;
  final TransactionType type;
  final int amountCents; // Signed: negative for expense, positive for income
  final String? notes;
  final String dedupeHash;

  const ParsedCsvRow({
    required this.id,
    required this.date,
    required this.payee,
    required this.category,
    required this.type,
    required this.amountCents,
    this.notes,
    required this.dedupeHash,
  });

  Transaction toTransaction({required String accountId, DateTime? now}) {
    final timestamp = now ?? DateTime.now();
    return Transaction(
      id: id,
      description: payee,
      amountCents: amountCents,
      type: type,
      categoryId: category.isEmpty ? 'general' : category.toLowerCase(),
      accountId: accountId,
      transactionDate: date,
      notes: notes,
      tags: ['source:csv_import', 'dedupe:$dedupeHash'],
      createdAt: timestamp,
      updatedAt: timestamp,
    );
  }
}

class CsvImportPreview {
  final CsvFormatType formatType;
  final int totalRows;
  final int validRows;
  final int unmatchedRows;
  final DateTime? startDate;
  final DateTime? endDate;
  final int totalInflowCents;
  final int totalOutflowCents;
  final List<ParsedCsvRow> candidates;
  final List<String> errorMessages;

  const CsvImportPreview({
    required this.formatType,
    required this.totalRows,
    required this.validRows,
    required this.unmatchedRows,
    required this.startDate,
    required this.endDate,
    required this.totalInflowCents,
    required this.totalOutflowCents,
    required this.candidates,
    this.errorMessages = const [],
  });
}

/// Service providing import of YNAB, Actual Budget, and Generic CSV exports into Coins,
/// with preview validation, deduplication, and export parity (#1753).
class FinanceCsvImportService {
  const FinanceCsvImportService();

  /// Parse CSV content into an import preview before committing to the repository.
  CsvImportPreview preview(String csvContent) {
    final table = parseCsv(csvContent);
    if (table.isEmpty) {
      return const CsvImportPreview(
        formatType: CsvFormatType.unknown,
        totalRows: 0,
        validRows: 0,
        unmatchedRows: 0,
        startDate: null,
        endDate: null,
        totalInflowCents: 0,
        totalOutflowCents: 0,
        candidates: [],
        errorMessages: ['CSV content is empty'],
      );
    }

    final header = table.first.map((c) => c.toLowerCase()).toList();
    final format = _detectFormat(header);

    final candidates = <ParsedCsvRow>[];
    final errorMessages = <String>[];
    var unmatched = 0;
    var totalInflow = 0;
    var totalOutflow = 0;
    DateTime? minDate;
    DateTime? maxDate;

    for (var i = 1; i < table.length; i++) {
      final row = table[i];
      if (row.isEmpty || (row.length == 1 && row.first.trim().isEmpty)) {
        continue;
      }
      final parsed = _parseRow(row, format, header, i);
      if (parsed == null) {
        unmatched++;
        if (errorMessages.length < 10) {
          errorMessages.add('Row $i could not be parsed: ${row.join(',')}');
        }
        continue;
      }

      candidates.add(parsed);
      if (parsed.amountCents >= 0) {
        totalInflow += parsed.amountCents;
      } else {
        totalOutflow += parsed.amountCents.abs();
      }

      if (minDate == null || parsed.date.isBefore(minDate)) {
        minDate = parsed.date;
      }
      if (maxDate == null || parsed.date.isAfter(maxDate)) {
        maxDate = parsed.date;
      }
    }

    return CsvImportPreview(
      formatType: format,
      totalRows: table.length - 1,
      validRows: candidates.length,
      unmatchedRows: unmatched,
      startDate: minDate,
      endDate: maxDate,
      totalInflowCents: totalInflow,
      totalOutflowCents: totalOutflow,
      candidates: candidates,
      errorMessages: errorMessages,
    );
  }

  /// Commits candidates from preview into [repository], checking deduplication tags to remain idempotent.
  Future<({int importedCount, int duplicateCount})> commit(
    CsvImportPreview preview, {
    required String accountId,
    required TransactionRepository repository,
    DateTime? now,
  }) async {
    var imported = 0;
    var duplicates = 0;

    for (final candidate in preview.candidates) {
      final existingResult = await repository.findByTag(
        'dedupe:${candidate.dedupeHash}',
      );
      final existing = existingResult.data ?? const <Transaction>[];
      if (existing.isNotEmpty) {
        duplicates++;
        continue;
      }

      final txn = candidate.toTransaction(accountId: accountId, now: now);
      final createResult = await repository.create(txn);
      if (createResult.data != null) {
        imported++;
      }
    }

    return (importedCount: imported, duplicateCount: duplicates);
  }

  /// Exports Coins transactions into RFC 4180 CSV for migration and export parity.
  String exportToCsv(List<Transaction> transactions) {
    final buffer = StringBuffer();
    buffer.writeln('Date,Payee,Category,Type,Amount,Notes');
    for (final t in transactions) {
      final date =
          '${t.transactionDate.year.toString().padLeft(4, '0')}-${t.transactionDate.month.toString().padLeft(2, '0')}-${t.transactionDate.day.toString().padLeft(2, '0')}';
      final payee = _escapeField(t.description);
      final category = _escapeField(t.categoryId);
      final type = t.type.name;
      final amount = (t.amountCents.abs() / 100).toStringAsFixed(2);
      final notes = _escapeField(t.notes ?? '');
      buffer.writeln('$date,$payee,$category,$type,$amount,$notes');
    }
    return buffer.toString();
  }

  CsvFormatType _detectFormat(List<String> header) {
    if (header.contains('outflow') && header.contains('inflow')) {
      return CsvFormatType.ynab;
    }
    if (header.contains('type') && header.contains('amount')) {
      return CsvFormatType.coins;
    }
    if (header.contains('payee') && header.contains('amount')) {
      return CsvFormatType.actual;
    }
    return CsvFormatType.unknown;
  }

  ParsedCsvRow? _parseRow(
    List<String> row,
    CsvFormatType format,
    List<String> header,
    int rowIndex,
  ) {
    return switch (format) {
      CsvFormatType.ynab => _parseYnabRow(row, header, rowIndex),
      CsvFormatType.actual => _parseActualRow(row, header, rowIndex),
      CsvFormatType.coins => _parseCoinsRow(row, header, rowIndex),
      CsvFormatType.unknown => _parseFallbackRow(row, header, rowIndex),
    };
  }

  ParsedCsvRow? _parseYnabRow(
    List<String> row,
    List<String> header,
    int rowIndex,
  ) {
    final dateIdx = header.indexOf('date');
    final payeeIdx = header.indexOf('payee');
    final categoryIdx = header.indexOf('category');
    final memoIdx = header.indexOf('memo');
    final outflowIdx = header.indexOf('outflow');
    final inflowIdx = header.indexOf('inflow');

    if (dateIdx < 0 || (outflowIdx < 0 && inflowIdx < 0)) return null;

    final date = _parseDate(row[dateIdx]);
    if (date == null) return null;

    final payee = (payeeIdx >= 0 && payeeIdx < row.length)
        ? row[payeeIdx].trim()
        : 'Unknown';
    final category = (categoryIdx >= 0 && categoryIdx < row.length)
        ? row[categoryIdx].trim()
        : 'General';
    final memo = (memoIdx >= 0 && memoIdx < row.length)
        ? row[memoIdx].trim()
        : null;

    final outflowCents = (outflowIdx >= 0 && outflowIdx < row.length)
        ? _parseAmountCents(row[outflowIdx])
        : 0;
    final inflowCents = (inflowIdx >= 0 && inflowIdx < row.length)
        ? _parseAmountCents(row[inflowIdx])
        : 0;

    final int signedAmount;
    final TransactionType type;
    if (inflowCents > 0) {
      signedAmount = inflowCents;
      type = TransactionType.income;
    } else {
      signedAmount = -outflowCents.abs();
      type = TransactionType.expense;
    }

    final hash = _computeHash(date, signedAmount, payee);
    return ParsedCsvRow(
      id: 'csv_${date.millisecondsSinceEpoch}_$hash',
      date: date,
      payee: payee.isEmpty ? 'YNAB Payee' : payee,
      category: category,
      type: type,
      amountCents: signedAmount,
      notes: memo,
      dedupeHash: hash,
    );
  }

  ParsedCsvRow? _parseActualRow(
    List<String> row,
    List<String> header,
    int rowIndex,
  ) {
    final dateIdx = header.indexOf('date');
    final payeeIdx = header.indexOf('payee');
    final categoryIdx = header.indexOf('category');
    final notesIdx = header.indexOf('notes');
    final amountIdx = header.indexOf('amount');

    if (dateIdx < 0 || amountIdx < 0) return null;

    final date = _parseDate(row[dateIdx]);
    if (date == null) return null;

    final payee = (payeeIdx >= 0 && payeeIdx < row.length)
        ? row[payeeIdx].trim()
        : 'Unknown';
    final category = (categoryIdx >= 0 && categoryIdx < row.length)
        ? row[categoryIdx].trim()
        : 'General';
    final notes = (notesIdx >= 0 && notesIdx < row.length)
        ? row[notesIdx].trim()
        : null;
    final rawAmountStr = row[amountIdx];
    final isNegative = rawAmountStr.contains('-');
    final absCents = _parseAmountCents(rawAmountStr);

    final signedAmount = isNegative ? -absCents : absCents;
    final type = isNegative ? TransactionType.expense : TransactionType.income;

    final hash = _computeHash(date, signedAmount, payee);
    return ParsedCsvRow(
      id: 'csv_${date.millisecondsSinceEpoch}_$hash',
      date: date,
      payee: payee.isEmpty ? 'Actual Payee' : payee,
      category: category,
      type: type,
      amountCents: signedAmount,
      notes: notes,
      dedupeHash: hash,
    );
  }

  ParsedCsvRow? _parseCoinsRow(
    List<String> row,
    List<String> header,
    int rowIndex,
  ) {
    final dateIdx = header.indexOf('date');
    final payeeIdx = header.indexOf('payee');
    final categoryIdx = header.indexOf('category');
    final typeIdx = header.indexOf('type');
    final amountIdx = header.indexOf('amount');
    final notesIdx = header.indexOf('notes');

    if (dateIdx < 0 || amountIdx < 0) return null;

    final date = _parseDate(row[dateIdx]);
    if (date == null) return null;

    final payee = (payeeIdx >= 0 && payeeIdx < row.length)
        ? row[payeeIdx].trim()
        : 'Unknown';
    final category = (categoryIdx >= 0 && categoryIdx < row.length)
        ? row[categoryIdx].trim()
        : 'General';
    final notes = (notesIdx >= 0 && notesIdx < row.length)
        ? row[notesIdx].trim()
        : null;
    final typeStr = (typeIdx >= 0 && typeIdx < row.length)
        ? row[typeIdx].trim().toLowerCase()
        : '';
    final absCents = _parseAmountCents(row[amountIdx]);

    final isIncome = typeStr == 'income';
    final signedAmount = isIncome ? absCents : -absCents;
    final type = isIncome ? TransactionType.income : TransactionType.expense;

    final hash = _computeHash(date, signedAmount, payee);
    return ParsedCsvRow(
      id: 'csv_${date.millisecondsSinceEpoch}_$hash',
      date: date,
      payee: payee.isEmpty ? 'Payee' : payee,
      category: category,
      type: type,
      amountCents: signedAmount,
      notes: notes,
      dedupeHash: hash,
    );
  }

  ParsedCsvRow? _parseFallbackRow(
    List<String> row,
    List<String> header,
    int rowIndex,
  ) {
    if (row.length < 3) return null;
    final date = _parseDate(row[0]);
    if (date == null) return null;
    final payee = row[1].trim();
    final cents = _parseAmountCents(row.last);
    if (cents == 0) return null;

    final signedAmount = -cents;
    final hash = _computeHash(date, signedAmount, payee);
    return ParsedCsvRow(
      id: 'csv_${date.millisecondsSinceEpoch}_$hash',
      date: date,
      payee: payee.isEmpty ? 'Payee' : payee,
      category: 'General',
      type: TransactionType.expense,
      amountCents: signedAmount,
      dedupeHash: hash,
    );
  }

  DateTime? _parseDate(String raw) {
    final clean = raw.trim().replaceAll('"', '');
    // YYYY-MM-DD
    final iso = DateTime.tryParse(clean);
    if (iso != null) {
      return DateTime(iso.year, iso.month, iso.day);
    }
    // MM/DD/YYYY or DD/MM/YYYY
    final parts = clean.split(RegExp(r'[-/.]'));
    if (parts.length == 3) {
      final p1 = int.tryParse(parts[0]);
      final p2 = int.tryParse(parts[1]);
      var p3 = int.tryParse(parts[2]);
      if (p1 != null && p2 != null && p3 != null) {
        if (p3 < 100) p3 += 2000;
        // Check if YYYY/MM/DD
        if (p1 > 1000) {
          return DateTime(p1, p2, p3);
        }
        // Check if DD/MM/YYYY (common outside US) vs MM/DD/YYYY
        if (p1 > 12) {
          return DateTime(p3, p2, p1);
        }
        return DateTime(p3, p1, p2);
      }
    }
    return null;
  }

  int _parseAmountCents(String raw) {
    final clean = raw.replaceAll(RegExp(r'[^0-9.]'), '');
    if (clean.isEmpty) return 0;
    final value = double.tryParse(clean);
    if (value == null) return 0;
    return (value * 100).round();
  }

  String _computeHash(DateTime date, int amountCents, String payee) {
    final key =
        '${date.year}-${date.month}-${date.day}:$amountCents:${payee.toLowerCase().trim()}';
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  String _escapeField(String field) {
    if (field.contains(',') ||
        field.contains('"') ||
        field.contains('\n') ||
        field.contains('\r')) {
      return '"${field.replaceAll('"', '""')}"';
    }
    return field;
  }

  /// Parses CSV table handling quotes, newlines, and commas per RFC 4180.
  static List<List<String>> parseCsv(String input) {
    final rows = <List<String>>[];
    final currentField = StringBuffer();
    var currentRow = <String>[];
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final c = input[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            currentField.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          currentField.write(c);
        }
      } else {
        if (c == '"') {
          inQuotes = true;
        } else if (c == ',') {
          currentRow.add(currentField.toString().trim());
          currentField.clear();
        } else if (c == '\r') {
          // ignore CR
        } else if (c == '\n') {
          currentRow.add(currentField.toString().trim());
          currentField.clear();
          if (currentRow.any((s) => s.isNotEmpty)) {
            rows.add(currentRow);
          }
          currentRow = [];
        } else {
          currentField.write(c);
        }
      }
    }
    if (currentField.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(currentField.toString().trim());
      if (currentRow.any((s) => s.isNotEmpty)) {
        rows.add(currentRow);
      }
    }
    return rows;
  }
}
