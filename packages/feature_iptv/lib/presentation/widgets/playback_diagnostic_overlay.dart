import 'package:flutter/material.dart';
import 'package:platform_player/platform_player.dart';

/// TV-safe playback failure/recovery overlay (CV-001 AUTO-003 / #2160).
///
/// Renders the plain-language explanation (and optional cause label),
/// reconnect progress for retryable failures, and — only when [showDetail]
/// is set — the raw/technical detail line for support.
class PlaybackDiagnosticOverlay extends StatelessWidget {
  const PlaybackDiagnosticOverlay({
    super.key,
    required this.diagnostic,
    this.plainMessage,
    this.causeLabel,
    this.rawError,
    this.retryAttempt,
    this.maxRetryAttempts,
    this.showDetail = false,
  });

  final AiroPlaybackDiagnostic diagnostic;

  /// Preferred user-facing copy from [AiroPlaybackErrorClassifier].
  /// Falls back to [AiroPlaybackDiagnostic.userMessage] when null.
  final String? plainMessage;

  /// Coarse blame label (`playlist/source`, `network`, `device`, …).
  final String? causeLabel;

  /// Original player error preserved for the Details expansion.
  final String? rawError;

  /// 1-based attempt currently in flight, when a retry is scheduled.
  final int? retryAttempt;

  final int? maxRetryAttempts;

  final bool showDetail;

  bool get _isReconnecting => diagnostic.retryEligible && retryAttempt != null;

  String get _message => plainMessage ?? diagnostic.userMessage;

  String? get _detailText {
    final raw = rawError?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return diagnostic.technicalDetail;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = _detailText;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isReconnecting)
                const SizedBox(
                  width: 36,
                  height: 36,
                  child: CircularProgressIndicator(strokeWidth: 3),
                )
              else
                Icon(
                  diagnostic.severity == AiroPlaybackDiagnosticSeverity.fatal
                      ? Icons.error_outline_rounded
                      : Icons.wifi_tethering_error_rounded,
                  size: 44,
                  color: theme.colorScheme.error,
                ),
              if (causeLabel != null && causeLabel!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Likely cause: $causeLabel',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: Colors.white70,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                _message,
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: Colors.white,
                ),
              ),
              if (_isReconnecting && maxRetryAttempts != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Attempt $retryAttempt of $maxRetryAttempts',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white70,
                  ),
                ),
              ],
              if (showDetail && detail != null) ...[
                const SizedBox(height: 12),
                Text(
                  detail,
                  key: const ValueKey('playback-error-raw-detail'),
                  textAlign: TextAlign.center,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white54,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
