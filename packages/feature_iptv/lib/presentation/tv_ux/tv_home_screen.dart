import 'dart:math' as math;

import 'dart:async';

import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';

import '../../application/providers/iptv_providers.dart';
import '../../product_identity.dart';
import '../widgets/channel_initials.dart';
import '../widgets/channel_load_error_view.dart';
import '../widgets/tv_playlist_qr_dialog.dart';
import 'tv_local_media_browser.dart';
import 'tv_playlist_import_success_dialog.dart';
import 'tv_playlist_url_dialog.dart';
import 'widgets/tv_continue_watching_live_rail.dart';

const _liveTvRailLimit = 12;
const _focusBleed = 12.0;

/// Matches shell [tvTitleSafeFraction] horizontal inset at 960 logical wide.
const _railEndInset = 24.0;
// Heading row, gap, cards and bottom padding of one rail.
const _railExtent = 266.0;
const _immersiveHeaderHeight = 132.0;

/// 10-foot Home: QR-primary landing when there is no playlist, silent
/// dashboard rails once channels exist. Play and Guide navigation are
/// callbacks so the app router can wire [TvRouteNames].
class TvHomeScreen extends ConsumerWidget {
  const TvHomeScreen({super.key, this.onPlayChannel, this.onSeeAllLiveTv});

  /// OK on a rail card. The host typically `go`s to Watch after playback
  /// starts. Must not be invoked by import success.
  final ValueChanged<IPTVChannel>? onPlayChannel;

