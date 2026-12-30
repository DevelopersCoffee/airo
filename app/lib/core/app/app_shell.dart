import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:core_ui/core_ui.dart';
import '../auth/auth_service.dart';
import '../auth/google_auth_service.dart';
import '../providers/bedtime_mode_provider.dart';
import '../providers/navigation_provider.dart';
import '../routing/route_names.dart';
import '../theme/airo_domain_resolver.dart';
import 'app_glass_navigation_bar.dart';
import 'app_shell_chrome.dart';
import 'app_tab_switcher.dart';
import '../../features/music/presentation/widgets/mini_player.dart';
import 'package:feature_iptv/feature_iptv.dart';

/// Airo super-app shell with destinations that vary by layout width.
///
/// Compact layouts keep four primary domains visible and put all other Airo
/// branches behind More. Tablet/desktop shows a curated 8-destination set.
/// Airo TV uses its own shell and navigation policy.
class AppShell extends ConsumerWidget {
  const AppShell({
    super.key,
    required this.navigationShell,
    required this.currentLocation,
  });

  final StatefulNavigationShell navigationShell;
  final String currentLocation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isBedtimeMode = ref.watch(bedtimeModeProvider);
    final sleepTimer = ref.watch(sleepTimerProvider);
    final isFullscreen = ref.watch(isFullscreenModeProvider);
    // Watched before the fullscreen return below, so it is not disposed there.
    final tabsWithOpenPage = ref.watch(tabsWithOpenPageProvider);
    final user = AuthService.instance.currentUser;
    final domain = airoDomainForLocation(currentLocation);

    Widget applyShellTheme(Widget child) {
      final theme = isBedtimeMode
          ? BedtimeTheme.bedtimeTheme
          : Theme.of(context);
      return Theme(
        data: theme,
        child: isBedtimeMode
            ? child
            : AiroDomainTheme(domain: domain, child: child),
      );
    }

