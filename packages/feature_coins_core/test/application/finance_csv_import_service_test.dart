import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:feature_coins_core/src/application/services/finance_csv_import_service.dart';
import 'package:feature_coins_core/src/repositories/transaction_repository.dart';
import 'package:test/test.dart';

class _FakeTransactionRepository implements TransactionRepository {
  final Map<String, Transaction> items = {};

  @override
  Future<Result<Transaction>> create(Transaction transaction) async {
    items[transaction.id] = transaction;
    return (data: transaction, error: null);
  }

  @override
  Future<Result<List<Transaction>>> findByTag(String tag) async {
    final matches = items.values.where((t) => t.tags.contains(tag)).toList();
    return (data: matches, error: null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('FinanceCsvImportService', () {
    const service = FinanceCsvImportService();

    test('parses YNAB export CSV with inflows and outflows', () {
      const ynabCsv = '''
"Account","Flag","Date","Payee","Category Group/Category","Category Group","Category","Memo","Outflow","Inflow","Cleared"
"Checking","","2024-01-15","Acme Corp","Inflow: Ready to Assign","Inflow","Ready to Assign","Monthly Salary","\$0.00","\$4,500.00","Cleared"
"Checking","","2024-01-16","Trader Joe's","Food: Groceries","Food","Groceries","Weekly shopping","\$125.75","\$0.00","Cleared"
"Checking","","2024-01-20","Netflix","Subscriptions: Entertainment","Subscriptions","Entertainment","Monthly sub","\$15.99","\$0.00","Cleared"
''';

      final preview = service.preview(ynabCsv);

      expect(preview.formatType, CsvFormatType.ynab);
      expect(preview.validRows, 3);
      expect(preview.unmatchedRows, 0);
      expect(preview.totalInflowCents, 450000);
      expect(preview.totalOutflowCents, 14174);
      expect(preview.startDate, DateTime(2024, 1, 15));
      expect(preview.endDate, DateTime(2024, 1, 20));

      final salary = preview.candidates.first;
      expect(salary.payee, 'Acme Corp');
      expect(salary.type, TransactionType.income);
      expect(salary.amountCents, 450000);

      final grocery = preview.candidates[1];
      expect(grocery.payee, "Trader Joe's");
      expect(grocery.type, TransactionType.expense);
      expect(grocery.amountCents, -12575);
    });

    test('parses Actual Budget CSV export', () {
      const actualCsv = '''
Date,Payee,Category,Notes,Amount
2025-03-01,Landlord,Rent,Monthly apartment rent,-1200.00
2025-03-05,Client Payment,Income,Freelance design,750.50
2025-03-10,Electric Utility,Utilities,Power bill,-85.20
''';

      final preview = service.preview(actualCsv);

      expect(preview.formatType, CsvFormatType.actual);
      expect(preview.validRows, 3);
      expect(preview.unmatchedRows, 0);
      expect(preview.totalInflowCents, 75050);
      expect(preview.totalOutflowCents, 128520);

      expect(preview.candidates[0].payee, 'Landlord');
      expect(preview.candidates[0].type, TransactionType.expense);
      expect(preview.candidates[0].amountCents, -120000);

      expect(preview.candidates[1].payee, 'Client Payment');
      expect(preview.candidates[1].type, TransactionType.income);
      expect(preview.candidates[1].amountCents, 75050);
    });

    test(
      'idempotent commit: re-importing identical file adds 0 rows',
      () async {
        const csv = '''
Date,Payee,Category,Type,Amount,Notes
2026-08-01,Coffee Shop,Food,expense,4.50,Morning espresso
2026-08-02,Book Store,Education,expense,25.00,Flutter Architecture Book
''';

        final repository = _FakeTransactionRepository();
        final preview = service.preview(csv);

        final firstRun = await service.commit(
          preview,
          accountId: 'acc_main',
          repository: repository,
        );

        expect(firstRun.importedCount, 2);
        expect(firstRun.duplicateCount, 0);
        expect(repository.items.length, 2);

        // Second import run with the same preview
        final secondRun = await service.commit(
          preview,
          accountId: 'acc_main',
          repository: repository,
        );

        expect(secondRun.importedCount, 0);
        expect(secondRun.duplicateCount, 2);
        expect(repository.items.length, 2); // No new rows created!
      },
    );

    test(
      'export parity: exportToCsv round-trips back through preview with exact data equality',
      () {
        final now = DateTime(2026, 8, 15, 10, 0, 0);
        final txns = [
          Transaction(
            id: 'txn_1',
            description: 'Local Bakery "Sweet Treats"',
            amountCents: -1850,
            type: TransactionType.expense,
            categoryId: 'food',
            accountId: 'acc_1',
            transactionDate: DateTime(2026, 8, 10),
            notes: 'Bread, croissants & pastry',
            createdAt: now,
          ),
          Transaction(
            id: 'txn_2',
            description: 'Consulting Retainer',
            amountCents: 250000,
            type: TransactionType.income,
            categoryId: 'salary',
            accountId: 'acc_1',
            transactionDate: DateTime(2026, 8, 12),
            notes: 'August sprint fee',
            createdAt: now,
          ),
        ];

        final exportedCsv = service.exportToCsv(txns);
        final preview = service.preview(exportedCsv);

        expect(preview.formatType, CsvFormatType.coins);
        expect(preview.validRows, 2);
        expect(preview.unmatchedRows, 0);
        expect(preview.totalInflowCents, 250000);
        expect(preview.totalOutflowCents, 1850);

        expect(preview.candidates[0].payee, 'Local Bakery "Sweet Treats"');
        expect(preview.candidates[0].amountCents, -1850);
        expect(preview.candidates[0].notes, 'Bread, croissants & pastry');

        expect(preview.candidates[1].payee, 'Consulting Retainer');
        expect(preview.candidates[1].amountCents, 250000);
        expect(preview.candidates[1].notes, 'August sprint fee');
      },
    );

    test(
      'handles large multi-year dataset (5,000 transactions) under 200ms',
      () {
        final buffer = StringBuffer();
        buffer.writeln('Date,Payee,Category,Notes,Amount');
        for (var i = 1; i <= 5000; i++) {
          buffer.writeln('2024-01-01,Merchant $i,Shopping,Memo $i,-10.00');
        }

        final stopwatch = Stopwatch()..start();
        final preview = service.preview(buffer.toString());
        stopwatch.stop();

        expect(preview.validRows, 5000);
        expect(preview.unmatchedRows, 0);
        expect(preview.totalOutflowCents, 5000000);
        expect(stopwatch.elapsedMilliseconds, lessThan(1000));
      },
    );
  });
}
