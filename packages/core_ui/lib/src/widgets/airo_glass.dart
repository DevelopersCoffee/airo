import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/airo_visual_tokens.dart';

/// Decides whether [AiroGlass] below it may blur what is behind it.
///
/// Blurring reads back the frame on every repaint, which a TV stick cannot
/// afford. Ten-foot layouts set [blur] to false and get the same shape, tint
/// and edge light on a nearly solid surface.
class AiroGlassScope extends InheritedWidget {
  const AiroGlassScope({required this.blur, required super.child, super.key});

  final bool blur;

  static bool blurOf(BuildContext context) {
    // High contrast asks for text on a solid surface.
    if (MediaQuery.maybeHighContrastOf(context) ?? false) return false;
    return context.dependOnInheritedWidgetOfExactType<AiroGlassScope>()?.blur ??
        true;
  }

  @override
  bool updateShouldNotify(AiroGlassScope oldWidget) => blur != oldWidget.blur;
}

/// A frosted, translucent surface with light along its edge.
///
/// Use it for chrome that floats over content: bars, sheets, dialogs and mini
/// players. Rows inside a scrolling list should stay on [AiroSurface].
class AiroGlass extends StatelessWidget {
  const AiroGlass({
    required this.child,
    super.key,
    this.borderRadius,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;

  /// Defaults to the theme's large radius.
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry padding;

  static const double _blurSigma = 22;

  /// Colors behind glass look washed out once blurred; this restores them.
  static const _saturate = ColorFilter.matrix([
    1.394, -0.358, -0.036, 0, 0, //
    -0.106, 1.142, -0.036, 0, 0, //
    -0.106, -0.358, 1.464, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final visual = AiroVisualTokens.of(context);
    final radius = borderRadius ?? visual.largeRadius;
    final blur = AiroGlassScope.blurOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = visual.surfaceFloating.withValues(alpha: blur ? 0.62 : 0.97);
    final bottom = visual.surface.withValues(alpha: blur ? 0.72 : 0.97);

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ),
      ),
      child: CustomPaint(
        foregroundPainter: _GlassEdgePainter(radius: radius, dark: dark),
        // Keeps ink and default text styles working on the glass.
        child: Material(
          type: MaterialType.transparency,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    if (blur) {
      surface = BackdropFilter(
        filter: ImageFilter.compose(
          outer: _saturate,
          inner: ImageFilter.blur(sigmaX: _blurSigma, sigmaY: _blurSigma),
        ),
        child: surface,
      );
    }
    return ClipRRect(borderRadius: radius, child: surface);
  }
}

/// Light catching the rim: bright at the top left, faint at the sides, and a
/// soft return at the bottom right.
class _GlassEdgePainter extends CustomPainter {
  const _GlassEdgePainter({required this.radius, required this.dark});

  final BorderRadius radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final strength = dark ? 1.0 : 1.8;
    Color light(double alpha) =>
        Colors.white.withValues(alpha: (alpha * strength).clamp(0, 1));

    canvas.drawRRect(
      radius.toRRect(rect).deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light(0.42), light(0.08), light(0.06), light(0.22)],
          stops: const [0, 0.35, 0.7, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlassEdgePainter oldDelegate) =>
      radius != oldDelegate.radius || dark != oldDelegate.dark;
}

/// Shows a bottom sheet whose panel is [AiroGlass].
///
/// Takes the options Airo's sheets use from [showModalBottomSheet].
Future<T?> showAiroGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useSafeArea = false,
  bool useRootNavigator = false,
  bool? requestFocus,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    requestFocus: requestFocus,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    shape: const RoundedRectangleBorder(),
    // Dark enough to separate the sheet, light enough to see through it.
    barrierColor: Colors.black.withValues(alpha: 0.38),
    builder: (context) => AiroGlass(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _GlassDragHandle(),
          Flexible(child: builder(context)),
        ],
      ),
    ),
  );
}

class _GlassDragHandle extends StatelessWidget {
  const _GlassDragHandle();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: SizedBox(
        width: 36,
        height: 4,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

/// A centered dialog panel made of [AiroGlass].
class AiroGlassDialog extends StatelessWidget {
  const AiroGlassDialog({
    required this.child,
    super.key,
    this.insetPadding = const EdgeInsets.symmetric(
      horizontal: 24,
      vertical: 24,
    ),
  });

  final Widget child;
  final EdgeInsets insetPadding;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: insetPadding,
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: AiroGlass(child: child),
    );
  }
}
