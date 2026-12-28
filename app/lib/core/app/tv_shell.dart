/// TV Shell with sidebar navigation for Android TV / Fire TV
///
/// Provides a sidebar navigation pattern optimized for D-pad control.
/// No bottom navigation - uses left-side rail navigation.
library;

import 'dart:async';

import 'package:core_product_shell/core_product_shell.dart';
import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'tv_route_names.dart';

/// Provider for current TV navigation index
final tvNavigationIndexProvider = StateProvider<int>((ref) => 0);

/// Collapsed rail chrome (icons only). Left safe inset is applied outside
/// this width so the panel footprint is chrome + inset.
const _tvRailCollapsedWidth = 64.0;

/// Expanded rail: brand + destination labels. `tvChannelCardW` (200) + `xl` (32) = 240.
const _tvRailExpandedWidth = AiroSpacing.tvChannelCardW + AiroSpacing.xl;

const _tvBrandTileSize = 40.0;
const _tvNavIconSize = 20.0;
const _tvNavMinTarget = 48.0;

/// Coalesces [VideoPlayerStreamingService.stop] for one Watch session so
/// the awaited leave path and dispose's safety net share a single call.
final _tvWatchStop = Expando<Future<void>>();

/// Survives [resetTvWatchStop] so an overlapping Watch dispose (compact
/// Home remounts before Watch unmounts) can join the leave that already
/// ran instead of starting a second stop().
final _tvWatchLastStop = Expando<Future<void>>();

Future<void> awaitTvWatchStop(VideoPlayerStreamingService service) {
  return _tvWatchStop[service] ??= () {
    final stop = service.stop();
    _tvWatchLastStop[service] = stop;
    return stop;
  }();
}

void resetTvWatchStop(VideoPlayerStreamingService service) {
  _tvWatchStop[service] = null;
}

void clearTvWatchStopHistory(VideoPlayerStreamingService service) {
  _tvWatchLastStop[service] = null;
}

/// Join in-flight or last completed stop. Starts a stop only if this
/// session never stopped (rail leave with no Back path).
Future<void> joinTvWatchStop(VideoPlayerStreamingService service) {
  return _tvWatchStop[service] ??
      _tvWatchLastStop[service] ??
      awaitTvWatchStop(service);
}

bool isTvWatchRoute(String location) {
  return location == TvRouteNames.player ||
      location == TvRouteNames.live ||
      location == '/iptv' ||
      location == '/airo/iptv';
}

/// Fraction of each edge some TVs still crop. Backgrounds and the sidebar
/// panel may bleed to the panel edge; focusable chrome and body copy stay
/// inside this band. 2.5% → 24×13.5 on a 960×540 logical Fire TV canvas
/// (48×27 at 1920×1080). A slim margin remains because overscan is still
/// common on older sets (#1429); we no longer waste a full 5% dark belt.
@visibleForTesting
const tvTitleSafeFraction = 0.025;

/// Per-edge safe inset derived from [tvTitleSafeFraction].
@visibleForTesting
EdgeInsets tvTitleSafeInsets(Size size) => EdgeInsets.symmetric(
  horizontal: size.width * tvTitleSafeFraction,
  vertical: size.height * tvTitleSafeFraction,
);

/// TV Shell with sidebar navigation
class TvShell extends ConsumerStatefulWidget {
  final Widget child;

  const TvShell({super.key, required this.child});

  @override
  ConsumerState<TvShell> createState() => _TvShellState();
}

class _TvShellState extends ConsumerState<TvShell> {
  late final List<FocusNode> _railFocusNodes = List.generate(
    _tvNavDestinations.length,
    (index) => FocusNode(
      debugLabel: 'TV rail ${_tvNavDestinations[index].labelFor(ShellId.tv)}',
    ),
  );
  final FocusNode _logoFocusNode = FocusNode(debugLabel: 'TV rail logo');
  final FocusNode _contentRegion = FocusNode(
    debugLabel: 'TV content',
    canRequestFocus: false,
    skipTraversal: true,
  );
  FocusNode? _lastContentFocus;
  bool _railFocused = false;

  /// Fire OS can report one Back press twice. The first leaves the player; for
  /// a moment after that, another must not also leave the screen behind it.
  bool _justLeftPlayer = false;
  Timer? _justLeftPlayerTimer;

  double get _railWidth =>
      _railFocused ? _tvRailExpandedWidth : _tvRailCollapsedWidth;

  @override
  void initState() {
    super.initState();
    _logoFocusNode.addListener(_syncRailFocus);
    for (final node in _railFocusNodes) {
      node.addListener(_syncRailFocus);
    }
  }

