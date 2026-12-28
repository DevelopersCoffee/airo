import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:platform_channels/platform_channels.dart';

import '../../product_identity.dart';

/// Loading state shown while a channel list or a stream is being resolved.
///
/// When [channel] is known, its logo is shown above the progress bar. When
/// [ready] flips from `false` to `true` (the stream has started), the logo
/// plays a short zoom-out/fade-out transition rather than disappearing
/// abruptly.
class TvLoadingScreen extends StatefulWidget {
  const TvLoadingScreen({
    super.key,
    this.message = 'Loading...',
    this.progressText,
    this.progress,
    this.channel,
    this.ready = false,
  });

  /// What is loading (playlist, stream, …). Always shown.
  final String message;

  /// Optional count/percent copy when the existing load state already knows it.
  final String? progressText;

  /// Optional determinate fraction in `0..1` when known; otherwise indefinite.
  final double? progress;

  /// The channel this loading screen is loading, if known. Null shows a
  /// wordmark-only state (e.g. the channel list itself is still loading).
  final IPTVChannel? channel;

  /// Whether the stream has finished loading. Flipping this from `false` to
  /// `true` triggers the zoom-out/fade completion transition.
  final bool ready;

  static const Duration _transitionDuration = Duration(milliseconds: 350);

  @override
  State<TvLoadingScreen> createState() => _TvLoadingScreenState();
}

class _TvLoadingScreenState extends State<TvLoadingScreen>
    with TickerProviderStateMixin {
  late AnimationController _controller;
  late CurvedAnimation _scaleCurve;
  late CurvedAnimation _opacityCurve;
  late Animation<double> _scale;
  late Animation<double> _opacity;

  late final AnimationController _pulseController;
  late final CurvedAnimation _pulseCurve;
  late final Animation<double> _pulseOpacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: TvLoadingScreen._transitionDuration,
    );
    _scaleCurve = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    _opacityCurve = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    _scale = Tween<double>(begin: 1, end: 0.6).animate(_scaleCurve);
    _opacity = Tween<double>(begin: 1, end: 0).animate(_opacityCurve);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _pulseCurve = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    );
    _pulseOpacity = Tween<double>(begin: 0.55, end: 1).animate(_pulseCurve);

    if (widget.ready) {
      // Started already-ready (e.g. hot-restored mid-flow): jump to the end
      // state rather than animating from a fresh mount.
      _controller.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AiroMotion.isReduced(context)) {
      _pulseController.stop();
      _pulseController.value = 1;
    } else if (!_pulseController.isAnimating && !widget.ready) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant TvLoadingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.channel?.id != oldWidget.channel?.id) {
      // A new channel supersedes whatever transition was in flight for the
      // old one. The ready-transition controller is stopped and rewound here,
      // then re-driven from the new channel's `ready` state.
      _controller
        ..stop()
        ..reset();
      if (widget.ready) {
        _pulseController.stop();
        _controller.forward();
      } else if (!AiroMotion.isReduced(context)) {
        _pulseController.repeat(reverse: true);
      }
      return;
    }

    if (!oldWidget.ready && widget.ready) {
      _pulseController.stop();
      _controller.forward(from: 0);
    } else if (oldWidget.ready && !widget.ready) {
      _controller.reset();
      if (!AiroMotion.isReduced(context)) {
        _pulseController.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    _scaleCurve.dispose();
    _opacityCurve.dispose();
    _controller.dispose();
    _pulseCurve.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final channel = widget.channel;
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Theme.of(context).scaffoldBackgroundColor, colors.surface],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: Listenable.merge([_controller, _pulseController]),
              builder: (context, child) {
                return FadeTransition(
                  key: const ValueKey('tv-loading-screen-logo-fade'),
                  opacity: _opacity,
                  child: Transform.scale(
                    key: const ValueKey('tv-loading-screen-logo-transform'),
                    scale: _scale.value,
                    child: Opacity(
                      opacity: widget.ready ? 1 : _pulseOpacity.value,
                      child: child,
                    ),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: channel != null
                    ? Column(
                        children: [
                          SizedBox(
                            width: 220,
                            height: 110,
                            child: AiroChannelArtwork(
                              logoUrl: channel.effectiveLogoUrl,
                              name: channel.name,
                              showBackground: false,
                            ),
                          ),
                          const SizedBox(height: AiroSpacing.md),
                          Text(
                            channel.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(color: colors.onSurface),
                          ),
                        ],
                      )
                    : Text(
                        TvStoreProduct.displayName,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              color: colors.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
              ),
            ),
            SizedBox(
              width: 220,
              child: LinearProgressIndicator(
                value:
                    widget.progress != null &&
                        widget.progress! >= 0 &&
                        widget.progress! <= 1
                    ? widget.progress
                    : null,
                minHeight: 3,
                backgroundColor: colors.onSurface.withValues(alpha: 0.12),
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              widget.message,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            if (widget.progressText != null &&
                widget.progressText!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                widget.progressText!,
                key: const ValueKey('tv-loading-screen-progress'),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: Colors.white54),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
