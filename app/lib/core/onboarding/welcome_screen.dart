import 'dart:async';
import 'dart:math' as math;

import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/feature_iptv.dart' show HapticStrengthSetting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_theme_provider.dart';
import 'onboarding_controller.dart';

/// One line on the "what is inside" page.
class WelcomeFeature {
  const WelcomeFeature({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}

/// The words that differ between Airo and Aika Stream.
class WelcomeContent {
  const WelcomeContent({
    required this.title,
    required this.subtitle,
    required this.featuresTitle,
    required this.features,
    required this.icon,
    this.iconPackage,
  });

  static const airo = WelcomeContent(
    title: 'Welcome to Airo',
    icon: 'assets/airo_icon.png',
    subtitle: 'Money, AI, music, live TV and games in one app.',
    featuresTitle: 'What you can do',
    features: [
      WelcomeFeature(
        icon: Icons.monetization_on_outlined,
        title: 'Coins',
        description: 'Track spending, set budgets and split bills.',
      ),
      WelcomeFeature(
        icon: Icons.psychology_outlined,
        title: 'Mind',
        description: 'Chat with AI, including models that run on your device.',
      ),
      WelcomeFeature(
        icon: Icons.subscriptions_outlined,
        title: 'Beats',
        description: 'Play music while you do something else.',
      ),
      WelcomeFeature(
        icon: Icons.live_tv_outlined,
        title: 'Live',
        description: 'Watch channels from your own playlist.',
      ),
    ],
  );

  static const aikaStream = WelcomeContent(
    title: 'Welcome to Aika Stream',
    icon: 'assets/aika_stream_mark.png',
    iconPackage: 'feature_iptv',
    subtitle: 'A calm place to watch the channels in your playlist.',
    featuresTitle: 'How it works',
    features: [
      WelcomeFeature(
        icon: Icons.playlist_add,
        title: 'Add your playlist',
        description:
            'Aika Stream plays playlists you bring. None are included.',
      ),
      WelcomeFeature(
        icon: Icons.calendar_month_outlined,
        title: 'See what is on',
        description: 'Add a guide source to see programme times.',
      ),
      WelcomeFeature(
        icon: Icons.favorite_outline,
        title: 'Keep favorites close',
        description: 'Save channels to find them again quickly.',
      ),
    ],
  );

  final String title;
  final String subtitle;
  final String featuresTitle;
  final List<WelcomeFeature> features;
  final String icon;
  final String? iconPackage;
}

/// First-launch welcome: what the app is, what is inside, and how it looks.
///
/// Swipe or tap on a phone. On a TV the main button holds focus, so pressing
/// OK three times gets through.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({
    required this.content,
    required this.onDone,
    super.key,
    this.tenFoot = false,
  });

  final WelcomeContent content;

  /// Called after the welcome is marked as seen.
  final VoidCallback onDone;

  /// A TV viewed from the sofa: no swiping and no vibration choice.
  final bool tenFoot;

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  static const _pageCount = 3;

  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    final duration = AiroMotion.resolve(
      context,
      const Duration(milliseconds: 420),
    );
    if (duration == Duration.zero) {
      _controller.jumpToPage(page);
    } else {
      unawaited(
        _controller.animateToPage(
          page,
          duration: duration,
          curve: AiroMotion.emphasis,
        ),
      );
    }
  }

  /// A remote user has to see from the sofa where focus is.
  ButtonStyle _focusRing(BuildContext context) => ButtonStyle(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: Theme.of(context).colorScheme.onSurface, width: 3)
          : null,
    ),
  );

  void _finish() {
    ref.read(onboardingNeededProvider.notifier).complete();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == _pageCount - 1;

    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goTo(_page - 1);
      },
      child: Scaffold(
        body: _DriftingLight(
          controller: _controller,
          child: SafeArea(
            minimum: widget.tenFoot
                ? const EdgeInsets.symmetric(horizontal: 48, vertical: 27)
                : EdgeInsets.zero,
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _controller,
                    physics: widget.tenFoot
                        ? const NeverScrollableScrollPhysics()
                        : const BouncingScrollPhysics(),
                    onPageChanged: (page) => setState(() => _page = page),
                    children: [
                      _WelcomePage(content: widget.content),
                      _FeaturesPage(
                        content: widget.content,
                        wide: widget.tenFoot,
                      ),
                      _LookPage(showHaptics: !widget.tenFoot),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      children: [
                        _PageDots(count: _pageCount, page: _page),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: FilledButton(
                            key: const ValueKey('welcome-next'),
                            autofocus: true,
                            style: widget.tenFoot ? _focusRing(context) : null,
                            onPressed: last ? _finish : () => _goTo(_page + 1),
                            child: Text(last ? 'Get started' : 'Continue'),
                          ),
                        ),
                        const SizedBox(height: 4),
                        // Keeps its space so the main button does not move.
                        Visibility.maintain(
                          visible: !last,
                          child: TextButton(
                            key: const ValueKey('welcome-skip'),
                            onPressed: last ? null : _finish,
                            child: const Text('Skip'),
                          ),
                        ),
                      ],
                    ),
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

/// Centers a page and lets it scroll when text is large or the screen short.
class _PageFrame extends StatelessWidget {
  const _PageFrame({required this.child, this.maxWidth = 480});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Padding(padding: const EdgeInsets.all(24), child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.content});

  final WelcomeContent content;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _PageFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AiroEntrance(
            child: AiroGlass(
              borderRadius: BorderRadius.circular(36),
              padding: const EdgeInsets.all(22),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.asset(
                  content.icon,
                  package: content.iconPackage,
                  width: 92,
                  height: 92,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
          const SizedBox(height: 36),
          AiroEntrance(
            delay: const Duration(milliseconds: 90),
            child: Text(
              content.title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          AiroEntrance(
            delay: const Duration(milliseconds: 160),
            child: Text(
              content.subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturesPage extends StatelessWidget {
  const _FeaturesPage({required this.content, required this.wide});

  final WelcomeContent content;

  /// Side by side, so everything fits on a TV, where nothing here scrolls.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cards = [
      for (final (index, feature) in content.features.indexed)
        AiroEntrance(
          delay: Duration(milliseconds: 70 * index),
          child: _FeatureCard(feature: feature, stacked: wide),
        ),
    ];
    return _PageFrame(
      maxWidth: wide ? 960 : 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(content.featuresTitle, style: theme.textTheme.headlineMedium),
          const SizedBox(height: 20),
          if (wide)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [for (final card in cards) Expanded(child: card)],
              ),
            )
          else
            Column(spacing: 12, children: cards),
        ],
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({required this.feature, required this.stacked});

  final WelcomeFeature feature;

  /// Icon above the text instead of beside it.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icon = Icon(feature.icon, size: 28, color: theme.colorScheme.primary);
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(feature.title, style: theme.textTheme.titleMedium),
        Text(
          feature.description,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return AiroGlass(
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.all(16),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [icon, const SizedBox(height: 16), text],
            )
          : Row(
              children: [
                icon,
                const SizedBox(width: 16),
                Expanded(child: text),
              ],
            ),
    );
  }
}

class _LookPage extends ConsumerWidget {
  const _LookPage({required this.showHaptics});

  final bool showHaptics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return _PageFrame(
      maxWidth: showHaptics ? 480 : 960,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Make it yours', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            // The TV settings list calls this section Theme.
            'You can change this later in Settings, under '
            '${showHaptics ? 'Appearance' : 'Theme'}.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          AiroThemePicker(
            selected: ref.watch(appThemeProvider),
            onSelected: ref.read(appThemeProvider.notifier).setTheme,
          ),
          if (showHaptics) ...[
            const SizedBox(height: 24),
            Text('Vibration on tap', style: theme.textTheme.titleMedium),
            const HapticStrengthSetting(),
          ],
        ],
      ),
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.page});

  final int count;
  final int page;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Page ${page + 1} of $count',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: AiroMotion.resolve(context, AiroMotion.spatial),
              curve: AiroMotion.emphasis,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              width: i == page ? 24 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == page
                    ? colors.primary
                    : colors.onSurface.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }
}

