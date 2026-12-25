import 'package:flutter/material.dart';

import '../theme/airo_motion.dart';

/// Owns a single opacity pulse (0.45 → 0.9, 900 ms, reversing) shared by
/// descendant [AiroSkeletonBox] widgets. Static when motion is reduced.
class AiroSkeletonPulse extends StatefulWidget {
  const AiroSkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  State<AiroSkeletonPulse> createState() => _AiroSkeletonPulseState();
}

class _AiroSkeletonPulseState extends State<AiroSkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
    _opacity = Tween<double>(begin: 0.45, end: 0.9).animate(_curve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AiroMotion.isReduced(context)) {
      _controller.stop();
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _opacity,
      builder: (context, child) =>
          Opacity(opacity: _opacity.value, child: child),
      child: widget.child,
    );
  }
}

/// Placeholder block. Pulse comes from an ancestor [AiroSkeletonPulse] —
/// never create a controller per box.
class AiroSkeletonBox extends StatelessWidget {
  const AiroSkeletonBox({super.key, this.width, this.height, this.radius = 8});

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.lerp(colors.surface, colors.onSurface, 0.14),
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}