  @override
  void dispose() {
    _justLeftPlayerTimer?.cancel();
    _logoFocusNode.removeListener(_syncRailFocus);
    _logoFocusNode.dispose();
    _contentRegion.dispose();
    for (final node in _railFocusNodes) {
      node.removeListener(_syncRailFocus);
      node.dispose();
    }
    super.dispose();
  }

  void _onPlayerLeft() {
    _justLeftPlayerTimer?.cancel();
    setState(() => _justLeftPlayer = true);
    _justLeftPlayerTimer = Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      setState(() => _justLeftPlayer = false);
      // The card the player was opened from can be gone by now, for example
      // when it moved to the front of Continue Watching.
      final focused = FocusManager.instance.primaryFocus;
      if (focused == null || focused is FocusScopeNode) {
        focusFirstInRegion(_contentRegion);
      }
    });
  }

  void _syncRailFocus() {
    final focused =
        _logoFocusNode.hasFocus || _railFocusNodes.any((node) => node.hasFocus);
    if (!mounted || focused == _railFocused) return;
    setState(() => _railFocused = focused);
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(tvNavigationIndexProvider);
    // Zen mode: once the player goes fullscreen, no shell chrome at all —
    // the sidebar was painted on top of the video and also stole D-pad
    // focus that should land on the player's own transport controls.
    final isPlayerFullscreen = ref.watch(isFullscreenModeProvider);
    ref.listen(isFullscreenModeProvider, (wasFullscreen, isFullscreen) {
      if (wasFullscreen == true && !isFullscreen) _onPlayerLeft();
    });
    final router = GoRouter.maybeOf(context);
    final location = router == null
        ? TvRouteNames.home
        : GoRouterState.of(context).matchedLocation;
    // Sibling shell routes have canPop == false. Without consuming BACK,
    // Android finishes the activity (store-rejecting). Watch owns its own
    // PopScope so stop() still runs; fullscreen Back exits zen mode.
    final consumeBack =
        router != null &&
        location != TvRouteNames.home &&
        !isPlayerFullscreen &&
        !isTvWatchRoute(location);

    // Full-bleed background + sidebar. Safe insets live *inside* the sidebar
    // (left/top/bottom) and as content top/bottom (plus a right inset on
    // non-rail destinations). Home rails may bleed off the right edge;
    // fullscreen playback stays edge-to-edge.
    final size = MediaQuery.sizeOf(context);
    final safe = tvTitleSafeInsets(size);
    final sidebarWidth = safe.left + _railWidth;
    final railsBleed = location == TvRouteNames.home;
    final contentRight = railsBleed ? 0.0 : safe.right;

    final body = Stack(
      children: [
        Positioned.fill(
          child: Focus(
            focusNode: _contentRegion,
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleContentKeyEvent,
            child: Padding(
              padding: EdgeInsets.only(
                left: isPlayerFullscreen ? 0 : sidebarWidth,
              ),
              child: Padding(
                key: const Key('tv-title-safe-inset'),
                padding: isPlayerFullscreen
                    ? EdgeInsets.zero
                    : EdgeInsets.only(
                        top: safe.top,
                        bottom: railsBleed ? 0 : safe.bottom,
                        right: contentRight,
                      ),
                child: widget.child,
              ),
            ),
          ),
        ),
        if (!isPlayerFullscreen)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: sidebarWidth,
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: _handleRailKeyEvent,
              child: Container(
                // Painted out here so the panel fills the safe margin too.
                color:
                    Theme.of(
                      context,
                    ).extension<AiroThemeTokens>()?.chromeSurface ??
                    Theme.of(context).colorScheme.surface,
                padding: EdgeInsets.only(
                  left: safe.left,
                  top: safe.top,
                  bottom: safe.bottom,
                ),
                child: _TvNavigationRail(
                  width: _railWidth,
                  expanded: _railFocused,
                  currentIndex: currentIndex,
                  logoFocusNode: _logoFocusNode,
                  focusNodes: _railFocusNodes,
                  onDestinationSelected: (index) =>
                      _selectDestination(context, index),
                ),
              ),
            ),
          ),
      ],
    );

    final colors = Theme.of(context).colorScheme;
    final scaffold = Scaffold(
      // Same colour the destinations paint themselves, so the safe margin
      // around them never shows up as a frame.
      backgroundColor: colors.surface,
      body: body,
    );

    return PopScope(
      canPop: !consumeBack && !_justLeftPlayer,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !consumeBack || _justLeftPlayer) return;
        ref.read(tvNavigationIndexProvider.notifier).state = 0;
        context.go(TvRouteNames.home);
      },
      child: scaffold,
    );
  }

  KeyEventResult _handleContentKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowLeft ||
        ref.read(isFullscreenModeProvider)) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null || !_isLeadingEdgeFocus(primary)) {
      return KeyEventResult.ignored;
    }
    final currentIndex = ref.read(tvNavigationIndexProvider);
    final target =
        _railFocusNodes[currentIndex.clamp(0, _railFocusNodes.length - 1)];
    if (!target.canRequestFocus) return KeyEventResult.ignored;
    _lastContentFocus = primary;
    target.requestFocus();
    return KeyEventResult.handled;
  }

  KeyEventResult _handleRailKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    final last = _lastContentFocus;
    // A node keeps canRequestFocus after its screen or list row is gone, and
    // focusing it then does nothing: only one still in the content will do.
    if (last != null && last.canRequestFocus && _isInContent(last)) {
      last.requestFocus();
      return KeyEventResult.handled;
    }
    return focusFirstInRegion(_contentRegion)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  // Not `node.ancestors`: a detached node keeps its old, cached ancestors.
  bool _isInContent(FocusNode node) =>
      _contentRegion.descendants.contains(node);

  /// Flutter's spatial traversal does not cross reliably from a focus scope
  /// painted in the shell body into a sibling rail painted later in a Stack
  /// on Fire OS. Detect the visual leading edge and provide that one explicit
  /// bridge, while preserving LEFT traversal between controls within a row.
  bool _isLeadingEdgeFocus(FocusNode primary) {
    final primaryRect = _focusRect(primary);
    if (primaryRect == null) return false;
    final contentLeft = _contentLeftInset();
    for (final candidate in FocusManager.instance.rootScope.descendants) {
      if (identical(candidate, primary) ||
          !candidate.canRequestFocus ||
          _isRailFocus(candidate)) {
        continue;
      }
      final candidateRect = _focusRect(candidate);
      if (candidateRect == null ||
          candidateRect.center.dx < contentLeft ||
          candidateRect.center.dx >= primaryRect.center.dx - 1) {
        continue;
      }
      final overlapsVerticalBeam =
          candidateRect.bottom > primaryRect.top &&
          candidateRect.top < primaryRect.bottom;
      if (overlapsVerticalBeam) return false;
    }
    return true;
  }

  /// Global x of the content region's left edge: left safe inset plus the
  /// current (collapsed or expanded) rail chrome width. Leading-edge LEFT
  /// ignores focusables inside the rail so the bridge still fires after expand.
  double _contentLeftInset() {
    return tvTitleSafeInsets(MediaQuery.sizeOf(context)).left + _railWidth;
  }

  bool _isRailFocus(FocusNode node) {
    if (_railFocusNodes.contains(node) || identical(node, _logoFocusNode)) {
      return true;
    }
    final context = node.context;
    if (context == null) return false;
    var inRail = false;
    context.visitAncestorElements((element) {
      if (element.widget.key == const Key('tv-sidebar-nav')) {
        inRail = true;
        return false;
      }
      return true;
    });
    return inRail;
  }

  Rect? _focusRect(FocusNode node) {
    final renderObject = node.context?.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize ||
        renderObject.size.isEmpty) {
      return null;
    }
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  void _selectDestination(BuildContext context, int index) {
    ref.read(tvNavigationIndexProvider.notifier).state = index;
    if (index == 1) {
      // Opened from the menu, the Guide shows everything. A search or category
      // left from earlier would look like missing channels.
      ref.read(guideSearchQueryProvider.notifier).state = '';
      ref.read(guideCategoryFilterProvider.notifier).state = null;
      ref.read(guideCountryFilterProvider.notifier).state = null;
      ref.read(guideFavoritesOnlyProvider.notifier).state = false;
    }
    final destination = switch (index) {
      0 => TvRouteNames.home,
      1 => TvRouteNames.guide,
      2 => TvRouteNames.vod,
      3 => TvRouteNames.favorites,
      _ => TvRouteNames.settings,
    };
    unawaited(_goToDestination(context, destination));
  }

  Future<void> _goToDestination(
    BuildContext context,
    String destination,
  ) async {
    final location = GoRouterState.of(context).matchedLocation;
    if (isTvWatchRoute(location)) {
      await awaitTvWatchStop(ref.read(iptvStreamingServiceProvider));
    }
    if (!context.mounted) return;
    GoRouter.of(context).go(destination);
  }
}

