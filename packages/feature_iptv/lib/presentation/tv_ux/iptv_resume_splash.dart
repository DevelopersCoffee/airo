import 'dart:async';

import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

import '../../product_identity.dart';

class IptvResumeSplash extends StatefulWidget {
  const IptvResumeSplash({
    super.key,
    required this.playbackReady,
    required this.onFinished,
    this.onSkipped,
    this.minDisplay = const Duration(milliseconds: 500),
    this.maxDisplay = const Duration(seconds: 2),
  });

  final bool playbackReady;
  final VoidCallback onFinished;
  final VoidCallback? onSkipped;
  final Duration minDisplay;
  final Duration maxDisplay;

  @override
  State<IptvResumeSplash> createState() => _IptvResumeSplashState();
}

class _IptvResumeSplashState extends State<IptvResumeSplash>
    with SingleTickerProviderStateMixin {
  Timer? _minTimer;
  Timer? _capTimer;
  var _minElapsed = false;
  var _finished = false;

  late final AnimationController _pulseController;
  late final CurvedAnimation _pulseCurve;
  late final Animation<double> _pulseOpacity;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _pulseCurve = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    );
    _pulseOpacity = Tween<double>(begin: 0.55, end: 1).animate(_pulseCurve);

    _minTimer = Timer(widget.minDisplay, () {
      _minElapsed = true;
      _finishIfReady();
    });
    _capTimer = Timer(widget.maxDisplay, _finish);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AiroMotion.isReduced(context)) {
      _pulseController.stop();
      _pulseController.value = 1;
    } else if (!_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(IptvResumeSplash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playbackReady && !oldWidget.playbackReady) _finishIfReady();
  }

  void _finishIfReady() {
    if (_minElapsed && widget.playbackReady) _finish();
  }

  void _finish({bool skipped = false}) {
    if (_finished) return;
    _finished = true;
    _minTimer?.cancel();
    _capTimer?.cancel();
    if (skipped && widget.onSkipped != null) {
      widget.onSkipped!();
    } else {
      widget.onFinished();
    }
  }

  @override
  void dispose() {
    _minTimer?.cancel();
    _capTimer?.cancel();
    _pulseCurve.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        _finish(skipped: true);
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _finish(skipped: true),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Theme.of(context).scaffoldBackgroundColor,
                colors.surface,
              ],
            ),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: _pulseOpacity,
                  builder: (context, child) =>
                      Opacity(opacity: _pulseOpacity.value, child: child),
                  child: Text(
                    TvStoreProduct.displayName,
                    style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: 220,
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    backgroundColor: colors.onSurface.withValues(alpha: 0.12),
                    color: colors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
