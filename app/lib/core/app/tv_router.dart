/// TV-specific router for Android TV / Fire TV
///
/// Provides simplified navigation for TV with only IPTV-related routes.
/// No bottom navigation - uses grid/sidebar navigation patterns.
library;

import 'dart:async';

import 'package:core_product_shell/core_product_shell.dart';
import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/iptv/phone_media_local_picker.dart';
import '../../features/settings/presentation/screens/settings_hub_screen.dart';
import '../../features/settings/presentation/tv/tv_settings_screen.dart';
import '../onboarding/onboarding_controller.dart';
import '../onboarding/welcome_screen.dart';
import '../platform/device_form_factor.dart';
import 'tv_route_names.dart';
import 'tv_shell.dart';

export 'tv_route_names.dart';

/// Router for TV app
class TvRouter {
  TvRouter._();

  static final GoRouter router = createRouter();

  @visibleForTesting
  static GoRouter createRouter({String initialLocation = TvRouteNames.home}) {
    return GoRouter(
      initialLocation: initialLocation,
      // The canonical deep link is registered with `android:pathPrefix`, so
      // Android hands this router any deeper path under `/airo/iptv` — but
      // `IptvDeepLinkIntent.tryParse` only accepts the exact path (all of its
      // payload rides in query parameters), and no route matches the rest.
      // Without this those links landed on go_router's default red error
      // page, which has no way out on a remote: it is outside the shell, so
      // there is no navigation rail, and BACK closes the app.
      errorBuilder: (context, state) =>
          _TvRouteNotFoundScreen(location: state.uri.toString()),
      // A link that opens a channel still opens it on a first launch.
      redirect: (context, state) =>
          state.matchedLocation == TvRouteNames.home &&
              ProviderScope.containerOf(
                context,
                listen: false,
              ).read(onboardingNeededProvider)
          ? TvRouteNames.welcome
          : null,
      routes: [
        GoRoute(
          path: TvRouteNames.welcome,
          builder: (context, state) => WelcomeScreen(
            content: WelcomeContent.aikaStream,
            tenFoot: !_usesCompactPhoneLayout(context),
            onDone: () => context.go(TvRouteNames.home),
          ),
        ),
        // Preserve old links but keep the TV release auth-free.
        GoRoute(
          path: TvRouteNames.legacyLogin,
          redirect: (context, state) => TvRouteNames.home,
        ),
        // Main TV shell with sidebar navigation
        ShellRoute(
          builder: (context, state, child) => _AdaptiveTvShell(child: child),
          routes: [
            GoRoute(
              path: TvRouteNames.home,
              name: 'tv_home',
              builder: (context, state) => const _AdaptiveHomeScreen(),
            ),
            // One Watch session for /live, /player, and the IPTV deep-link
            // aliases. Moving between those URLs must not remount (and
            // stop) playback; leaving the group to Home/Guide/Settings
            // still disposes the scope.
            ShellRoute(
              builder: (context, state, child) =>
                  _WatchPlaybackScope(child: child),
              routes: [
                GoRoute(
                  path: '/airo/iptv',
                  builder: (context, state) => _AdaptiveLiveTvScreen(
                    deepLinkIntent: IptvDeepLinkIntent.tryParse(state.uri),
                  ),
                ),
                GoRoute(
                  path: '/iptv',
                  builder: (context, state) => _AdaptiveLiveTvScreen(
                    deepLinkIntent: IptvDeepLinkIntent.tryParse(state.uri),
                  ),
                ),
                // Kept for deep links and tests. Watch itself is `/player`.
                GoRoute(
                  path: TvRouteNames.live,
                  name: 'tv_live',
                  builder: (context, state) => const _AdaptiveLiveTvScreen(),
                ),
                GoRoute(
                  path: TvRouteNames.player,
                  name: 'tv_player',
                  builder: (context, state) => const _AdaptiveLiveTvScreen(),
                ),
              ],
            ),
            GoRoute(
              path: TvRouteNames.guide,
              name: 'tv_guide',
              builder: (context, state) => IptvGuideScreen(
                overrideFormFactor: AiroFormFactor.tv,
                onChannelSelected: () => _openPlayer(context),
              ),
            ),
            GoRoute(
              path: TvRouteNames.vod,
              name: 'tv_vod',
              builder: (context, state) =>
                  VodTvScreen(onItemSelected: () => _openPlayer(context)),
            ),
            GoRoute(
              path: TvRouteNames.favorites,
              name: 'tv_favorites',
              builder: (context, state) => TvFavoritesScreen(
                onChannelSelected: () => _openPlayer(context),
              ),
            ),
            GoRoute(
              path: TvRouteNames.settings,
              name: 'tv_settings',
              builder: (context, state) => const AdaptiveTvSettingsScreen(),
            ),
          ],
        ),
      ],
    );
  }
}