/// The TV rail renders the shared [iptvNavigationDestinations] manifest —
/// the same single source of truth the mobile drawer
/// (`IptvNavigationDrawer` in
/// `packages/feature_iptv/lib/presentation/widgets/iptv_navigation_drawer.dart`)
/// renders. Order, icons, and per-shell label ("Movies" here vs. "Movies &
/// Shows" on mobile) all come from that one list; only the rail's own visual
/// chrome (D-pad focus, left accent bar, width) stays TV-specific here.
final _tvNavDestinations = iptvNavigationDestinations;

/// TV navigation sidebar with D-pad focus support: collapsed icons, expanded
/// icon+label with a left accent bar on the active destination.
class _TvNavigationRail extends StatelessWidget {
  final double width;
  final bool expanded;
  final int currentIndex;
  final FocusNode logoFocusNode;
  final List<FocusNode> focusNodes;
  final ValueChanged<int> onDestinationSelected;

  const _TvNavigationRail({
    required this.width,
    required this.expanded,
    required this.currentIndex,
    required this.logoFocusNode,
    required this.focusNodes,
    required this.onDestinationSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const Key('tv-sidebar-nav'),
      width: width,
      padding: const EdgeInsets.symmetric(vertical: AiroSpacing.sm),
      // Scrollable so the rail survives a shorter viewport. Flutter scrolls
      // the focused item into view, so D-pad traversal is unaffected.
      child: SingleChildScrollView(
        child: Column(
          children: [
            Align(
              alignment: expanded ? Alignment.centerLeft : Alignment.center,
              child: _TvSidebarLogo(
                expanded: expanded,
                focusNode: logoFocusNode,
                onSelect: () => onDestinationSelected(0),
              ),
            ),
            const SizedBox(height: AiroSpacing.md),
            for (var i = 0; i < _tvNavDestinations.length; i++)
              _TvNavItem(
                destination: _tvNavDestinations[i],
                focusNode: focusNodes[i],
                selected: currentIndex == i,
                expanded: expanded,
                onSelect: () => onDestinationSelected(i),
              ),
          ],
        ),
      ),
    );
  }
}

