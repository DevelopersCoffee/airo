import 'package:core_ui/core_ui.dart';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:flutter/material.dart';

/// Surface 4: Digest Card (COINS-AI-10, #1649).
///
/// Weekly/monthly financial summary card. Descriptive only — never prescriptive
/// ("your Netflix went up 100", never "consider cancelling").
///
/// Guardrails:
/// - Tone is strictly descriptive; no financial advice.
/// - Footer carries persistent disclaimer:
///   "Based on your on-device transaction history — not financial advice".
/// - Non-happy state: shows "Not enough history yet" card rather than an empty
///   digest or a broken spinner.
/// - Trust cues: on-device badge (`100% on-device`).
class CoinsDigestCard extends StatelessWidget {
  const CoinsDigestCard({
    super.key,
    this.subscriptions = const [],
    this.anomalies = const [],
    this.isPro = true,
    this.onUpgradeTapped,
    this.formatCents,
  });

  /// Detected recurring subscriptions inferred from on-device history.
  final List<DetectedSubscription> subscriptions;

  /// Detected spending anomalies (price increases/decreases/spikes).
  final List<SpendingAnomaly> anomalies;

  /// Whether the user holds the Coins intelligence Pro entitlement.
  final bool isPro;

  /// Callback when the Pro badge is tapped.
  final VoidCallback? onUpgradeTapped;

  /// Optional currency formatter function; falls back to simple integer formatting.
  final String Function(int cents)? formatCents;

  String _format(int cents) {
    if (formatCents != null) {
      return formatCents!(cents);
    }
    final dollars = (cents.abs() / 100).toStringAsFixed(2);
    final sign = cents < 0 ? '-' : '';
    return '$sign\$$dollars';
  }

  String _formatAnomaly(SpendingAnomaly anomaly) {
    final merchant = anomaly.transaction.description;
    switch (anomaly.type) {
      case SpendingAnomalyType.priceIncrease:
        return '$merchant rose by ${_format(anomaly.deltaCents)} (+${anomaly.deltaPercent.toStringAsFixed(0)}%)';
      case SpendingAnomalyType.priceDecrease:
        return '$merchant dropped by ${_format(anomaly.deltaCents.abs())} (${anomaly.deltaPercent.toStringAsFixed(0)}%)';
      case SpendingAnomalyType.newMerchantSpike:
        return 'First charge at $merchant for ${_format(anomaly.transaction.amountCents)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasContent = subscriptions.isNotEmpty || anomalies.isNotEmpty;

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
                    'Finance digest',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (!isPro) ...[
                  InkWell(
                    onTap: onUpgradeTapped,
                    borderRadius: BorderRadius.circular(9999),
                    child: const AiroBadge.pro(),
                  ),
                  const SizedBox(width: AiroSpacing.xs),
                ],
                const AiroBadge(
                  label: '100% on-device',
                  variant: AiroBadgeVariant.neutral,
                  size: AiroBadgeSize.sm,
                ),
              ],
            ),
            const SizedBox(height: AiroSpacing.sm),
            if (!hasContent) ...[
              Container(
                width: double.infinity,
                padding: AiroSpacing.paddingMd,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Not enough history yet',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AiroSpacing.xs),
                    Text(
                      'As transactions are recorded, your on-device digest will highlight recurring expenses and spending shifts.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              if (anomalies.isNotEmpty) ...[
                Text(
                  'Spending alerts',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: AiroSpacing.xs),
                for (final anomaly in anomalies.take(3))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.trending_up, size: 16),
                        const SizedBox(width: AiroSpacing.xs),
                        Expanded(
                          child: Text(
                            _formatAnomaly(anomaly),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: AiroSpacing.sm),
              ],
              if (subscriptions.isNotEmpty) ...[
                Text(
                  'Recurring charges',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: AiroSpacing.xs),
                for (final sub in subscriptions.take(3))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${sub.merchantLabel} (${sub.cycle.name})',
                            style: theme.textTheme.bodySmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          _format(sub.currentAmountCents),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
            const SizedBox(height: AiroSpacing.md),
            const Divider(height: 1),
            const SizedBox(height: AiroSpacing.xs),
            Text(
              'Based on your on-device transaction history — not financial advice',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 10,
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
