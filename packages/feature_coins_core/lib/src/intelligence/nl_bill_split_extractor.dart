import 'package:equatable/equatable.dart';

import '../entities/group_member.dart';
import '../entities/split_entry.dart';
import '../services/quick_add_expense_parser.dart';
import '../services/split_calculator.dart';
import 'coins_extraction_schema.dart';
import 'coins_extraction_service.dart';

/// A verified, ready-to-confirm bill split draft produced from natural language.
///
/// Invariants (COINS-AI-2, #1645):
/// - Math is 100% verified code-side; no LLM calculation ever reaches the ledger directly.
/// - The sum of [splits] amounts strictly equals [totalAmountCents].
/// - Renders as a draft for explicit user confirmation before commit.
class NlSplitDraft extends Equatable {
  const NlSplitDraft({
    required this.description,
    required this.totalAmountCents,
    required this.payerId,
    required this.splits,
    this.isAiExtracted = true,
  });

  final String description;
  final int totalAmountCents;
  final String payerId;
  final List<SplitEntry> splits;
  final bool isAiExtracted;

  @override
  List<Object?> get props => [
        description,
        totalAmountCents,
        payerId,
        splits,
        isAiExtracted,
      ];
}

/// Natural language bill-split extraction engine (COINS-AI-2, #1645).
///
/// Converts utterances like "Paid 1200 for dinner, split with Sam and Alex" into
/// a structured [NlSplitDraft].
///
/// Architectural guarantees:
/// 1. Zero Hallucinated Math: The LLM only identifies the merchant/description,
///    total amount, and participants. The actual math and remainder distribution
///    are computed deterministically via [SplitCalculator].
/// 2. Code-Side Resolution: Participant names are resolved against [groupMembers]
///    using case-insensitive fuzzy matching in code, not model guessing.
/// 3. Resilient Fallback: If the LLM extraction fails or the device is on an
///    entry-level tier, execution automatically falls back to [QuickAddExpenseParser].
class NlBillSplitExtractor {
  const NlBillSplitExtractor({
    required this.extractionService,
    this.splitCalculator = const SplitCalculatorImpl(),
    this.quickAddParser = const QuickAddExpenseParser(),
  });

  final CoinsExtractionService extractionService;
  final SplitCalculator splitCalculator;
  final QuickAddExpenseParser quickAddParser;

  /// Extracts a bill split from [utterance].
  Future<NlSplitDraft> extractSplit({
    required String utterance,
    required String currentUserId,
    List<GroupMember> groupMembers = const [],
  }) async {
    final trimmed = utterance.trim();
    if (trimmed.isEmpty) {
      return NlSplitDraft(
        description: 'Expense',
        totalAmountCents: 0,
        payerId: currentUserId,
        splits: const [],
        isAiExtracted: false,
      );
    }

    if (extractionService.isAvailable) {
      final result = await extractionService.extract(
        prompt: trimmed,
        schema: CoinsExtractionSchemas.billSplit,
      );

      if (result.isSuccess && result.data != null) {
        final extracted = result.data!;
        if (extracted.totalAmountCents > 0) {
          return _buildVerifiedDraft(
            utterance: trimmed,
            extracted: extracted,
            currentUserId: currentUserId,
            groupMembers: groupMembers,
          );
        }
      }
    }

    return _fallbackRuleBased(
      utterance: trimmed,
      currentUserId: currentUserId,
      groupMembers: groupMembers,
    );
  }