class _TvSidebarLogo extends StatelessWidget {
  const _TvSidebarLogo({
    required this.expanded,
    required this.focusNode,
    required this.onSelect,
  });

  final bool expanded;
  final FocusNode focusNode;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
      color: colors.primary,
    );

    return TvFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      semanticLabel: '${TvStoreProduct.displayName} home',
      semanticButton: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _tvNavMinTarget),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: expanded ? AiroSpacing.sm : AiroSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: expanded
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              Container(
                width: _tvBrandTileSize,
                height: _tvBrandTileSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(AiroSpacing.radiusSm + 2),
                ),
                child: Text(
                  'A',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: colors.onPrimary,
                  ),
                ),
              ),
              if (expanded) ...[
                const SizedBox(width: AiroSpacing.sm),
                Text(
                  TvStoreProduct.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TvNavItem extends StatefulWidget {
  const _TvNavItem({
    required this.destination,
    required this.focusNode,
    required this.selected,
    required this.expanded,
    required this.onSelect,
  });

  final IptvNavigationDestination destination;
  final FocusNode focusNode;
  final bool selected;
  final bool expanded;
  final VoidCallback onSelect;

  @override
  State<_TvNavItem> createState() => _TvNavItemState();
}

class _TvNavItemState extends State<_TvNavItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = widget.selected;
    final iconColor = active
        ? colors.primary
        : colors.onSurfaceVariant.withValues(alpha: 0.85);
    final icon = Icon(
      active ? widget.destination.selectedIcon : widget.destination.icon,
      size: _tvNavIconSize,
      color: iconColor,
    );

    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AiroSpacing.xs,
        horizontal: widget.expanded ? AiroSpacing.sm : AiroSpacing.xs,
      ),
      child: Align(
        alignment: widget.expanded ? Alignment.centerLeft : Alignment.center,
        child: TvFocusable(
          focusNode: widget.focusNode,
          onSelect: widget.onSelect,
          onFocus: () => setState(() => _focused = true),
          onUnfocus: () => setState(() => _focused = false),
          semanticLabel: widget.destination.semanticLabel,
          semanticButton: true,
          borderRadius: AiroSpacing.radiusMd,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: widget.expanded ? -AiroSpacing.sm : -AiroSpacing.xs,
                top: 0,
                bottom: 0,
                child: Center(
                  child: AnimatedOpacity(
                    duration: AiroMotion.resolve(context, AiroMotion.fast),
                    curve: AiroMotion.emphasis,
                    opacity: active ? 1 : 0,
                    child: AnimatedContainer(
                      duration: AiroMotion.resolve(context, AiroMotion.fast),
                      curve: AiroMotion.emphasis,
                      width: 3,
                      height: active ? 18 : 8,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _tvNavMinTarget),
                child: Container(
                  alignment: widget.expanded
                      ? Alignment.centerLeft
                      : Alignment.center,
                  padding: EdgeInsets.symmetric(
                    vertical: AiroSpacing.sm,
                    horizontal: AiroSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: _focused ? colors.surfaceContainerHighest : null,
                    borderRadius: BorderRadius.circular(AiroSpacing.radiusMd),
                  ),
                  child: widget.expanded
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            icon,
                            const SizedBox(width: AiroSpacing.sm),
                            Text(
                              widget.destination.labelFor(ShellId.tv),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w500,
                                color: iconColor,
                              ),
                            ),
                          ],
                        )
                      : icon,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
