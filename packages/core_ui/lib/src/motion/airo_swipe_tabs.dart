import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/airo_motion.dart';

/// Keeps every tab alive and lets a finger drag between neighbors.
///
/// Drop-in replacement for an indexed stack: hidden tabs stay mounted but do
/// not paint or tick. While a drag is in progress the neighbor slides in
/// beside the current tab and follows the finger; tapping a tab fades it in.
///
/// Horizontal lists, sliders and dismissible rows inside a tab keep their own
/// swipes, because the innermost recognizer wins.
class AiroSwipeTabs extends StatefulWidget {
  const AiroSwipeTabs({
    required this.index,
    required this.children,
    required this.swipeOrder,
    required this.onSwipe,
    super.key,
    this.swipeEnabled = true,
  });

  /// Index into [children] of the visible tab.
  final int index;
  final List<Widget> children;

  /// Indices into [children] in the order the user sees them in the tab bar.
  final List<int> swipeOrder;

  /// Called when a swipe settles on another tab. The owner then changes
  /// [index].
  final ValueChanged<int> onSwipe;
  final bool swipeEnabled;

  @override
  State<AiroSwipeTabs> createState() => _AiroSwipeTabsState();
}

class _AiroSwipeTabsState extends State<AiroSwipeTabs>
    with TickerProviderStateMixin {
  /// Share of the width a slow drag must cover to change tab.
  static const _commitShare = 0.35;

  /// Resistance when there is no tab on that side.
  static const _edgeResistance = 0.2;

  /// Horizontal offset of the current tab in widths: -1 shows the next tab.
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    value: 1,
    duration: AiroMotion.standard,
  );

  double _dragged = 0;
  bool _swiping = false;
  int? _committing;

  @override
  void didUpdateWidget(AiroSwipeTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    final fromSwipe = _committing == widget.index;
    _committing = null;
    _swiping = false;
    _offset.value = 0;
    if (!fromSwipe && !AiroMotion.isReduced(context)) {
      _fade.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    _fade.dispose();
    super.dispose();
  }

  int? _neighbor(int step) {
    final position = widget.swipeOrder.indexOf(widget.index);
    if (position == -1) return null;
    final target = position + step;
    if (target < 0 || target >= widget.swipeOrder.length) return null;
    return widget.swipeOrder[target];
  }

  void _onStart(DragStartDetails _) {
    _offset.stop();
    _committing = null;
    _dragged = _offset.value;
    setState(() => _swiping = true);
  }

  void _onUpdate(DragUpdateDetails details, double width) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _dragged += (rtl ? -1 : 1) * details.primaryDelta! / width;
    _dragged = _dragged.clamp(-1.0, 1.0);
    final blocked = _neighbor(_dragged < 0 ? 1 : -1) == null;
    _offset.value = blocked ? _dragged * _edgeResistance : _dragged;
  }

  void _onEnd(DragEndDetails details, double width) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final velocity = (rtl ? -1 : 1) * (details.primaryVelocity ?? 0);
    final flung = velocity.abs() > kMinFlingVelocity * 4;
    // A fling back toward the start cancels, however far the drag got.
    final direction = flung ? velocity : _offset.value;
    final step = direction < 0 ? 1 : -1;
    final sameSide = _offset.value == 0 || (_offset.value < 0) == (step == 1);
    final target = _neighbor(step);
    final commit =
        target != null &&
        sameSide &&
        (flung || _offset.value.abs() > _commitShare);
    unawaited(_settle(commit ? target : null, commit ? -step.toDouble() : 0));
  }

  Future<void> _settle(int? target, double end) async {
    _committing = target;
    try {
      await _offset
          .animateTo(
            end,
            duration: AiroMotion.resolve(context, AiroMotion.spatial),
            curve: AiroMotion.emphasis,
          )
          .orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted || _committing != target) return;
    if (target == null) {
      setState(() => _swiping = false);
    } else {
      widget.onSwipe(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final tabs = ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (var i = 0; i < widget.children.length; i++)
                _buildTab(i, width),
            ],
          ),
        );
        return RawGestureDetector(
          gestures: {
            if (widget.swipeEnabled)
              HorizontalDragGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    HorizontalDragGestureRecognizer
                  >(
                    () => HorizontalDragGestureRecognizer(
                      supportedDevices: const {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.stylus,
                      },
                    ),
                    (recognizer) => recognizer
                      ..onStart = _onStart
                      ..onUpdate = ((details) => _onUpdate(details, width))
                      ..onEnd = ((details) => _onEnd(details, width))
                      ..onCancel = () => unawaited(_settle(null, 0)),
                  ),
          },
          excludeFromSemantics: true,
          child: tabs,
        );
      },
    );
  }

  Widget _buildTab(int i, double width) {
    final current = i == widget.index;
    final side = !_swiping
        ? 0
        : i == _neighbor(1)
        ? 1
        : i == _neighbor(-1)
        ? -1
        : 0;
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return Offstage(
      key: ValueKey(i),
      offstage: !current && side == 0,
      child: TickerMode(
        enabled: current,
        child: AnimatedBuilder(
          animation: Listenable.merge([_offset, _fade]),
          builder: (context, child) => Transform.translate(
            offset: Offset((rtl ? -1 : 1) * (_offset.value + side) * width, 0),
            child: Opacity(opacity: current ? _fade.value : 1, child: child),
          ),
          child: IgnorePointer(ignoring: !current, child: widget.children[i]),
        ),
      ),
    );
  }
}