    // Every screen states its own system bar icons: Android otherwise keeps
    // whatever it fell back to when a fullscreen player hid the bars. The two
    // styles differ in nav bar color so leaving fullscreen always resends one
    // (Flutter drops a style equal to the last it sent).
    Widget withSystemBars(Widget child, {required bool fullscreen}) => Builder(
      builder: (context) {
        final dark =
            fullscreen || Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: fullscreen
                    ? Colors.black
                    : Colors.transparent,
                systemNavigationBarIconBrightness: dark
                    ? Brightness.light
                    : Brightness.dark,
              ),
          child: child,
        );
      },
    );

    // In fullscreen mode, return just the navigation shell content without app bar or bottom nav
    if (isFullscreen) {
      return applyShellTheme(
        withSystemBars(
          Scaffold(body: AiroAmbientBackground(child: navigationShell)),
          fullscreen: true,
        ),
      );
    }

    final navigationTabs = ref.watch(appNavigationTabsProvider);
    final navigationPolicy = ref.watch(appNavigationPolicyProvider);
    final chromeConfig = ref.watch(appNavigationChromeConfigProvider);
    final headerMode = ref.watch(appShellHeaderModeProvider(currentLocation));
    final currentPageName = navigationTabs[navigationShell.currentIndex].label;
    final width = MediaQuery.sizeOf(context).width;
    final navigationLayout = navigationPolicy.layoutForWidth(width);
    final currentTab = navigationTabs[navigationShell.currentIndex];
    final selectedNavIndex = _selectedNavigationIndexForTab(
      currentTab,
      navigationLayout,
    );

    final scaffold = Scaffold(
      appBar:
          headerMode == AppShellHeaderMode.shell &&
              !(currentLocation == currentTab.path &&
                  tabsWithOpenPage.contains(currentTab))
          ? AppShellChrome(
              title: Text(currentPageName),
              user: user,
              config: chromeConfig,
              onHomeTap: () {
                ref.read(currentNavigationTabProvider.notifier).state =
                    AppNavigationTab.home.index;
                navigationShell.goBranch(AppNavigationTab.home.index);
              },
              onNotificationsTap: () =>
                  context.push('/assistant/notifications'),
              onProfileTap: () => context.push('/assistant/profile'),
              onAppearanceTap: () => context.push(RouteNames.appearance),
              onLogoutTap: () async {
                if (user?.isGoogleUser == true) {
                  await GoogleAuthService.instance.signOut();
                }
                await AuthService.instance.logout();
                if (context.mounted) {
                  context.go(RouteNames.login);
                }
              },
            )
          : null,
      // Lets content show through the floating bar. AppTabSwitcher decides
      // which screens reach under it.
      extendBody: true,
      body: AiroAmbientBackground(child: navigationShell),
      bottomNavigationBar: _BottomBar(
        currentIndex: navigationShell.currentIndex,
        currentLocation: currentLocation,
        navigationBar: AppGlassNavigationBar(
          selectedIndex: selectedNavIndex,
          onDestinationSelected: (index) {
            if (navigationLayout.usesOverflow &&
                index == navigationLayout.persistentTabs.length) {
              _showOverflowDestinations(
                context,
                ref,
                navigationShell,
                navigationLayout,
                navigationTabs,
              );
              return;
            }

            final selectedTab = navigationLayout.persistentTabs[index];
            _goToTab(ref, navigationShell, selectedTab.index);
          },
          destinations: [
            for (final tab in navigationLayout.persistentTabs)
              NavigationDestination(
                key: ValueKey('app_nav_${tab.name}'),
                icon: Icon(tab.icon),
                selectedIcon: Icon(tab.selectedIcon),
                label: tab.label,
              ),
            if (navigationLayout.usesOverflow)
              NavigationDestination(
                key: const ValueKey('app_nav_overflow'),
                icon: Icon(navigationLayout.overflow.icon),
                selectedIcon: Icon(navigationLayout.overflow.selectedIcon),
                label: navigationLayout.overflow.label,
              ),
          ],
        ),
      ),
      // Sleep timer overlay
      floatingActionButton: sleepTimer > 0
          ? FloatingActionButton.extended(
              onPressed: () {
                ref.read(sleepTimerProvider.notifier).cancelSleepTimer();
              },
              label: Text('Sleep in $sleepTimer min'),
              icon: const Icon(Icons.timer),
            )
          : null,
    );

    // Back on a tab's first screen returns to the start tab, as Android apps
    // do, and only leaves the app from there.
    return PopScope<void>(
      // A page open over the dashboard also keeps Back here. Closing a dialog
      // makes the root Navigator report its own routes only, and Android would
      // then close the app from that page.
      canPop:
          currentTab == AppNavigationTab.coins &&
          !tabsWithOpenPage.contains(currentTab),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (currentTab == AppNavigationTab.live && currentLocation == '/vod') {
          navigationShell.goBranch(currentTab.index, initialLocation: true);
          return;
        }
        _goToTab(ref, navigationShell, AppNavigationTab.coins.index);
      },
      // Each branch's own Navigator reports that it has nothing to pop, which
      // would undo the PopScope above: Android then closes the app itself.
      child: NotificationListener<NavigationNotification>(
        onNotification: (notification) {
          // Asks the Navigators themselves: the notification does not say
          // which tab it is about, and switching tabs mixes them up.
          final openPages = {
            for (final (index, branch)
                in navigationShell.route.branches.indexed)
              if (branch.navigatorKey.currentState?.canPop() ?? false)
                AppNavigationTab.values[index],
          };
          if (!setEquals(ref.read(tabsWithOpenPageProvider), openPages)) {
            ref.read(tabsWithOpenPageProvider.notifier).state = openPages;
          }
          // Only the dashboard itself may hand Back to Android. A hidden tab
          // reporting for itself must not do that for a page open on Coins.
          if (notification.canHandlePop ||
              (currentTab == AppNavigationTab.coins &&
                  !openPages.contains(currentTab))) {
            return false;
          }
          const NavigationNotification(canHandlePop: true).dispatch(context);
          return true;
        },
        child: applyShellTheme(withSystemBars(scaffold, fullscreen: false)),
      ),
    );
  }

  int _selectedNavigationIndexForTab(
    AppNavigationTab currentTab,
    AppNavigationLayoutConfig layout,
  ) {
    final directIndex = layout.persistentTabs.indexOf(currentTab);
    if (directIndex != -1) {
      return directIndex;
    }
    // Overflow destination sits right after persistentTabs — only valid when
    // the layout actually renders one. Wide layout has no overflow slot and
    // no Home destination, so a tab absent from persistentTabs there has no
    // representable selection; clamp to the first destination instead of
    // indexing past the end of NavigationBar's destinations list.
    return layout.usesOverflow ? layout.persistentTabs.length : 0;
  }

  Future<void> _showOverflowDestinations(
    BuildContext context,
    WidgetRef ref,
    StatefulNavigationShell navigationShell,
    AppNavigationLayoutConfig layout,
    List<AppNavigationTab> navigationTabs,
  ) async {
    await showAiroGlassSheet<void>(
      context: context,
      builder: (context) {
        final currentTab = navigationTabs[navigationShell.currentIndex];

        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final tab in layout.overflowTabs)
                ListTile(
                  key: ValueKey('app_nav_overflow_entry_${tab.name}'),
                  leading: Icon(tab.icon),
                  title: Text(tab.label),
                  selected: currentTab == tab,
                  onTap: () {
                    Navigator.of(context).pop();
                    _goToTab(ref, navigationShell, tab.index);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  void _goToTab(
    WidgetRef ref,
    StatefulNavigationShell navigationShell,
    int index,
  ) {
    // Reset fullscreen mode and orientation when changing tabs.
    if (ref.read(isFullscreenModeProvider)) {
      ref.read(isFullscreenModeProvider.notifier).state = false;
      restoreChromeAfterFullscreen();
    }

    ref.read(currentNavigationTabProvider.notifier).state = index;
    navigationShell.goBranch(index);
  }
}

/// Restores shell chrome after a fullscreen surface (player, game) is left.
///
/// Orientation goes back to the system default rather than forced portrait:
/// tablets and foldables already using landscape as their default layout must
/// not be rotated out of it. `packages/feature_iptv` restores the same way on
/// fullscreen exit, so both paths agree.
@visibleForTesting
void restoreChromeAfterFullscreen() {
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setPreferredOrientations(const []);
}

/// The navigation bar with the mini player of the current media tab above it.
class _BottomBar extends ConsumerWidget {
  const _BottomBar({
    required this.currentIndex,
    required this.currentLocation,
    required this.navigationBar,
  });

  final int currentIndex;
  final String currentLocation;
  final Widget navigationBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visibility = ref.watch(miniPlayerVisibilityProvider(currentIndex));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (visibility.showMusicPlayer) const MiniPlayer(),
        // /iptv already shows the player itself; only the tab's other screens
        // (Movies & Shows) need the way back to it.
        if (visibility.showIptvPlayer && !currentLocation.startsWith('/iptv'))
          IPTVMiniPlayer(
            forceVisible: true,
            onWatch: () => context.go(AppNavigationTab.live.path),
          ),
        navigationBar,
      ],
    );
  }
}
