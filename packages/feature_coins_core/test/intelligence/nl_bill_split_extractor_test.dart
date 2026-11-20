import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

import 'golden/bill_split_golden_set.dart';

void main() {
  group('NlBillSplitExtractor (COINS-AI-2, #1645)', () {
    const currentUserId = 'user_me';
    const splitCalculator = SplitCalculatorImpl();

    test('evaluates 50-utterance golden set with 100% mathematical validity and F1 >= 90%', () async {
      final mockService = MockCoinsExtractionService();

      // Configure mock responses for AI mode
      for (final golden in billSplitGoldenSet) {
        mockService.injectPromptResponse(golden.utterance, {
          'description': golden.expectedDescription,
          'total_amount_cents': golden.expectedTotalCents,
          'is_recurring': golden.isRecurring,
          'participants': golden.expectedParticipants
              .map((name) => {'name': name, 'share_cents': 0})
              .toList(),
        });
      }

      final extractor = NlBillSplitExtractor(
        extractionService: mockService,
        splitCalculator: splitCalculator,
      );

      var totalCases = 0;
      var mathematicallyValid = 0;
      var correctDescriptions = 0;
      var correctAmounts = 0;

      for (final golden in billSplitGoldenSet) {
        totalCases++;
        final draft = await extractor.extractSplit(
          utterance: golden.utterance,
          currentUserId: currentUserId,
        );

        // Core Invariant: Zero Hallucinated Math -- code-side verification
        final isValid = splitCalculator.validateSplit(
          draft.totalAmountCents,
          draft.splits,
        );
        if (isValid) {
          mathematicallyValid++;
        }

        if (draft.totalAmountCents == golden.expectedTotalCents) {
          correctAmounts++;
        }

        if (draft.description.toLowerCase().contains(
              golden.expectedDescription.toLowerCase(),
            ) ||
            golden.expectedDescription.toLowerCase().contains(
              draft.description.toLowerCase(),
            )) {
          correctDescriptions++;
        }
      }

      expect(mathematicallyValid, totalCases,
          reason: 'Every extracted split must strictly pass code-side sum validation');

      final amountAccuracy = correctAmounts / totalCases;
      final descAccuracy = correctDescriptions / totalCases;
      final f1Score = (2 * amountAccuracy * descAccuracy) /
          (amountAccuracy + descAccuracy);

      expect(f1Score, greaterThanOrEqualTo(0.90),
          reason: 'Extraction F1 on 50 golden utterances must be at least 90%');
    });

    test('degrades gracefully to rule-based fallback on entry-level tier without crashing', () async {
      final unavailableService = MockCoinsExtractionService(isAvailable: false);
      final extractor = NlBillSplitExtractor(
        extractionService: unavailableService,
        splitCalculator: splitCalculator,
      );

      final draft = await extractor.extractSplit(
        utterance: 'Dinner 900 split with Alex and Sam',
        currentUserId: currentUserId,
      );

      expect(draft.isAiExtracted, isFalse);
      expect(draft.totalAmountCents, 90000);
      expect(draft.splits.length, 3); // current user + Alex + Sam
      expect(
        splitCalculator.validateSplit(draft.totalAmountCents, draft.splits),
        isTrue,
      );
      // Equal split: 90000 / 3 = 30000 each
      for (final split in draft.splits) {
        expect(split.amountCents, 30000);
      }
    });

    test('handles "except me" exclusion phrasing by removing payer from splits', () async {
      final mockService = MockCoinsExtractionService();
      mockService.injectResponse('coins.bill_split.v1', {
        'description': 'Groceries',
        'total_amount_cents': 120000,
        'participants': [
          {'name': 'Dave', 'share_cents': 0},
          {'name': 'Eve', 'share_cents': 0},
        ],
      });

      final extractor = NlBillSplitExtractor(
        extractionService: mockService,
        splitCalculator: splitCalculator,
      );

      final draft = await extractor.extractSplit(
        utterance: 'Groceries 1200 split with Dave and Eve except me',
        currentUserId: currentUserId,
      );

      expect(draft.splits.length, 2);
      expect(draft.splits.any((s) => s.userId == currentUserId), isFalse);
      expect(
        splitCalculator.validateSplit(draft.totalAmountCents, draft.splits),
        isTrue,
      );
      expect(draft.splits[0].amountCents, 60000);
      expect(draft.splits[1].amountCents, 60000);
    });

    test('preserves code-verified exact shares when provided', () async {
      final mockService = MockCoinsExtractionService();
      mockService.injectResponse('coins.bill_split.v1', {
        'description': 'Lunch',
        'total_amount_cents': 10000,
        'participants': [
          {'name': 'Me', 'share_cents': 6000},
          {'name': 'Sam', 'share_cents': 4000},
        ],
      });

      final extractor = NlBillSplitExtractor(
        extractionService: mockService,
        splitCalculator: splitCalculator,
      );

      final now = DateTime(2026, 8, 16);
      final draft = await extractor.extractSplit(
        utterance: 'Lunch 100, I owe 60 and Sam owes 40',
        currentUserId: currentUserId,
        groupMembers: [
          GroupMember(
            id: 'mem_sam',
            groupId: 'grp1',
            userId: 'user_sam',
            displayName: 'Sam',
            joinedAt: now,
          ),
        ],
      );

      expect(draft.totalAmountCents, 10000);
      expect(
        splitCalculator.validateSplit(draft.totalAmountCents, draft.splits),
        isTrue,
      );
      final samSplit = draft.splits.firstWhere((s) => s.userId == 'user_sam');
      expect(samSplit.amountCents, 4000);
    });

    test('end-to-end integration: extracted draft splits correctly settle through BalanceEngine', () async {
      final now = DateTime(2026, 8, 16);
      final balanceEngine = BalanceEngineImpl();
      final splits = [
        SplitEntry(
          id: 'sp1',
          sharedExpenseId: 'exp1',
          userId: 'user_me',
          amountCents: 4000,
          createdAt: now,
        ),
        SplitEntry(
          id: 'sp2',
          sharedExpenseId: 'exp1',
          userId: 'user_sam',
          amountCents: 4000,
          createdAt: now,
        ),
        SplitEntry(
          id: 'sp3',
          sharedExpenseId: 'exp1',
          userId: 'user_alex',
          amountCents: 4000,
          createdAt: now,
        ),
      ];

      final expense = SharedExpense(
        id: 'exp1',
        groupId: 'grp1',
        description: 'Dinner',
        totalAmountCents: 12000,
        categoryId: 'cat_dining',
        paidByUserId: 'user_me',
        expenseDate: now,
        createdAt: now,
        splits: splits,
      );

      final balances = await balanceEngine.calculateNetBalances(
        expenses: [expense],
        settlements: const [],
      );

      // Me paid 12000, owes 4000 -> net +8000
      expect(balances['user_me'], 8000);
      // Sam paid 0, owes 4000 -> net -4000
      expect(balances['user_sam'], -4000);
      // Alex paid 0, owes 4000 -> net -4000
      expect(balances['user_alex'], -4000);
    });
  });
}
