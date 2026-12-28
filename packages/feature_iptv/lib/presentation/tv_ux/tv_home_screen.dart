import 'dart:math' as math;

import 'dart:async';

import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';

import '../../application/providers/channel_filters_provider.dart';
import '../../application/providers/guide_providers.dart';
import '../../application/providers/home_category_rails_provider.dart';
import '../../application/providers/iptv_providers.dart';
import '../../product_identity.dart';
import '../widgets/channel_initials.dart';
import '../widgets/channel_load_progress_builder.dart';
import '../widgets/channel_load_error_view.dart';
import '../widgets/labeled_loading_indicator.dart';
import '../widgets/tv_playlist_qr_dialog.dart';
import '../widgets/tv_mini_guide_overlay.dart';
import '../../application/channel_search.dart';
import '../tv/tv_search_field.dart';
import 'browse_grid_tv_peek_controller.dart';
import 'tv_local_media_browser.dart';
import 'tv_playlist_import_success_dialog.dart';
import 'tv_playlist_url_dialog.dart';
import 'widgets/tv_continue_watching_live_rail.dart';

const _focusBleed = 12.0;

/// Matches shell [tvTitleSafeFraction] horizontal inset at 960 logical wide.
const _railEndInset = 24.0;
// Heading row, gap, cards and bottom padding of one rail.
const _railExtent = 240.0;
const _immersiveHeaderHeight = 144.0;
const _previewWidth = _immersiveHeaderHeight * 16 / 9;

/// Long enough that walking along a row does not open a stream per card.
const _previewSettle = Duration(milliseconds: 900);
const _previewStartTimeout = Duration(seconds: 12);

/// Rails visible when Home opens. Only these animate in, and they stay alive
/// so scrolling back never replays the entrance.
const _openingRails = 3;

/// 10-foot Home: QR-primary landing when there is no playlist, silent
/// dashboard rails once channels exist. Play and Guide navigation are
/// callbacks so the app router can wire [TvRouteNames].
class TvHomeScreen extends ConsumerWidget {
  const TvHomeScreen({super.key, this.onPlayChannel, this.onSeeAllLiveTv});

  /// OK on a rail card. The host typically `go`s to Watch after playback
  /// starts. Must not be invoked by import success.
  final ValueChanged<IPTVChannel>? onPlayChannel;

  /// View all on a rail. The Guide's filters for that rail are already set when
  ///  this runs; the host typically `go`s to Guide.
  final VoidCallback? onSeeAllLiveTv;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channelsAsync = ref.watch(iptvChannelsProvider);
    final recentsAsync = ref.watch(recentlyWatchedChannelsProvider);
    final favoritesAsync = ref.watch(favoriteChannelsProvider);

    final showDashboard =
        channelsAsync.hasValue && (channelsAsync.value?.isNotEmpty ?? false);

    return AiroResponsiveScaffold(
      overrideFormFactor: AiroFormFactor.tv,
      useResponsiveCenter: false,
      // Shell paints the full-bleed gradient; opaque Home would frame it.
      backgroundColor: showDashboard
          ? Colors.transparent
          : Theme.of(context).colorScheme.surface,
      padding: EdgeInsets.zero,
      body: channelsAsync.when(
        loading: () => const _TvHomeLoadingSkeleton(
          status: ChannelLoadProgressBuilder(
            fallbackLabel: 'Loading channels...',
          ),
        ),
        error: (error, _) => ChannelLoadErrorView(
          message: 'Could not load channels: $error',
          onRetry: () => invalidateChannelLibraries(ref),
        ),
        data: (channels) {
          if (channels.isEmpty) {
            return _TvHomeEmptyLanding(onPlayChannel: onPlayChannel);
          }
          if (recentsAsync.isLoading || favoritesAsync.isLoading) {
            return const _TvHomeLoadingSkeleton(
              status: LabeledLoadingIndicator(label: 'Loading home rails...'),
            );
          }
          return _TvHomeDashboard(
            channels: channels,
            recents: recentsAsync.value ?? const [],
            favorites: favoritesAsync.value ?? const [],
            onPlayChannel: onPlayChannel,
            onSeeAllLiveTv: onSeeAllLiveTv,
          );
        },
      ),
    );
  }
}