/// Shows the channel or movie the viewer just picked on another screen.
///
/// The ten-foot `/player` route opens on a browse grid with no video stage,
/// so it has to be entered fullscreen or the pick is heard but never seen.
void _openPlayer(BuildContext context) {
  if (!_usesTenFootPlayer(context)) {
    context.go(TvRouteNames.player);
    return;
  }
  // A second OK press while the player is opening must not open it twice.
  if (ModalRoute.of(context)?.isCurrent == false) return;
  final container = ProviderScope.containerOf(context, listen: false);
  container.read(resumeLastChannelControllerProvider.notifier).skip();
  container.read(isFullscreenModeProvider.notifier).state = true;
  // Pushed, so Back returns to the same row or search result.
  unawaited(context.push<void>(TvRouteNames.player));
}

bool _usesTenFootPlayer(BuildContext context) =>
    !_usesCompactPhoneLayout(context) &&
    !DeviceFormFactorDetector.isDesktopWindowedSync();

/// Compact (Pixel 9 / phone) Home is the existing IPTV explorer. 10-foot
/// Home is the QR landing or silent dashboard rails.
class _AdaptiveHomeScreen extends ConsumerWidget {
  const _AdaptiveHomeScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (_usesCompactPhoneLayout(context)) {
      // Compact `/` is outside [_WatchPlaybackScope]. Leaving this
      // explorer (Settings `go`, or any other unmount) must still stop
      // audio — IPTVScreen.dispose does not.
      return const _CompactExplorerPlaybackScope();
    }
    return TvHomeScreen(
      onPlayChannel: (_) => _openPlayer(context),
      onSeeAllLiveTv: () {
        // Keep the menu highlight on the screen that is showing.
        ref.read(tvNavigationIndexProvider.notifier).state = 1;
        context.go(TvRouteNames.guide);
      },
    );
  }
}

/// Stops compact Home playback on unmount. No PopScope: Home is the root
/// route, and system Back must still finish the activity.
class _CompactExplorerPlaybackScope extends ConsumerWidget {
  const _CompactExplorerPlaybackScope();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streamingService = ref.watch(iptvStreamingServiceProvider);
    return _CompactExplorerSession(
      streamingService: streamingService,
      child: const _AdaptiveLiveTvScreen(),
    );
  }
}

class _CompactExplorerSession extends StatefulWidget {
  const _CompactExplorerSession({
    required this.streamingService,
    required this.child,
  });

  final VideoPlayerStreamingService streamingService;
  final Widget child;

  @override
  State<_CompactExplorerSession> createState() =>
      _CompactExplorerSessionState();
}

class _CompactExplorerSessionState extends State<_CompactExplorerSession> {
  @override
  void initState() {
    super.initState();
    resetTvWatchStop(widget.streamingService);
  }

  @override
  void dispose() {
    unawaited(awaitTvWatchStop(widget.streamingService));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Owns the live playback session for `/player` and leftover `/live`.
/// Unmounting this scope (rail `go`, Back, or any other leave) calls
/// [VideoPlayerStreamingService.stop] so audio focus and the media session
/// are released. [IPTVScreen.dispose] does not.
class _WatchPlaybackScope extends ConsumerStatefulWidget {
  const _WatchPlaybackScope({required this.child});

  final Widget child;

  @override
  ConsumerState<_WatchPlaybackScope> createState() =>
      _WatchPlaybackScopeState();
}

class _WatchPlaybackScopeState extends ConsumerState<_WatchPlaybackScope> {
  bool _leaving = false;

  /// Leaving full screen returns to the Home or Guide the player was opened
  /// from. Opened by a link there is nothing to return to, and the channel
  /// browser takes over.
  void _returnToOpener() {
    if (_leaving || !GoRouter.of(context).canPop()) return;
    // The browser would otherwise be built just to be animated away, which
    // takes seconds on a stick with a large playlist.
    setState(() => _leaving = true);
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(isFullscreenModeProvider, (wasFullscreen, isFullscreen) {
      if (wasFullscreen == true && !isFullscreen) _returnToOpener();
    });
    if (_leaving) {
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }
    final streamingService = ref.watch(iptvStreamingServiceProvider);
    final isFullscreen = ref.watch(isFullscreenModeProvider);
    return _WatchSession(
      streamingService: streamingService,
      isFullscreen: isFullscreen,
      onLeaveWatch: () async {
        await awaitTvWatchStop(streamingService);
        if (!context.mounted) return;
        ref.read(tvNavigationIndexProvider.notifier).state = 0;
        context.go(TvRouteNames.home);
      },
      child: widget.child,
    );
  }
}

class _WatchSession extends StatefulWidget {
  const _WatchSession({
    required this.streamingService,
    required this.isFullscreen,
    required this.onLeaveWatch,
    required this.child,
  });

  final VideoPlayerStreamingService streamingService;
  final bool isFullscreen;
  final Future<void> Function() onLeaveWatch;
  final Widget child;

  @override
  State<_WatchSession> createState() => _WatchSessionState();
}

class _WatchSessionState extends State<_WatchSession> {
  @override
  void initState() {
    super.initState();
    resetTvWatchStop(widget.streamingService);
    clearTvWatchStopHistory(widget.streamingService);
  }

  @override
  void dispose() {
    unawaited(joinTvWatchStop(widget.streamingService));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Fullscreen Back must reach IPTVScreen.didPopRoute ("exit
      // fullscreen"), not pop Watch. A true canPop here made the last
      // shell page poppable and dumped the live session.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || widget.isFullscreen) return;
        await widget.onLeaveWatch();
      },
      child: widget.child,
    );
  }
}

/// Shown when no route matches — most often a deep link under the
/// `/airo/iptv` prefix that carries a path segment the canonical link shape
/// does not use. Replaces go_router's default error page, which on a remote
/// is a dead end: it renders outside [TvShell], so there is no navigation
/// rail to escape through, and BACK leaves the app.
class _TvRouteNotFoundScreen extends StatelessWidget {
  const _TvRouteNotFoundScreen({required this.location});

