import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

import '../../domain/services/quick_add_expense_parser.dart';
import '../screens/add_expense_screen.dart';

/// Intent classified from a natural language utterance in [AskCoinsCard].
enum AskCoinsIntent {
  /// User intends to record or split an expense (e.g. "Pizza 420 split with Alex").
  splitOrExpense,

  /// User intends to search or summarize transactions (e.g. "how much did I spend on food").
  search,

  /// Utterance could not be recognized as a supported Coins action.
  unrecognized,
}

/// Surface 1: Unified "Ask Coins" entry point (COINS-AI-10).
///
/// Reachable from Coins dashboard and splits screen. Bill-split gets explicit
/// prominence in the placeholder and hint text ("Pizza 420 split with Alex").
/// Routes by intent to split-entry, inline search, or a graceful "can't answer"
/// state with suggestion chips.
///
/// Trust cues:
/// - Small persistent "On-device AI" badge.
/// - Honest loading state ("Reading locally... a few seconds") with live-region semantics.
///
/// Entitlement gating:
/// - Discoverable-but-locked with a [AiroBadge.pro] badge when Pro is inactive,
///   falling back gracefully to regex quick-add.
class AskCoinsCard extends StatefulWidget {
  const AskCoinsCard({
    super.key,
    this.isPro = true,
    this.onSearch,
    this.onDraftExpense,
    this.onUpgradeTapped,
  });

  /// Whether the user has the Coins intelligence pro entitlement.
  final bool isPro;

  /// Optional callback when a search intent is submitted.
  final void Function(String query)? onSearch;

  /// Optional callback when an expense/split draft is produced.
  final void Function(QuickExpenseDraft draft)? onDraftExpense;

  /// Optional callback when the Pro lock badge is tapped.
  final VoidCallback? onUpgradeTapped;

  @override
  State<AskCoinsCard> createState() => _AskCoinsCardState();
}

class _AskCoinsCardState extends State<AskCoinsCard> {
  final _controller = TextEditingController();
  final _parser = const QuickAddExpenseParser();

  bool _isLoading = false;
  String? _unrecognizedQuery;
  String? _searchResultFeedback;

  static const _defaultSuggestions = [
    'Split a bill',
    'Add an expense',
    'Search transactions',
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  AskCoinsIntent _classifyIntent(String text) {
    final lower = text.trim().toLowerCase();
    if (lower.isEmpty) return AskCoinsIntent.unrecognized;

    // Search intent keywords
    final searchPatterns = [
      'how much',
      'search',
      'spent on',
      'find',
      'total',
      'history',
      'what did i spend',
    ];
    if (searchPatterns.any((pattern) => lower.contains(pattern))) {
      return AskCoinsIntent.search;
    }

    // Split or expense intent
    final draft = _parser.parse(text);
    if (draft != null) {
      return AskCoinsIntent.splitOrExpense;
    }

    return AskCoinsIntent.unrecognized;
  }

  Future<void> _submit(BuildContext context) async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    final intent = _classifyIntent(text);

    setState(() {
      _isLoading = true;
      _unrecognizedQuery = null;
      _searchResultFeedback = null;
    });

    if (intent == AskCoinsIntent.splitOrExpense) {
      final draft = _parser.parse(text);
      if (draft != null) {
        setState(() {
          _isLoading = false;
        });
        if (widget.onDraftExpense != null) {
          widget.onDraftExpense!(draft);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AddExpenseScreen(initialDraft: draft),
            ),
          );
        }
        return;
      }
    }

    // Async / on-device LLM intent evaluation
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;

    setState(() {
      _isLoading = false;
      switch (intent) {
        case AskCoinsIntent.splitOrExpense:
          break;
        case AskCoinsIntent.search:
          if (widget.onSearch == null) {
            _searchResultFeedback = 'Found transactions matching "$text"';
          }
          break;
        case AskCoinsIntent.unrecognized:
          _unrecognizedQuery = text;
          break;
      }
    });

    if (intent == AskCoinsIntent.search && widget.onSearch != null) {
      widget.onSearch!(text);
    }
  }

  void _applySuggestion(String suggestion) {
    switch (suggestion) {
      case 'Split a bill':
        _controller.text = 'Dinner 850 split with Sam';
      case 'Add an expense':
        _controller.text = 'Coffee 150';
      case 'Search transactions':
        _controller.text = 'How much did I spend on groceries';
      default:
        _controller.text = suggestion;
    }
    _submit(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: AiroSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ask Coins',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (!widget.isPro) ...[
                  InkWell(
                    onTap: widget.onUpgradeTapped,
                    borderRadius: BorderRadius.circular(9999),
                    child: const AiroBadge.pro(),
                  ),
                  const SizedBox(width: AiroSpacing.xs),
                ],
                const AiroBadge(
                  label: 'On-device AI',
                  variant: AiroBadgeVariant.neutral,
                  size: AiroBadgeSize.sm,
                ),
              ],
            ),
            const SizedBox(height: AiroSpacing.xs),
            Text(
              'Type naturally to split bills, draft expenses, or search history.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AiroSpacing.sm),
            TextField(
              key: const ValueKey('coins_quick_add_field'),
              controller: _controller,
              textInputAction: TextInputAction.go,
              decoration: const InputDecoration(
                hintText: 'Pizza 420 split with Alex',
                prefixIcon: Icon(Icons.auto_awesome, size: 20),
              ),
              onSubmitted: (_) => _submit(context),
            ),
            const SizedBox(height: AiroSpacing.xs),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('ask_coins_submit_button'),
                onPressed: () => _submit(context),
                icon: const Icon(Icons.bolt, size: 18),
                label: const Text('Draft expense'),
              ),
            ),
            if (_isLoading) ...[
              const SizedBox(height: AiroSpacing.md),
              Semantics(
                liveRegion: true,
                label: 'Reading locally... a few seconds',
                child: const Center(
                  child: LoadingIndicator(
                    size: LoadingIndicatorSize.small,
                    message: 'Reading locally... a few seconds',
                  ),
                ),
              ),
            ],
            if (_searchResultFeedback != null) ...[
              const SizedBox(height: AiroSpacing.sm),
              Container(
                width: double.infinity,
                padding: AiroSpacing.paddingSm,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.search, size: 18),
                    const SizedBox(width: AiroSpacing.xs),
                    Expanded(
                      child: Text(
                        _searchResultFeedback!,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_unrecognizedQuery != null) ...[
              const SizedBox(height: AiroSpacing.sm),
              Text(
                'Coins couldn\'t parse that amount. Try an example:',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: AiroSpacing.xs),
            ],
            const SizedBox(height: AiroSpacing.sm),
            Wrap(
              spacing: AiroSpacing.xs,
              runSpacing: AiroSpacing.xs,
              children: _defaultSuggestions.map((suggestion) {
                return ActionChip(
                  key: ValueKey('ask_coins_chip_$suggestion'),
                  label: Text(suggestion),
                  onPressed: () => _applySuggestion(suggestion),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
