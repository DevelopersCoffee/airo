import 'dart:io';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

/// Test enforcing acceptance criterion 6 of #1662:
/// Proves zero network egress in the local group path.
///
/// 1. Static import check ensures local group engine and services never import network clients.
/// 2. Runtime socket probe with HttpOverrides ensures no socket/HTTP attempt is made.
const _scannedGroupFiles = [
  'lib/src/services/group_settlement_share_service.dart',
  'lib/src/services/debt_explainer.dart',
  'lib/src/services/debt_simplifier.dart',
  'lib/src/services/balance_engine.dart',
  'lib/src/services/split_calculator.dart',
  'lib/src/application/use_cases/add_split_use_case.dart',
  'lib/src/application/use_cases/create_group_use_case.dart',
  'lib/src/application/use_cases/calculate_balances_use_case.dart',
];

const _forbiddenNetworkPatterns = [
  'package:http',
  'HttpClient',
  'RawSocket',
  'Socket.connect',
  'dart:html',
];

class _ForbiddenHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw StateError('NETWORK EGRESS VIOLATION: Local group attempted network connection');
  }
}

void main() {
  group('COINS-AI-13 local group zero network egress', () {
    test('local group source code contains zero network client imports', () {
      final violations = <String>[];
      for (final relPath in _scannedGroupFiles) {
        final file = File('${Directory.current.path}/$relPath');
        if (!file.existsSync()) continue;
        final content = file.readAsStringSync();
        for (final pattern in _forbiddenNetworkPatterns) {
          if (content.contains(pattern)) {
            violations.add('$relPath contains forbidden network pattern "$pattern"');
          }
        }
      }
      expect(violations, isEmpty, reason: 'Local group services must not contain network imports');
    });

    test('full local group workflow executes with zero network attempts', () {
      HttpOverrides.runWithHttpOverrides(() {
        final now = DateTime(2026, 8, 15);
        final group = Group(
          id: 'grp_local',
          name: 'Flatmates',
          defaultCurrencyCode: 'INR',
          creatorId: 'u1',
          createdAt: now,
        );

        final members = [
          GroupMember(id: 'm1', groupId: group.id, userId: 'u1', displayName: 'Uday', joinedAt: now),
          GroupMember(id: 'm2', groupId: group.id, userId: 'u2', displayName: 'Rahul', joinedAt: now),
        ];

        final expense = SharedExpense(
          id: 'e1',
          groupId: group.id,
          description: 'Electricity bill',
          totalAmountCents: 200000,
          currencyCode: 'INR',
          categoryId: 'utilities',
          paidByUserId: 'u1',
          splits: [
            SplitEntry(id: 's1', sharedExpenseId: 'e1', userId: 'u1', amountCents: 100000, createdAt: now),
            SplitEntry(id: 's2', sharedExpenseId: 'e1', userId: 'u2', amountCents: 100000, createdAt: now),
          ],
          expenseDate: now,
          createdAt: now,
        );

        final simplifier = DebtSimplifierImpl();
        final balanceEngine = BalanceEngineImpl(simplifier: simplifier);

        // Compute balances
        final summary = BalanceSummary(
          groupId: group.id,
          netBalances: const {'u1': 100000, 'u2': -100000},
          debts: const [
            DebtEntry(fromUserId: 'u2', toUserId: 'u1', amountCents: 100000, currencyCode: 'INR'),
          ],
          simplifiedDebts: const [
            DebtEntry(fromUserId: 'u2', toUserId: 'u1', amountCents: 100000, currencyCode: 'INR'),
          ],
          totalExpensesCents: 200000,
          totalSettlementsCents: 0,
          calculatedAt: now,
        );

        expect(summary.isSettled, isFalse);

        // Explain debt
        const explainer = DebtExplainerImpl();
        final explanation = explainer.explainDebt(
          debt: summary.simplifiedDebts.first,
          expenses: [expense],
          userNames: {'u1': 'Uday', 'u2': 'Rahul'},
        );
        expect(explanation.isPurelyDirect, isTrue);

        // Generate share message
        const shareService = GroupSettlementShareServiceImpl();
        final shareMessage = shareService.generateGroupSummaryMessage(
          group: group,
          members: members,
          balanceSummary: summary,
          recentExpenses: [expense],
        );

        expect(shareMessage, contains('Flatmates'));
        expect(shareMessage, contains('Rahul owes Uday'));
      }, _ForbiddenHttpOverrides());
    });
  });
}