  final String location;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link_off, size: 56, color: colors.onSurfaceVariant),
                const SizedBox(height: 20),
                Text(
                  'That link could not be opened',
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  location,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 28),
                TvFocusable(
                  autofocus: true,
                  onSelect: () => context.go(TvRouteNames.home),
                  semanticLabel: 'Go to Home',
                  semanticButton: true,
                  borderRadius: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Go to Home',
                      style: TextStyle(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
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

/// Phones running the TV build get the mobile settings hub (theme picker,
/// audio/playback links); the two-pane [TvSettingsScreen] needs 10-foot
/// width and clips on compact portrait layouts.
class AdaptiveTvSettingsScreen extends StatelessWidget {
  const AdaptiveTvSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (_usesCompactPhoneLayout(context)) {
      return SettingsHubScreen(
        onRootBack: () => context.go(TvRouteNames.home),
        shellId: ShellId.tv,
      );
    }

    return const TvSettingsScreen();
  }
}

class _AdaptiveTvShell extends StatelessWidget {
  const _AdaptiveTvShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (_usesCompactPhoneLayout(context)) {
      return child;
    }

    return TvShell(child: child);
  }
}

class _AdaptiveLiveTvScreen extends ConsumerWidget {
  const _AdaptiveLiveTvScreen({this.deepLinkIntent});

  final IptvDeepLinkIntent? deepLinkIntent;

  Future<void> _openSettings(BuildContext context, WidgetRef ref) async {
    final service = ref.read(iptvStreamingServiceProvider);
    await awaitTvWatchStop(service);
    if (!context.mounted) return;
    // push (not go): settings needs a real Navigator entry so PopScope's
    // canPop is true and the system back gesture (edge-swipe / predictive
    // back) can pop it directly instead of relying on the onRootBack
    // fallback, which only the hardware/AppBar back path exercised.
    context.push(TvRouteNames.settings);
    resetTvWatchStop(service);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (_usesCompactPhoneLayout(context)) {
      return IPTVScreen(
        onSettings: () => unawaited(_openSettings(context, ref)),
        onPickLocalMediaForTv: isGoogleCastSenderPlatform
            ? pickPhoneLocalMediaForTv
            : null,
        deepLinkIntent: deepLinkIntent,
      );
    }

    // A wide window on non-TV hardware only means a real remote-first
    // session when the OS is actually giving it a fixed fullscreen surface.
    // Android's Desktop Windowing (and classic split-screen) instead hands
    // this TV build a resizable, mouse/keyboard-driven window on a phone or
    // tablet -- forcing the 10-foot layout there hid the video preview
    // behind a bare remote-first grid with no visible player (#reported:
    // "desktop mode" screenshot from a Pixel 9 on an external monitor).
    if (DeviceFormFactorDetector.isDesktopWindowedSync()) {
      return IPTVScreen(
        onSettings: () => unawaited(_openSettings(context, ref)),
        onPickLocalMediaForTv: isGoogleCastSenderPlatform
            ? pickPhoneLocalMediaForTv
            : null,
        deepLinkIntent: deepLinkIntent,
      );
    }

    // Wide layouts get the 10-foot AiroTvShell path with phone chrome
    // (app bar, drawer, cast entry) suppressed — the TvShell sidebar owns
    // navigation.
    return IPTVScreen(
      tenFootMode: true,
      suspendInBackground:
          DeviceFormFactorDetector.detectSync(context) == DeviceFormFactor.tv,
      deepLinkIntent: deepLinkIntent,
    );
  }
}

bool _usesCompactPhoneLayout(BuildContext context) {
  // A detected TV always gets the 10-foot layout. TV sticks commonly render
  // 1080p at density 2.0, so their *logical* viewport (960x540) is smaller
  // than a phone's — the size heuristic alone would misclassify every one
  // of them (seen on Fire TV Stick: phone drawer + cast chrome on a TV).
  // Detection is warmed at startup by configureTvSystemChrome(), so the
  // synchronous cached read is populated before the router ever builds.
  if (DeviceFormFactorDetector.detectSync(context) == DeviceFormFactor.tv) {
    return false;
  }
  final size = MediaQuery.sizeOf(context);
  return size.width < 900 || size.height < 600;
}
