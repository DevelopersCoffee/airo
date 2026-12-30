import 'dart:async';

import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';

import '../providers/navigation_provider.dart';

/// Tabs with a page open over their first screen. A page pushed there has its
/// own title bar but can keep the first screen's location.
final tabsWithOpenPageProvider =
    StateProvider.autoDispose<Set<AppNavigationTab>>((ref) => const {});

/// Hosts the shell's branches and lets a finger swipe between the tabs that
/// are visible in the bottom bar.
class AppTabSwitcher extends ConsumerStatefulWidget {
  const AppTabSwitcher({
    required this.navigationShell,
    required this.children,
    super.key,
  });

  final StatefulNavigationShell navigationShell;
  final List<Widget> children;

  @override
  ConsumerState<AppTabSwitcher> createState() => _AppTabSwitcherState();
}

class _AppTabSwitcherState extends ConsumerState<AppTabSwitcher> {
  /// Tabs whose first screen scrolls under the floating bar and leaves room
  /// for it at the end. Every other screen stops above the bar.
  static const _scrollsUnderBar = {
    AppNavigationTab.coins,
    AppNavigationTab.beats,
    AppNavigationTab.arena,
  };

  /// Tabs that have been open. The others are built when they are first
  /// opened, so a swipe has nothing of theirs to show yet.
  final _opened = <int>{};

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final tabs = ref.watch(appNavigationTabsProvider);
    final layout = ref
        .watch(appNavigationPolicyProvider)
        .layoutForWidth(MediaQuery.sizeOf(context).width);
    final fullscreen = ref.watch(isFullscreenModeProvider);
    final current = navigationShell.currentIndex;
    _opened.add(current);
    final location = navigationShell.shellRouteContext.routerState.uri.path;
    final atTabRoot =
        location == tabs[current].path &&
        !ref.watch(tabsWithOpenPageProvider).contains(tabs[current]);

    return AiroSwipeTabs(
      index: current,
      // Pages opened inside a tab keep horizontal drags for themselves: games
      // are played with them.
      swipeEnabled: atTabRoot && !fullscreen,
      swipeOrder: [for (final tab in layout.persistentTabs) tab.index],
      onSwipe: (index) {
        unawaited(
          ref.read(aikaHapticsProvider).play(AikaHapticIntent.tabSwipe),
        );
        ref.read(currentNavigationTabProvider.notifier).state = index;
        navigationShell.goBranch(index);
      },
      children: [
        for (final (index, child) in widget.children.indexed)
          _BarInset(
            underBar:
                fullscreen ||
                (_scrollsUnderBar.contains(tabs[index]) &&
                    (index != current || atTabRoot)),
            child: _opened.contains(index)
                ? child
                : _UnopenedTab(tab: tabs[index]),
          ),
      ],
    );
  }
}

/// What a swipe reveals of a tab that has not been opened yet.
class _UnopenedTab extends StatelessWidget {
  const _UnopenedTab({required this.tab});

  final AppNavigationTab tab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(tab.icon, size: 56, color: color),
          const SizedBox(height: 12),
          Text(
            tab.label,
            style: theme.textTheme.titleLarge?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

/// Either hands the height of the floating bar to the screen as padding, or
/// keeps the screen above the bar.
class _BarInset extends StatelessWidget {
  const _BarInset({required this.underBar, required this.child});

  final bool underBar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bar = media.padding.bottom;
    // The same widgets either way, so that switching keeps the screen's state.
    return Padding(
      padding: EdgeInsets.only(bottom: underBar ? 0 : bar),
      child: MediaQuery(
        data: underBar
            ? media.copyWith(
                viewPadding: media.viewPadding.copyWith(bottom: bar),
              )
            : media.removePadding(removeBottom: true),
        child: child,
      ),
    );
  }
}
