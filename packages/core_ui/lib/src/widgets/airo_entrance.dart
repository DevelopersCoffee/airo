import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/airo_motion.dart';

/// One-shot fade plus a 12 px upward slide using [AiroMotion.spatial].
class AiroEntrance extends StatefulWidget {
  const AiroEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
  });

  final Widget child;
  final Duration delay;

  @override
  State<AiroEntrance> createState() => _AiroEntranceState();
}

class _AiroEntranceState extends State<AiroEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AiroMotion.spatial,
    );
    _curve = CurvedAnimation(parent: _controller, curve: AiroMotion.emphasis);
    _opacity = Tween<double>(begin: 0, end: 1).animate(_curve);
    _slide = Tween<Offset>(
      begin: const Offset(0, 12),
      end: Offset.zero,
    ).animate(_curve);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  void _start() {
    if (!mounted) return;
    if (AiroMotion.isReduced(context)) {
      _controller.value = 1;
      return;
    }
    if (widget.delay > Duration.zero) {
      _delayTimer = Timer(widget.delay, () {
        if (!mounted) return;
        _controller.forward();
      });
      return;
    }
    _controller.forward();
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        return Opacity(
          opacity: _opacity.value,
          child: Transform.translate(offset: _slide.value, child: child),
        );
      },
      child: widget.child,
    );
  }
}