  /// See all on the Live TV rail. The host typically `go`s to Guide.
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
        loading: () => const _TvHomeLoadingSkeleton(),
        error: (error, _) => ChannelLoadErrorView(
          message: 'Could not load channels: $error',
          onRetry: () => invalidateChannelLibraries(ref),
        ),
        data: (channels) {
          if (channels.isEmpty) {
            return _TvHomeEmptyLanding(onPlayChannel: onPlayChannel);
          }
          if (recentsAsync.isLoading || favoritesAsync.isLoading) {
            return const _TvHomeLoadingSkeleton();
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
  const _TvHomeLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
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

class _TvHomeDashboardState extends ConsumerState<_TvHomeDashboard> {
  late final ValueNotifier<_HeaderFocus> _focusedChannel;

  @override
  void initState() {
    super.initState();
    _focusedChannel = ValueNotifier(_defaultFocus());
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
    _focusedChannel.dispose();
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
      channel: widget.channels.first,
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

  @override
  Widget build(BuildContext context) {
    final liveTv = widget.channels
        .take(_liveTvRailLimit)
        .toList(growable: false);
    final rails = <_HomeRailSpec>[
      if (liveTv.isNotEmpty)
        _HomeRailSpec(
          title: 'Live TV',
          channels: liveTv,
          onSeeAll: () => widget.onSeeAllLiveTv?.call(),
        ),
      if (widget.favorites.isNotEmpty)
        _HomeRailSpec(
          title: 'Your Favorites',
          channels: widget.favorites
              .take(_liveTvRailLimit)
              .toList(growable: false),
        ),
    ];

    var assignedAutofocus = widget.recents.isNotEmpty;
    final railWidgets = [
      for (final rail in rails)
        _HomeRail(
          title: rail.title,
          onSeeAll: rail.onSeeAll,
          children: [
            for (final channel in rail.channels)
              MediaCard(
                key: ValueKey(channel.id),
                name: channel.name,
                subtitle: channel.group,
                logoUrl: channel.logoUrl,
                initials: channelInitials(channel.name),
                // No LIVE badge: the rail title and the header already say so,
                // and it would cover part of the logo.
                autofocus: () {
                  if (assignedAutofocus) return false;
                  assignedAutofocus = true;
                  return true;
                }(),
                onTap: () => _play(channel),
                onFocus: () => _setFocus(channel, isContinueWatching: false),
              ),
          ],
        ),
    ];

    // Shell owns top/bottom safe inset; Home bleeds rails off the right.
    return Padding(
      padding: const EdgeInsets.only(left: AiroSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<_HeaderFocus>(
            valueListenable: _focusedChannel,
            builder: (context, focus, _) {
              return _ImmersiveHeader(focus: focus);
            },
          ),
          Expanded(
            // A Column, not a lazy list: a rail scrolled out and back would be
            // rebuilt and replay its entrance.
            child: LayoutBuilder(
              builder: (context, viewport) => SingleChildScrollView(
                padding: EdgeInsets.only(
                  // Room for the last rail to scroll up to the top as well.
                  bottom: math.max(
                    AiroSpacing.lg,
                    viewport.maxHeight - _railExtent,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.recents.isNotEmpty)
                      AiroEntrance(
                        child: _SnapOnFocus(
                          child: TvContinueWatchingLiveRail(
                            channels: widget.recents,
                            onPlayChannel: _play,
                            autofocusFirst: true,
                            showRemoveHint: false,
                            showResumeBadge: false,
                            onFocusChannel: (channel) =>
                                _setFocus(channel, isContinueWatching: true),
                          ),
                        ),
                      ),
                    for (var i = 0; i < railWidgets.length; i++)
                      AiroEntrance(
                        delay: Duration(
                          milliseconds:
                              60 * (widget.recents.isEmpty ? i : i + 1),
                        ),
                        child: _SnapOnFocus(child: railWidgets[i]),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _play(IPTVChannel channel) {
    // Watch owns the decoder after OK; Home has no preview player.
    ref.read(iptvStreamingServiceProvider).playChannel(channel);
    widget.onPlayChannel?.call(channel);
  }
}

class _ImmersiveHeader extends StatelessWidget {
  const _ImmersiveHeader({required this.focus});

  final _HeaderFocus focus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final channel = focus.channel;
    final hint = focus.isContinueWatching
        ? 'Press OK to resume  ·  Hold OK to remove'
        : 'Press OK to watch';
    final duration = AiroMotion.resolve(context, AiroMotion.spatial);

    return ExcludeFocus(
      child: IgnorePointer(
        child: SizedBox(
          height: _immersiveHeaderHeight,
          child: Padding(
            padding: const EdgeInsets.only(left: _focusBleed),
            child: AnimatedSwitcher(
              duration: duration,
              switchInCurve: AiroMotion.emphasis,
              switchOutCurve: AiroMotion.exit,
              child: Row(
                key: ValueKey(
                  'header-${channel.id}-'
                  '${focus.isContinueWatching}',
                ),
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          channel.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AiroTypography.headlineMedium.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: AiroSpacing.sm),
                        Row(
                          children: [
                            _HeaderLivePill(),
                            if (channel.group.isNotEmpty) ...[
                              const SizedBox(width: AiroSpacing.sm),
                              Flexible(
                                child: Text(
                                  channel.group,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AiroTypography.bodyMedium.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AiroSpacing.sm),
                        Text(
                          hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AiroTypography.bodySmall.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AiroSpacing.md),
                  SizedBox(
                    width: 260,
                    height: _immersiveHeaderHeight,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Soft light behind the logo that melts into the page, so
                        // dark logos stay readable without a boxed edge.
                        Transform.scale(
                          scaleX: 1.9,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                colors: [
                                  Color.lerp(
                                    colors.surface,
                                    colors.onSurface,
                                    0.2,
                                  )!,
                                  colors.surface,
                                ],
                              ),
                            ),
                          ),
                        ),
                        AiroChannelArtwork(
                          logoUrl: channel.logoUrl,
                          name: channel.name,
                          initials: channelInitials(channel.name),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AiroSpacing.xxl,
                            vertical: AiroSpacing.lg,
                          ),
                          showBackground: false,
                        ),
                      ],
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

class _HomeRailSpec {
  const _HomeRailSpec({
    required this.title,
    required this.channels,
    this.onSeeAll,
  });

  final String title;
  final List<IPTVChannel> channels;
  final VoidCallback? onSeeAll;
}

/// Aligns a whole rail to the top of the viewport when focus enters it, so the
/// neighbouring rail is never left cut in half under the header.
class _SnapOnFocus extends StatelessWidget {
  const _SnapOnFocus({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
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

class _HomeRail extends StatelessWidget {
  const _HomeRail({required this.title, required this.children, this.onSeeAll});

  final String title;
  final List<Widget> children;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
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
                Expanded(
                  child: Text(
                    title,
                    style: AiroTypography.titleLarge.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
                if (onSeeAll != null)
                  TvFocusable(
                    semanticLabel: 'See all Live TV',
                    semanticButton: true,
                    onSelect: onSeeAll,
                    borderRadius: AiroSpacing.radiusSm,
                    child: TextButton(
                      onPressed: onSeeAll,
                      child: Text(
                        'See all',
                        style: AiroTypography.labelLarge.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height:
                MediaCard.railHeightFor(MediaCardVariant.standard) +
                _focusBleed,
            child: ListView.separated(
              clipBehavior: Clip.none,
              padding: const EdgeInsets.only(
                left: _focusBleed,
                right: _railEndInset,
                top: _focusBleed / 2,
              ),
              scrollDirection: Axis.horizontal,
              itemCount: children.length,
              separatorBuilder: (_, _) => const SizedBox(width: AiroSpacing.md),
              itemBuilder: (context, index) => children[index],
            ),
          ),
        ],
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