/// Soft color behind the glass that moves with the pages, not with time, so
/// it costs nothing while the screen is still.
class _DriftingLight extends StatelessWidget {
  const _DriftingLight({required this.controller, required this.child});

  final PageController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final visual = AiroVisualTokens.of(context);
    return CustomPaint(
      painter: _LightPainter(
        controller: controller,
        first: visual.identityStart,
        second: visual.identityEnd,
      ),
      child: child,
    );
  }
}

class _LightPainter extends CustomPainter {
  _LightPainter({
    required this.controller,
    required this.first,
    required this.second,
  }) : super(repaint: controller);

  final PageController controller;
  final Color first;
  final Color second;

  @override
  void paint(Canvas canvas, Size size) {
    final page = controller.hasClients && controller.position.haveDimensions
        ? controller.page ?? 0
        : 0.0;
    void light(Color color, double angle, double alpha) {
      final center = Offset(
        size.width * (0.5 + 0.42 * math.cos(angle)),
        size.height * (0.38 + 0.26 * math.sin(angle)),
      );
      final radius = size.longestSide * 0.42;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    light(first, math.pi * (1.2 + 0.45 * page), 0.38);
    light(second, math.pi * (0.2 + 0.45 * page), 0.34);
  }

  @override
  bool shouldRepaint(_LightPainter oldDelegate) =>
      controller != oldDelegate.controller ||
      first != oldDelegate.first ||
      second != oldDelegate.second;
}