class _HeaderFocus {
  const _HeaderFocus({required this.channel, required this.isContinueWatching});

  final IPTVChannel channel;
  final bool isContinueWatching;
}

class _TvHomeLoadingSkeleton extends StatelessWidget {
  const _TvHomeLoadingSkeleton({required this.status});

  /// What is loading, shown over the placeholder rails.
  final Widget status;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildPlaceholder(),
        Align(alignment: Alignment.bottomCenter, child: status),
      ],
    );
  }

  Widget _buildPlaceholder() {
    return AiroSkeletonPulse(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(left: AiroSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: _immersiveHeaderHeight,
              padding: const EdgeInsets.only(
                left: _focusBleed,
                right: _railEndInset,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: const [
                        AiroSkeletonBox(width: 280, height: 28, radius: 6),
                        SizedBox(height: AiroSpacing.sm),
                        AiroSkeletonBox(width: 140, height: 18, radius: 6),
                        SizedBox(height: AiroSpacing.sm),
                        AiroSkeletonBox(width: 220, height: 14, radius: 6),
                      ],
                    ),
                  ),
                  const AiroSkeletonBox(width: 180, height: 100, radius: 12),
                ],
              ),
            ),
            const SizedBox(height: AiroSpacing.md),
            const _SkeletonRail(),
            const SizedBox(height: AiroSpacing.lg),
            const _SkeletonRail(),
          ],
        ),
      ),
    );
  }
}

class _SkeletonRail extends StatelessWidget {
  const _SkeletonRail();

  @override
  Widget build(BuildContext context) {
    final cardH = MediaCard.railHeightFor(MediaCardVariant.standard);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: _focusBleed, bottom: AiroSpacing.md),
          child: AiroSkeletonBox(width: 160, height: 22, radius: 6),
        ),
        SizedBox(
          height: cardH,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.only(
              left: _focusBleed,
              right: _railEndInset,
            ),
            itemCount: 5,
            separatorBuilder: (_, _) => const SizedBox(width: AiroSpacing.md),
            itemBuilder: (_, _) => AiroSkeletonBox(
              width: MediaCard.landscapeWidth,
              height: cardH,
              radius: 12,
            ),
          ),
        ),
      ],
    );
  }
}

class _TvHomeEmptyLanding extends ConsumerWidget {
  const _TvHomeEmptyLanding({this.onPlayChannel});

  final ValueChanged<IPTVChannel>? onPlayChannel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final capabilities = ref
        .watch(localMediaLibraryCapabilitiesProvider)
        .asData
        ?.value;