  NlSplitDraft _buildVerifiedDraft({
    required String utterance,
    required ExtractedBillSplit extracted,
    required String currentUserId,
    required List<GroupMember> groupMembers,
  }) {
    var totalAmount = extracted.totalAmountCents;
    final lower = utterance.toLowerCase();
    final excludesMe = lower.contains('except me') || lower.contains('not me');

    final resolvedIds = <String>{};
    if (!excludesMe) {
      resolvedIds.add(currentUserId);
    }

    for (final participant in extracted.participants) {
      final id = _resolveMemberId(participant.name, groupMembers);
      resolvedIds.add(id);
    }

    if (resolvedIds.isEmpty) {
      resolvedIds.add(currentUserId);
    }

    final participantIdsList = resolvedIds.toList();

    // Check for "each" / "per head" multiplication
    final eachMatch = RegExp(
      r'(\d+(?:\.\d{1,2})?)\s+(?:each|per person|per head)',
      caseSensitive: false,
    ).firstMatch(utterance);
    if (eachMatch != null) {
      final unitAmount = (double.parse(eachMatch.group(1)!) * 100).round();
      if (totalAmount == unitAmount && participantIdsList.length > 1) {
        totalAmount = unitAmount * participantIdsList.length;
      }
    }

    // Check if participants provided explicit non-zero shares that sum to total
    final explicitShares = <String, int>{};
    var sharesSum = 0;
    for (final p in extracted.participants) {
      if (p.shareCents > 0) {
        final id = _resolveMemberId(p.name, groupMembers);
        explicitShares[id] = (explicitShares[id] ?? 0) + p.shareCents;
        sharesSum += p.shareCents;
      }
    }

    List<SplitEntry> splits;
    if (sharesSum == totalAmount && explicitShares.length == participantIdsList.length) {
      splits = splitCalculator.calculateExactSplit(
        sharedExpenseId: 'draft_expense',
        totalAmountCents: totalAmount,
        amounts: explicitShares,
      );
    } else {
      // Equal split by default with deterministic remainder handling
      splits = splitCalculator.calculateEqualSplit(
        sharedExpenseId: 'draft_expense',
        totalAmountCents: totalAmount,
        participantIds: participantIdsList,
      );
    }

    return NlSplitDraft(
      description: extracted.description.isNotEmpty ? extracted.description : 'Expense',
      totalAmountCents: totalAmount,
      payerId: currentUserId,
      splits: splits,
      isAiExtracted: true,
    );
  }

  NlSplitDraft _fallbackRuleBased({
    required String utterance,
    required String currentUserId,
    required List<GroupMember> groupMembers,
  }) {
    final parsed = quickAddParser.parse(utterance);
    var totalAmount = parsed?.amountCents ?? 0;
    final description = parsed?.description ?? 'Expense';
    final lower = utterance.toLowerCase();
    final excludesMe = lower.contains('except me') || lower.contains('not me');

    final resolvedIds = <String>{};
    if (!excludesMe) {
      resolvedIds.add(currentUserId);
    }

    if (parsed != null && parsed.participants.isNotEmpty) {
      for (final name in parsed.participants) {
        resolvedIds.add(_resolveMemberId(name, groupMembers));
      }
    } else {
      // Try extract names after "split with", "aur", "and", "ke saath"
      final namesMatch = RegExp(
        r'\b(?:split with|between|ke saath|with)\s+([^,\n\.]+)',
        caseSensitive: false,
      ).firstMatch(utterance);
      if (namesMatch != null) {
        final rawNames = namesMatch.group(1)!
            .replaceAll(RegExp(r'\b(?:except me|not me|monthly|recurring)\b', caseSensitive: false), '')
            .split(RegExp(r',|\band\b|\baur\b|&'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty && s.toLowerCase() != 'me');
        for (final name in rawNames) {
          resolvedIds.add(_resolveMemberId(name, groupMembers));
        }
      }
    }

    if (resolvedIds.isEmpty) {
      resolvedIds.add(currentUserId);
    }

    // Check for "each" / "per head" multiplication
    final eachMatch = RegExp(
      r'(\d+(?:\.\d{1,2})?)\s+(?:each|per person|per head)',
      caseSensitive: false,
    ).firstMatch(utterance);
    if (eachMatch != null) {
      final unitAmount = (double.parse(eachMatch.group(1)!) * 100).round();
      if (totalAmount == unitAmount && resolvedIds.length > 1) {
        totalAmount = unitAmount * resolvedIds.length;
      }
    }

    final splits = totalAmount > 0
        ? splitCalculator.calculateEqualSplit(
            sharedExpenseId: 'draft_expense',
            totalAmountCents: totalAmount,
            participantIds: resolvedIds.toList(),
          )
        : <SplitEntry>[];

    return NlSplitDraft(
      description: description,
      totalAmountCents: totalAmount,
      payerId: currentUserId,
      splits: splits,
      isAiExtracted: false,
    );
  }

  String _resolveMemberId(String name, List<GroupMember> groupMembers) {
    final normalized = name.trim().toLowerCase();
    for (final member in groupMembers) {
      if (member.displayName.trim().toLowerCase() == normalized) {
        return member.userId;
      }
    }
    // Partial prefix match
    for (final member in groupMembers) {
      final memberLower = member.displayName.trim().toLowerCase();
      if (memberLower.startsWith(normalized) || normalized.startsWith(memberLower)) {
        return member.userId;
      }
    }
    // Fallback: sanitized name identifier
    return 'user_${normalized.replaceAll(RegExp(r'\s+'), '_')}';
  }
}
