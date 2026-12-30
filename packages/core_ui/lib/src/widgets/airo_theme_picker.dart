import 'package:flutter/material.dart';

import '../theme/airo_motion.dart';
import '../theme/airo_theme.dart';
import '../theme/airo_visual_tokens.dart';
import '../theme/app_theme_definition.dart';
import '../theme/app_theme_id.dart';

/// Lets the user choose a theme by looking at it.
///
/// Each option draws a small sample in its own colors. Works with touch and
/// with a remote: every card is focusable and shows a ring when focused.
class AiroThemePicker extends StatelessWidget {
  const AiroThemePicker({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final AppThemeId selected;
  final ValueChanged<AppThemeId> onSelected;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 720 ? 4 : 2;
        final themes = AiroTheme.themes;
        return Column(
          spacing: 12,
          children: [
            for (var start = 0; start < themes.length; start += columns)
              // Cards in a row share the height of the tallest.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    for (final theme in themes.skip(start).take(columns))
                      Expanded(
                        child: _ThemeCard(
                          definition: theme,
                          selected: theme.id == selected,
                          onTap: () => onSelected(theme.id),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ThemeCard extends StatefulWidget {
  const _ThemeCard({
    required this.definition,
    required this.selected,
    required this.onTap,
  });

  final AppThemeDefinition definition;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ThemeCard> createState() => _ThemeCardState();
}

class _ThemeCardState extends State<_ThemeCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final border = _focused
        ? colors.onSurface
        : widget.selected
        ? colors.primary.withValues(alpha: 0.7)
        : Colors.transparent;

    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: widget.selected,
      child: AnimatedContainer(
        duration: AiroMotion.resolve(context, AiroMotion.standard),
        curve: AiroMotion.emphasis,
        decoration: BoxDecoration(
          color: AiroVisualTokens.of(context).surfaceRaised,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(width: 2, color: border),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('theme-option-${widget.definition.id.name}'),
            borderRadius: BorderRadius.circular(18),
            onTap: widget.onTap,
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ThemeSample(definition: widget.definition),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.definition.name,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      if (widget.selected)
                        Icon(
                          Icons.check_circle,
                          size: 18,
                          color: colors.primary,
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.definition.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tiny screen in the theme's own colors: heading, card, button.
class _ThemeSample extends StatelessWidget {
  const _ThemeSample({required this.definition});

  final AppThemeDefinition definition;

  @override
  Widget build(BuildContext context) {
    final followsSystem = definition.themeMode == ThemeMode.system;
    final light =
        followsSystem &&
        MediaQuery.platformBrightnessOf(context) == Brightness.light;
    final theme = light ? definition.lightTheme : definition.darkTheme;
    final colors = theme.colorScheme;

    Widget bar(double widthFactor, double height, Color color) =>
        FractionallySizedBox(
          widthFactor: widthFactor,
          alignment: Alignment.centerLeft,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(height / 2),
            ),
          ),
        );

    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: 1.7,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.onSurface.withValues(alpha: 0.12)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(0.5, 6, colors.onSurface),
                const SizedBox(height: 6),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: Color.alphaBlend(
                        colors.onSurface.withValues(alpha: 0.08),
                        colors.surface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                bar(0.35, 8, colors.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