    return TvOverscanSafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AiroSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      TvStoreProduct.displayName,
                      style: AiroTypography.headlineMedium.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: AiroSpacing.sm),
                    Text(
                      'Your media. Your player.',
                      style: AiroTypography.bodyLarge.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AiroSpacing.lg),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(
                              AiroSpacing.radiusMd,
                            ),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: TvPlaylistQrPanel(
                            showHeading: false,
                            showCancel: false,
                            restartAfterResult: true,
                            onUrlSubmitted: (url) =>
                                _openUrlImport(context, initialUrl: url),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AiroSpacing.lg),
                    Wrap(
                      spacing: AiroSpacing.md,
                      runSpacing: AiroSpacing.md,
                      children: [
                        _SecondaryAction(
                          autofocus: true,
                          label: 'Or enter URL manually',
                          icon: Icons.link,
                          onSelect: () => unawaited(_openUrlImport(context)),
                        ),
                        if (capabilities?.removableStorage == true)
                          _SecondaryAction(
                            label: 'Browse USB',
                            icon: Icons.usb,
                            onSelect: () => unawaited(
                              browseTvUsb(context, ref, onPlayChannel),
                            ),
                          ),
                        if (capabilities?.dlnaUpnp == true)
                          _SecondaryAction(
                            label: 'Browse network',
                            icon: Icons.devices_other,
                            onSelect: () => unawaited(
                              browseTvNetwork(context, ref, onPlayChannel),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SecondaryAction extends StatelessWidget {
  const _SecondaryAction({
    required this.label,
    required this.icon,
    required this.onSelect,
    this.autofocus = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onSelect;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TvFocusable(
      autofocus: autofocus,
      semanticLabel: label,
      semanticButton: true,
      onSelect: onSelect,
      borderRadius: AiroSpacing.radiusMd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AiroSpacing.tvMinTarget),
        child: OutlinedButton.icon(
          onPressed: onSelect,
          icon: Icon(icon),
          label: Text(
            label,
            style: AiroTypography.labelLarge.copyWith(color: colors.onSurface),
          ),
        ),
      ),
    );
  }
}

class _TvHomeDashboard extends ConsumerStatefulWidget {
  const _TvHomeDashboard({
    required this.channels,
    required this.recents,
    required this.favorites,
    this.onPlayChannel,
    this.onSeeAllLiveTv,
  });

  final List<IPTVChannel> channels;
  final List<IPTVChannel> recents;
  final List<IPTVChannel> favorites;
  final ValueChanged<IPTVChannel>? onPlayChannel;
  final VoidCallback? onSeeAllLiveTv;

  @override
  ConsumerState<_TvHomeDashboard> createState() => _TvHomeDashboardState();
}

class _TvHomeDashboardState extends ConsumerState<_TvHomeDashboard>
    with WidgetsBindingObserver {
  late final ValueNotifier<_HeaderFocus> _focusedChannel;

  // Always muted: moving through rows must not blast each channel's sound.
  late final BrowseGridTvPeekController _preview;

  final _search = TextEditingController();
  List<IPTVChannel> _results = const [];

  /// Holds the rows, or the search results in their place.
  final _rowsRegion = FocusNode(
    debugLabel: 'Home rows',
    canRequestFocus: false,
    skipTraversal: true,
  );

  bool get _searching => _search.text.trim().isNotEmpty;

  /// Whether another screen, such as the player, is on top of Home.
  bool _covered = false;
  Stopwatch? _sinceUncovered;

  /// Fire OS can report one Back press twice. The first left the player, so the
  /// second must not also close the search the channel was picked from.
  bool get _isRepeatedBack {
    final since = _sinceUncovered;
    return _covered || (since != null && since.elapsedMilliseconds < 800);
  }

  @override
  void initState() {
    super.initState();
    _focusedChannel = ValueNotifier(_defaultFocus());
    final createPreview = ref.read(tvMiniGuidePreviewFactoryProvider);
    _preview = BrowseGridTvPeekController(
      previewFactory: createPreview,
      settle: _previewSettle,
      startTimeout: _previewStartTimeout,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    _focusedChannel.addListener(_startPreview);
    WidgetsBinding.instance.addObserver(this);
  }

  void _startPreview() {
    if (_covered) return;
    // Autoplaying video is motion the viewer asked the system to avoid.
    if (MediaQuery.disableAnimationsOf(context)) return;
    _preview.onTileFocused(_focusedChannel.value.channel);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The player opens on top of Home, and needs the decoder to itself.
    final wasCovered = _covered;
    _covered = !(ModalRoute.isCurrentOf(context) ?? true);
    if (_covered) {
      if (!wasCovered) unawaited(_preview.releaseBeforePlay());
      return;
    }
    _startPreview();
    if (wasCovered) {
      _sinceUncovered = Stopwatch()..start();
      _preview.restart();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_covered) return;
      _preview.restart();
    } else {
      unawaited(_preview.releaseBeforePlay());
    }
  }

  @override
  void didUpdateWidget(covariant _TvHomeDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final stillPresent = [
      ...widget.recents,
      ...widget.channels,
    ].any((c) => c.id == _focusedChannel.value.channel.id);
    if (!stillPresent) {
      _focusedChannel.value = _defaultFocus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _preview.dispose();
    _focusedChannel.dispose();
    _search.dispose();
    _rowsRegion.dispose();
    super.dispose();
  }

  _HeaderFocus _defaultFocus() {
    if (widget.recents.isNotEmpty) {
      return _HeaderFocus(
        channel: widget.recents.first,
        isContinueWatching: true,
      );
    }
    return _HeaderFocus(
      channel: _channelRails(
        ref.read(homeCategoryRailsProvider),
      ).first.channels.first,
      isContinueWatching: false,
    );
  }

  void _setFocus(IPTVChannel channel, {required bool isContinueWatching}) {
    final next = _HeaderFocus(
      channel: channel,
      isContinueWatching: isContinueWatching,
    );
    if (_focusedChannel.value.channel.id == next.channel.id &&
        _focusedChannel.value.isContinueWatching == next.isContinueWatching) {
      return;
    }
    _focusedChannel.value = next;
  }

  /// Every rail below Continue Watching, top to bottom.
  List<HomeChannelRail> _channelRails(List<HomeChannelRail> categories) => [
    if (widget.favorites.isNotEmpty)
      HomeChannelRail(
        title: 'Your Favorites',
        channels: widget.favorites
            .take(homeRailChannelLimit)
            .toList(growable: false),
        totalCount: widget.favorites.length,
        favoritesOnly: true,
      ),
    ...categories,
    HomeChannelRail(
      title: 'Live TV',
      channels: pickHomeRailChannels(widget.channels),
      totalCount: widget.channels.length,
    ),
  ];

  void _onSearchChanged(String query) {
    setState(() {
      _results = searchChannels(
        channels: widget.channels,
        query: query,
        hiddenGroupIds: ref.read(hiddenGroupIdsProvider).value ?? const {},
        regionCountry: ref.read(regionResolutionProvider).value?.countryCode,
      );
    });
  }

  /// Waits a frame, so results typed just now are on screen.
  Future<bool> _focusRows() async {
    await WidgetsBinding.instance.endOfFrame;
    return mounted && focusFirstInRegion(_rowsRegion);
  }

  void _closeSearch() {
    _search.clear();
    _onSearchChanged('');
    unawaited(_focusRows());
  }

  void _viewAll(HomeChannelRail rail) {
    ref.read(guideSearchQueryProvider.notifier).state = '';
    ref.read(guideFavoritesOnlyProvider.notifier).state = rail.favoritesOnly;
    ref.read(guideCategoryFilterProvider.notifier).state = rail.category;
    ref.read(guideCountryFilterProvider.notifier).state = rail.country;
    unawaited(_preview.releaseBeforePlay());
    widget.onSeeAllLiveTv?.call();
  }

  @override
  Widget build(BuildContext context) {
    final rails = _channelRails(ref.watch(homeCategoryRailsProvider));
    final hasRecents = widget.recents.isNotEmpty;
    final viewerCountry = ref
        .watch(regionResolutionProvider)
        .value
        ?.countryCode;

    Widget buildRail(BuildContext context, int index) {
      if (hasRecents && index == 0) {
        return TvContinueWatchingLiveRail(
          channels: widget.recents,
          onPlayChannel: _play,
          autofocusFirst: true,
          showRemoveHint: false,
          showResumeBadge: false,
          onFocusChannel: (channel) =>
              _setFocus(channel, isContinueWatching: true),
        );
      }
      final rail = rails[hasRecents ? index - 1 : index];
      return _HomeRail(
        rail: rail,
        autofocusFirst: index == 0,
        onPlay: _play,
        onFocusChannel: (channel) =>
            _setFocus(channel, isContinueWatching: false),
        onViewAll: () => _viewAll(rail),
      );
    }

    final searchField = TvSearchField(
      controller: _search,
      label: 'Search channels',
      hint: 'Search channels, categories or countries',
      compact: true,
      onChanged: _onSearchChanged,
      onMoveToResults: _focusRows,
    );

    // Shell owns top/bottom safe inset; Home bleeds rails off the right.
    final content = Padding(
      padding: const EdgeInsets.only(left: AiroSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<_HeaderFocus>(
            valueListenable: _focusedChannel,
            builder: (context, focus, _) {
              return _ImmersiveHeader(
                focus: focus,
                viewerCountry: viewerCountry,
                searchField: searchField,
                previewVideo: _preview.previewView,
                previewLoading: _preview.isStartingPreview,
              );
            },
          ),
          Expanded(
            child: Focus(
              focusNode: _rowsRegion,
              canRequestFocus: false,
              skipTraversal: true,
              child: _searching
                  ? _SearchResults(
                      query: _search.text.trim(),
                      results: _results,
                      onPlay: _play,
                      onFocusChannel: (channel) =>
                          _setFocus(channel, isContinueWatching: false),
                    )
                  : LayoutBuilder(
                      builder: (context, viewport) => ListView.builder(
                        padding: EdgeInsets.only(
                          // Room for the last rail to scroll up to the top as well.
                          bottom: math.max(
                            AiroSpacing.lg,
                            viewport.maxHeight - _railExtent,
                          ),
                        ),
                        // Up and Down can only reach a rail that is already built.
                        scrollCacheExtent: const ScrollCacheExtent.pixels(
                          _railExtent * 1.5,
                        ),
                        itemCount: rails.length + (hasRecents ? 1 : 0),
                        itemBuilder: (context, index) {
                          final rail = _SnapOnFocus(
                            child: buildRail(context, index),
                          );
                          if (index >= _openingRails) return rail;
                          return _KeepAlive(
                            child: AiroEntrance(
                              delay: Duration(milliseconds: 60 * index),
                              child: rail,
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching && !_isRepeatedBack) _closeSearch();
      },
      child: content,
    );
  }

  Future<void> _play(IPTVChannel channel) async {
    // Watch needs the decoder, and small sticks have only one to give.
    await _preview.releaseBeforePlay();
    if (!mounted) return;
    ref.read(iptvStreamingServiceProvider).playChannel(channel);
    widget.onPlayChannel?.call(channel);
  }
}

class _ImmersiveHeader extends StatelessWidget {
  const _ImmersiveHeader({
    required this.focus,
    required this.viewerCountry,
    required this.searchField,
    required this.previewVideo,
    required this.previewLoading,
  });

  final _HeaderFocus focus;
  final String? viewerCountry;
  final Widget searchField;
  final Widget? previewVideo;
  final bool previewLoading;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final channel = focus.channel;
    final secondary = AiroTypography.bodySmall.copyWith(
      color: colors.onSurfaceVariant,
    );
    final details = [
      ?categoryDisplayLabel(channel.group),
      if (channel.country?.isNotEmpty ?? false)
        countryDisplayLabel(channel.country),
    ].join('  ·  ');

    return SizedBox(
      height: _immersiveHeaderHeight,
      child: Padding(
        padding: const EdgeInsets.only(left: _focusBleed, right: _railEndInset),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Expanded(child: searchField),
                      if (viewerCountry != null) ...[
                        const SizedBox(width: AiroSpacing.md),
                        Icon(
                          Icons.location_on_outlined,
                          size: 16,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AiroSpacing.xs),
                        Text(
                          countryDisplayLabel(viewerCountry),
                          semanticsLabel:
                              'Your country: '
                              '${countryDisplayLabel(viewerCountry)}',
                          style: secondary,
                        ),
                      ],
                    ],
                  ),
                  ExcludeFocus(
                    child: IgnorePointer(
                      child: AnimatedSwitcher(
                        duration: AiroMotion.resolve(
                          context,
                          AiroMotion.spatial,
                        ),
                        switchInCurve: AiroMotion.emphasis,
                        switchOutCurve: AiroMotion.exit,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [...previous, ?current],
                        ),
                        child: Column(
                          key: ValueKey(
                            'header-${channel.id}-'
                            '${focus.isContinueWatching}',
                          ),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              channel.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AiroTypography.headlineMedium.copyWith(
                                color: colors.onSurface,
                              ),
                            ),
                            const SizedBox(height: AiroSpacing.xs),
                            Row(
                              children: [
                                _HeaderLivePill(),
                                const SizedBox(width: AiroSpacing.sm),
                                Flexible(
                                  child: Text(
                                    details,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AiroTypography.bodyMedium.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AiroSpacing.xs),
                            Text(
                              focus.isContinueWatching
                                  ? 'Press OK to resume  ·  Hold OK to remove'
                                  : 'Press OK to watch',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: secondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AiroSpacing.lg),
            ExcludeFocus(
              child: IgnorePointer(
                child: _HeaderPreview(
                  channel: channel,
                  video: previewVideo,
                  loading: previewLoading,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live picture of the focused channel. Its logo stands in while the stream
/// opens, and stays when the channel cannot play.
class _HeaderPreview extends StatelessWidget {
  const _HeaderPreview({
    required this.channel,
    required this.video,
    required this.loading,
  });

  final IPTVChannel channel;
  final Widget? video;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ClipRRect(
      key: const ValueKey('tv-home-preview'),
      borderRadius: BorderRadius.circular(AiroSpacing.radiusMd),
      child: SizedBox(
        width: _previewWidth,
        height: _immersiveHeaderHeight,
        child: ColoredBox(
          color: colors.surfaceContainerHighest,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AiroChannelArtwork(
                logoUrl: channel.logoUrl,
                name: channel.name,
                initials: channelInitials(channel.name),
                padding: const EdgeInsets.all(AiroSpacing.xl),
                showBackground: false,
              ),
              if (video != null) ColoredBox(color: Colors.black, child: video),
              if (loading)
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: LinearProgressIndicator(minHeight: 2),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderLivePill extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const onLive = Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Color.lerp(AiroColors.live, Colors.black, 0.14),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(
        'LIVE',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: onLive,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Aligns a whole rail to the top of the viewport when focus enters it, so the
/// neighbouring rail is never left cut in half under the header.
class _SnapOnFocus extends StatelessWidget {
  const _SnapOnFocus({required this.child});

  final Widget child;

  /// Right on the last card stays there. Spatial traversal would otherwise
  /// jump to whichever other row happens to reach further right.
  static KeyEventResult _stopAtRowEnd(FocusNode rail, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return KeyEventResult.ignored;
    final hasNext = rail.traversalDescendants.any(
      (node) => node.rect.left > focused.rect.left + 1,
    );
    return hasNext ? KeyEventResult.ignored : KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _stopAtRowEnd,
      onFocusChange: (focused) {
        if (!focused) return;
        // Two frames: TvFocusable scrolls on the first, and the last animation
        // on a scroll position wins.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            Scrollable.ensureVisible(
              context,
              duration: AiroMotion.resolve(context, AiroMotion.standard),
              curve: AiroMotion.emphasis,
            );
          });
          WidgetsBinding.instance.scheduleFrame();
        });
      },
      // Inside the snapped area, so the title never touches the header.
      child: Padding(
        padding: const EdgeInsets.only(top: AiroSpacing.md),
        child: child,
      ),
    );
  }
}

/// Takes the place of the rows while there is text in the search box.
class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.query,
    required this.results,
    required this.onPlay,
    required this.onFocusChannel,
  });

  final String query;
  final List<IPTVChannel> results;
  final ValueChanged<IPTVChannel> onPlay;
  final ValueChanged<IPTVChannel> onFocusChannel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: _focusBleed,
            top: AiroSpacing.lg,
          ),
          child: Text(
            results.isEmpty
                ? 'No channels match "$query"'
                : 'Results for "$query"',
            style: AiroTypography.titleLarge.copyWith(color: colors.onSurface),
          ),
        ),
        Expanded(
          child: GridView.builder(
            // Starts at the top again for every new search.
            key: ValueKey('home-search-$query'),
            padding: const EdgeInsets.only(
              left: _focusBleed,
              right: _railEndInset,
              top: AiroSpacing.md,
              bottom: AiroSpacing.lg,
            ),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisExtent: MediaCard.railHeightFor(
                MediaCardVariant.standard,
              ),
              crossAxisSpacing: AiroSpacing.md,
              mainAxisSpacing: AiroSpacing.md,
            ),
            itemCount: results.length,
            itemBuilder: (context, index) {
              final channel = results[index];
              return MediaCard(
                key: ValueKey(channel.id),
                name: channel.name,
                subtitle: categoryDisplayLabel(channel.group),
                logoUrl: channel.logoUrl,
                initials: channelInitials(channel.name),
                onTap: () => onPlay(channel),
                onFocus: () => onFocusChannel(channel),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HomeRail extends StatefulWidget {
  const _HomeRail({
    required this.rail,
    required this.autofocusFirst,
    required this.onPlay,
    required this.onFocusChannel,
    required this.onViewAll,
  });

  final HomeChannelRail rail;
  final bool autofocusFirst;
  final ValueChanged<IPTVChannel> onPlay;
  final ValueChanged<IPTVChannel> onFocusChannel;
  final VoidCallback onViewAll;

  @override
  State<_HomeRail> createState() => _HomeRailState();
}

class _HomeRailState extends State<_HomeRail> {
  /// Up from the cards leads here. Skipped by traversal, so Down still goes
  /// from one row of channels straight to the next.
  final _viewAllFocus = FocusNode(
    debugLabel: 'Home view all',
    skipTraversal: true,
  );

  @override
  void dispose() {
    _viewAllFocus.dispose();
    super.dispose();
  }

  /// The card Up came from. Leaving View all keeps to its column, not to the
  /// column View all happens to sit in.
  FocusNode? _cameFrom;

  KeyEventResult _handleCardKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    _cameFrom = FocusManager.instance.primaryFocus;
    _viewAllFocus.requestFocus();
    return KeyEventResult.handled;
  }

  KeyEventResult _handleViewAllKey(FocusNode _, KeyEvent event) {
    // Nothing sits to the right; traversal would pick a distant card.
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.handled;
    }
    final card = _cameFrom;
    if (event is KeyUpEvent ||
        card == null ||
        !(card.context?.mounted ?? false)) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      card.requestFocus();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      return _focusRowAbove(card.rect.center.dx)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  bool _focusRowAbove(double column) {
    final top = _viewAllFocus.rect.top;
    FocusNode? best;
    for (final node
        in _viewAllFocus.enclosingScope?.traversalDescendants ??
            const <FocusNode>[]) {
      // Kept-alive rows outside the list are still here, with no real position.
      if (node.context == null || !node.rect.isFinite) continue;
      if (node.rect.center.dy >= top) continue;
      final current = best?.rect;
      final rect = node.rect;
      final nearerRow = current == null || rect.center.dy > current.bottom;
      final sameRow = current != null && rect.bottom > current.center.dy;
      if (nearerRow ||
          (sameRow &&
              (rect.center.dx - column).abs() <
                  (current.center.dx - column).abs())) {
        best = node;
      }
    }
    best?.requestFocus();
    return best != null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rail = widget.rail;
    final channels = rail.channels;
    return Padding(
      padding: const EdgeInsets.only(bottom: AiroSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(
              bottom: AiroSpacing.md,
              left: _focusBleed,
            ),
            child: Row(
              children: [
                Text(
                  rail.title,
                  style: AiroTypography.titleLarge.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(width: AiroSpacing.md),
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: _handleViewAllKey,
                  child: TvFocusable(
                    focusNode: _viewAllFocus,
                    semanticLabel:
                        'View all ${rail.title}, ${rail.totalCount} channels',
                    semanticButton: true,
                    onSelect: widget.onViewAll,
                    borderRadius: AiroSpacing.radiusSm,
                    showScaleEffect: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AiroSpacing.sm,
                        vertical: AiroSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          Text(
                            'View all',
                            style: AiroTypography.labelLarge.copyWith(
                              color: colors.primary,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: colors.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleCardKey,
            child: SizedBox(
              height:
                  MediaCard.railHeightFor(MediaCardVariant.standard) +
                  _focusBleed,
              child: ListView.separated(
                // Keeps the row's sideways position when it scrolls out and
                // back.
                key: PageStorageKey('home-rail-${rail.title}'),
                clipBehavior: Clip.none,
                padding: const EdgeInsets.only(
                  left: _focusBleed,
                  right: _railEndInset,
                  top: _focusBleed / 2,
                ),
                scrollDirection: Axis.horizontal,
                itemCount: channels.length + 1,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AiroSpacing.md),
                itemBuilder: (context, index) {
                  if (index == channels.length) {
                    return _RevealWithMargin(
                      child: _ViewAllCard(
                        rail: rail,
                        onSelect: widget.onViewAll,
                      ),
                    );
                  }
                  final channel = channels[index];
                  // No LIVE badge: the header already says so, and it would
                  // cover part of the logo.
                  return _RevealWithMargin(
                    key: ValueKey(channel.id),
                    child: MediaCard(
                      name: channel.name,
                      subtitle: categoryDisplayLabel(channel.group),
                      logoUrl: channel.logoUrl,
                      initials: channelInitials(channel.name),
                      autofocus: widget.autofocusFirst && index == 0,
                      onTap: () => widget.onPlay(channel),
                      onFocus: () => widget.onFocusChannel(channel),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Scrolls a row far enough that the focused card and its ring stay inside the
/// TV-safe margin. [TvFocusable] alone stops with the card on the screen edge.
class _RevealWithMargin extends StatelessWidget {
  const _RevealWithMargin({super.key, required this.child});

  final Widget child;

  void _reveal(BuildContext context) {
    if (!context.mounted) return;
    final card = context.findRenderObject();
    final viewport = RenderAbstractViewport.maybeOf(card);
    if (card is! RenderBox || !card.hasSize || viewport == null) return;
    final rect = Rect.fromLTRB(
      -_railEndInset,
      0,
      card.size.width + _railEndInset,
      card.size.height,
    );
    final position = Scrollable.of(context).position;
    // The row may scroll only as far as showing the right side needs, and never
    // past the left side.
    final toShowRight = viewport.getOffsetToReveal(card, 1, rect: rect).offset;
    final toShowLeft = viewport.getOffsetToReveal(card, 0, rect: rect).offset;
    final target = math
        .min(math.max(position.pixels, toShowRight), toShowLeft)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    position.animateTo(
      target,
      duration: TvFocusConstants.focusAnimationDuration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) return;
        // After TvFocusable's own scroll, which starts on the next frame.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(context));
          WidgetsBinding.instance.scheduleFrame();
        });
      },
      child: child,
    );
  }
}

/// Last card of a rail, for a viewer who has already walked to its end.
class _ViewAllCard extends StatelessWidget {
  const _ViewAllCard({required this.rail, required this.onSelect});

  final HomeChannelRail rail;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.topCenter,
      child: TvFocusable(
        semanticLabel: 'View all ${rail.title}, ${rail.totalCount} channels',
        semanticButton: true,
        onSelect: onSelect,
        borderRadius: AiroSpacing.radiusMd,
        child: GestureDetector(
          onTap: onSelect,
          child: Container(
            width: MediaCard.landscapeWidth,
            height: MediaCard.landscapeThumbHeight,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AiroSpacing.radiusMd),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'View all',
                  style: AiroTypography.labelLarge.copyWith(
                    color: colors.primary,
                  ),
                ),
                Text(
                  '${rail.totalCount} channels',
                  style: AiroTypography.bodySmall.copyWith(
                    color: colors.onSurfaceVariant,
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

Future<void> _openUrlImport(BuildContext context, {String? initialUrl}) async {
  final navigator = Navigator.of(context);
  final summary = await showDialog<TvPlaylistImportSummary>(
    context: context,
    builder: (dialogContext) {
      final viewInsets = MediaQuery.viewInsetsOf(dialogContext);
      final size = MediaQuery.sizeOf(dialogContext);
      return Dialog(
        insetPadding: const EdgeInsets.all(AiroSpacing.lg),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 560,
          height: (size.height - viewInsets.bottom - 96).clamp(320.0, 560.0),
          child: TvPlaylistUrlDialog(initialUrl: initialUrl),
        ),
      );
    },
  );
  if (!navigator.mounted || summary == null) return;
  await showDialog<void>(
    context: navigator.context,
    builder: (_) => TvPlaylistImportSuccessDialog.fromSummary(summary),
  );
}
