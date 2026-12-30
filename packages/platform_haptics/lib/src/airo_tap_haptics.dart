import 'dart:async';

import 'package:airo_haptics/airo_haptics.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Gives every tappable control below it a light tick when a finger taps it.
///
/// Place it once above the app's navigator. Buttons, list rows, switches and
/// tabs then feel the same without each of them calling the haptics engine.
/// Remote controls, mice and keyboards never tick, so TVs stay silent.
///
/// A control that plays its own, more specific effect calls [markHandled] so
/// that the tick is not added on top.
class AiroTapHaptics extends StatefulWidget {
  const AiroTapHaptics({required this.child, super.key});

  final Widget child;

  static int _handledCount = 0;

  /// Records that the current tap already played its own effect.
  static void markHandled() => _handledCount++;

  @override
  State<AiroTapHaptics> createState() => _AiroTapHapticsState();
}

class _AiroTapHapticsState extends State<AiroTapHaptics> {
  /// A detector this much of the window is a backdrop ("tap anywhere to close
  /// the keyboard"), not a control.
  static const _backdropShare = 0.5;

  int? _pointer;
  Offset _downPosition = Offset.zero;
  Duration _downTime = Duration.zero;

  void _onDown(PointerDownEvent event) {
    // A second finger makes it a gesture rather than a tap.
    if (event.kind != PointerDeviceKind.touch || _pointer != null) {
      _pointer = null;
      return;
    }
    _pointer = event.pointer;
    _downPosition = event.position;
    _downTime = event.timeStamp;
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer == _pointer &&
        (event.position - _downPosition).distance > kTouchSlop) {
      _pointer = null;
    }
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    // Android already vibrates for a long press.
    if (event.timeStamp - _downTime >= kLongPressTimeout) return;
    if (!_hitsControl(_downPosition, event.viewId)) return;

    // The control's own handler runs after this one but before microtasks.
    final handledBefore = AiroTapHaptics._handledCount;
    scheduleMicrotask(() {
      if (AiroTapHaptics._handledCount == handledBefore) {
        unawaited(_tick());
      }
    });
  }

  Future<void> _tick() async {
    try {
      await AiroHaptics.selection();
    } catch (_) {
      // A missing or failing motor must never break a tap.
    }
  }

  bool _hitsControl(Offset position, int viewId) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, position, viewId);
    final window = MediaQuery.sizeOf(context);
    final windowArea = window.width * window.height;
    for (final entry in result.path) {
      final target = entry.target;
      final tappable = switch (target) {
        RenderSemanticsGestureHandler(:final onTap) => onTap != null,
        RenderSemanticsAnnotations(:final properties) =>
          properties.onTap != null,
        _ => false,
      };
      if (!tappable) continue;
      final size = (target as RenderBox).size;
      if (size.width * size.height < windowArea * _backdropShare) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: (_) => _pointer = null,
      child: widget.child,
    );
  }
}
