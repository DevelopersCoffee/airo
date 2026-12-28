import 'dart:async';

import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_media/platform_media.dart';
import 'package:platform_player/platform_player.dart';

import '../../application/providers/iptv_providers.dart';
import '../../application/providers/quick_browse_provider.dart';
import 'channel_logo.dart';
import 'watch_remote_contract.dart';

/// Creates the single Mini Guide preview decoder. Tests override this so they
/// can count start/stop without opening a real engine.
typedef TvMiniGuidePreviewFactory = VideoPlayerStreamingService Function();

final tvMiniGuidePreviewFactoryProvider = Provider<TvMiniGuidePreviewFactory>((
  ref,
) {
  return () => VideoPlayerStreamingService(
    mixWithOthers: true,
    enableMultiSourceFailover: ref.watch(multiSourceFailoverEnabledProvider),
  );
});

/// Channel switcher over the playing video: a row of tabs (similar, recent and
/// every category) above the cards of the selected tab, with one muted preview
/// on the focused card after a short settle. Closing the overlay always
/// releases the preview.
class TvMiniGuideOverlay extends StatefulWidget {
  const TvMiniGuideOverlay({
    super.key,
    required this.sections,
    required this.currentChannelId,
    required this.onSelected,
    required this.onMoveToControls,
    required this.onDismiss,
    required this.previewFactory,
    this.settleDuration = defaultSettleDuration,
  });

  static const defaultSettleDuration = Duration(milliseconds: 500);

  /// At least one, each with at least one channel.
  final List<QuickBrowseSection> sections;
  final String? currentChannelId;
  final ValueChanged<IPTVChannel> onSelected;
  final VoidCallback onMoveToControls;

  /// [fromBack] is true when Back closed the guide. Down passes false so the
  /// player can arm Fire OS paired-pop suppression only for Back.
  final void Function({bool fromBack}) onDismiss;
  final TvMiniGuidePreviewFactory previewFactory;
  final Duration settleDuration;

  @override
  State<TvMiniGuideOverlay> createState() => _TvMiniGuideOverlayState();
}

class _TvMiniGuideOverlayState extends State<TvMiniGuideOverlay> {
  static const _cardWidth = 160.0;
  static const _cardExtent = _cardWidth + AiroSpacing.sm;

  late List<FocusNode> _tabNodes;

  /// Created as cards are reached: a category can hold a thousand channels.
  final _cardNodes = <int, FocusNode>{};
  late ScrollController _cardScroll;
  int _sectionIndex = 0;
  int _focusedIndex = 0;
  Timer? _settleTimer;
  int _epoch = 0;
  VideoPlayerStreamingService? _preview;
  StreamSubscription<StreamingState>? _previewSub;
  String? _previewChannelId;
  String? _errorChannelId;
  String? _scheduledChannelId;
  bool _previewHasFrame = false;
  bool _hintVisible = true;
  Timer? _hintTimer;

  static const _hintText = '↑ Categories    OK Switch    Back Close';
  static const _hintDuration = Duration(seconds: 4);

  List<IPTVChannel> get _channels => widget.sections[_sectionIndex].channels;

  bool get _onTabs => _tabNodes[_sectionIndex].hasFocus;

  @override
  void initState() {
    super.initState();
    _createTabNodes();
    _resetCards();
    _cardScroll = ScrollController(initialScrollOffset: _focusedCardOffset);
    _requestCardFocus();
    _armHint();
  }

  void _armHint() {
    _hintTimer?.cancel();
    final reveal = !_hintVisible;
    _hintVisible = true;
    _hintTimer = Timer(_hintDuration, () {
      if (!mounted) return;
      setState(() => _hintVisible = false);
    });
    if (reveal && mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant TvMiniGuideOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.sections, widget.sections)) return;
    for (final node in _tabNodes) {
      node.dispose();
    }
    _createTabNodes();
    _sectionIndex = 0;
    _resetCards();
    _requestCardFocus();
  }

  @override
  void dispose() {
    _epoch++;
    _settleTimer?.cancel();
    _hintTimer?.cancel();
    _stopPreviewSession();
    for (final node in [..._tabNodes, ..._cardNodes.values]) {
      node.dispose();
    }
    _cardScroll.dispose();
    super.dispose();
  }

  void _createTabNodes() {
    _tabNodes = [
      for (final section in widget.sections)
        FocusNode(debugLabel: 'quick browse tab ${section.label}'),
    ];
  }

  FocusNode _cardNode(int index) => _cardNodes.putIfAbsent(
    index,
    () => FocusNode(debugLabel: 'quick browse card $index'),
  );

  /// Starts a tab on the playing channel when it is there.
  void _resetCards() {
    final old = _cardNodes.values.toList();
    _cardNodes.clear();
    // The old cards still hold these until the next frame has replaced them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in old) {
        node.dispose();
      }
    });
    final index = _channels.indexWhere(
      (channel) => channel.id == widget.currentChannelId,
    );
    _focusedIndex = index < 0 ? 0 : index;
  }

  /// Keeps one earlier card in view, as a hint that Left goes somewhere.
  double get _focusedCardOffset =>
      _focusedIndex == 0 ? 0 : (_focusedIndex - 1) * _cardExtent;

  void _requestCardFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cardNode(_focusedIndex).requestFocus();
    });
  }

  void _selectTab(int index) {
    _tabNodes[index].requestFocus();
    if (index == _sectionIndex) return;
    _cancelPreview();
    setState(() {
      _sectionIndex = index;
      _resetCards();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_cardScroll.hasClients) return;
      _cardScroll.jumpTo(
        _focusedCardOffset.clamp(0, _cardScroll.position.maxScrollExtent),
      );
    });
  }

  void _moveToCard(int index) {
    _focusedIndex = index;
    final node = _cardNode(index);
    if (node.context != null) {
      node.requestFocus();
      return;
    }
    // Holding Left or Right outruns the scroll animation, and a card that is
    // not built yet cannot take focus.
    _cardScroll.jumpTo(
      _focusedCardOffset.clamp(0, _cardScroll.position.maxScrollExtent),
    );
    _requestCardFocus();
  }

  KeyEventResult _handleBrowseKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = TvInputHandler.mapLogicalKeyToTvInput(event.logicalKey);
    if (key == TvInputKey.left || key == TvInputKey.right) {
      final step = key == TvInputKey.left ? -1 : 1;
      _armHint();
      if (_onTabs) {
        _selectTab((_sectionIndex + step).clamp(0, _tabNodes.length - 1));
      } else {
        _moveToCard((_focusedIndex + step).clamp(0, _channels.length - 1));
      }
      return KeyEventResult.handled;
    }
    if (key == null) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent && key != TvInputKey.select) {
      // Holding the key that opened the overlay must not also leave it.
      return KeyEventResult.handled;
    }
    if (key == TvInputKey.up && !_onTabs) {
      _armHint();
      _cancelPreview();
      _tabNodes[_sectionIndex].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == TvInputKey.down && _onTabs) {
      _armHint();
      _cardNode(_focusedIndex).requestFocus();
      return KeyEventResult.handled;
    }
    switch (watchRemoteAction(zone: WatchFocusZone.miniGuide, key: key)) {
      case WatchRemoteAction.showControls:
        widget.onMoveToControls();
        return KeyEventResult.handled;
      case WatchRemoteAction.closeGuide:
        widget.onDismiss(fromBack: key == TvInputKey.back);
        return KeyEventResult.handled;
      default:
        // Select and Menu stay with the focused item and the parent.
        return KeyEventResult.ignored;
    }
  }

  void _onCardFocused(int index) {
    if (index < 0 || index >= _channels.length) return;
    final channel = _channels[index];
    _focusedIndex = index;
    if (_scheduledChannelId == channel.id) return;
    _schedulePreview(channel);
  }

  void _cancelPreview() {
    _settleTimer?.cancel();
    _epoch++;
    _scheduledChannelId = null;
    _stopPreviewSession();
  }

  void _schedulePreview(IPTVChannel channel) {
    _settleTimer?.cancel();
    _epoch++;
    final epoch = _epoch;
    _scheduledChannelId = channel.id;
    _errorChannelId = null;
    _previewHasFrame = false;
    _stopPreviewSession();
    _settleTimer = Timer(widget.settleDuration, () {
      if (!mounted || epoch != _epoch) return;
      unawaited(_startPreview(channel, epoch));
    });
    if (mounted) setState(() {});
  }

  void _stopPreviewSession() {
    final preview = _preview;
    final sub = _previewSub;
    _preview = null;
    _previewSub = null;
    _previewChannelId = null;
    _previewHasFrame = false;
    unawaited(sub?.cancel());
    if (preview == null) return;
    unawaited(() async {
      try {
        await preview.stop();
      } catch (_) {}
      try {
        await preview.dispose();
      } catch (_) {}
    }());
  }

  Future<void> _startPreview(IPTVChannel channel, int epoch) async {
    if (!mounted || epoch != _epoch) return;
    _stopPreviewSession();
    if (!mounted || epoch != _epoch) return;

    final preview = widget.previewFactory();
    _preview = preview;
    _previewChannelId = channel.id;
    if (mounted) setState(() {});

    _previewSub = preview.stateStream.listen((state) {
      if (!mounted || epoch != _epoch || _preview != preview) return;
      setState(() {
        if (state.hasError) {
          _errorChannelId = channel.id;
        }
        if (state.playbackState == PlaybackState.playing) {
          _previewHasFrame = true;
        }
      });
    });

    try {
      await preview.setVolume(0);
      if (!preview.currentState.isMuted) {
        await preview.toggleMute();
      }
      if (!mounted || epoch != _epoch || _preview != preview) return;
      await preview.playChannel(channel);
      if (!mounted || epoch != _epoch || _preview != preview) return;
      if (preview.currentState.hasError ||
          preview.currentState.playbackState != PlaybackState.playing) {
        setState(() => _errorChannelId = channel.id);
        _stopPreviewSession();
        return;
      }
      if (!mounted || epoch != _epoch || _preview != preview) return;
      setState(() {
        if (preview.currentState.hasError) {
          _errorChannelId = channel.id;
        }
        if (preview.currentState.playbackState == PlaybackState.playing) {
          _previewHasFrame = true;
        }
      });
    } catch (_) {
      if (epoch != _epoch) return;
      if (mounted) setState(() => _errorChannelId = channel.id);
      _stopPreviewSession();
    }
  }

  void _selectChannel(IPTVChannel channel) {
    _epoch++;
    _settleTimer?.cancel();
    _stopPreviewSession();
    widget.onSelected(channel);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _handleBrowseKey,
        child: FocusScope(
          child: Container(
            padding: const EdgeInsets.fromLTRB(
              AiroSpacing.lg,
              AiroSpacing.xl,
              AiroSpacing.lg,
              AiroSpacing.md,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                // Solid behind the cards: news tickers run right under them.
                stops: const [0, 0.7, 1],
                colors: [
                  Colors.black.withValues(alpha: 0.95),
                  Colors.black.withValues(alpha: 0.85),
                  Colors.black.withValues(alpha: 0),
                ],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.all(AiroSpacing.xs),
                          itemCount: widget.sections.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(width: AiroSpacing.sm),
                          itemBuilder: (context, index) => _QuickBrowseTab(
                            label: widget.sections[index].label,
                            selected: index == _sectionIndex,
                            focusNode: _tabNodes[index],
                            onSelect: () {
                              _selectTab(index);
                              _requestCardFocus();
                            },
                          ),
                        ),
                      ),
                    ),
                    if (_hintVisible) ...[
                      const SizedBox(width: AiroSpacing.md),
                      Text(
                        _hintText,
                        style: AiroTypography.labelMedium.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: AiroSpacing.sm),
                SizedBox(
                  height: 132,
                  child: ListView.builder(
                    key: ValueKey('quick-browse-cards-$_sectionIndex'),
                    controller: _cardScroll,
                    clipBehavior: Clip.none,
                    scrollDirection: Axis.horizontal,
                    itemExtent: _cardExtent,
                    itemCount: _channels.length,
                    itemBuilder: (context, index) {
                      final channel = _channels[index];
                      return Padding(
                        padding: const EdgeInsets.only(right: AiroSpacing.sm),
                        child: _MiniGuideCard(
                          channel: channel,
                          isCurrent: channel.id == widget.currentChannelId,
                          showError: _errorChannelId == channel.id,
                          showSpinner:
                              index == _focusedIndex &&
                              _previewChannelId == channel.id &&
                              !_previewHasFrame &&
                              _errorChannelId != channel.id,
                          showPreview:
                              index == _focusedIndex &&
                              _previewChannelId == channel.id &&
                              _previewHasFrame &&
                              _errorChannelId != channel.id,
                          previewView: _preview?.buildVideoView(),
                          focusNode: _cardNode(index),
                          onFocus: () => _onCardFocused(index),
                          onSelect: () => _selectChannel(channel),
                        ),
                      );
                    },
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

class _QuickBrowseTab extends StatelessWidget {
  const _QuickBrowseTab({
    required this.label,
    required this.selected,
    required this.focusNode,
    required this.onSelect,
  });

  final String label;
  final bool selected;
  final FocusNode focusNode;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TvFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      semanticLabel: selected ? '$label, selected' : label,
      semanticButton: true,
      borderRadius: AiroSpacing.radiusMd,
      // The selected tab is already green.
      focusColor: Colors.white,
      showScaleEffect: false,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: AiroSpacing.md),
        decoration: BoxDecoration(
          color: selected
              ? colors.primary
              : Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AiroSpacing.radiusMd),
        ),
        child: Text(
          label,
          style: AiroTypography.labelLarge.copyWith(
            color: selected ? colors.onPrimary : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _MiniGuideCard extends StatelessWidget {
  const _MiniGuideCard({
    required this.channel,
    required this.isCurrent,
    required this.showError,
    required this.showSpinner,
    required this.showPreview,
    required this.previewView,
    required this.focusNode,
    required this.onFocus,
    required this.onSelect,
  });

  final IPTVChannel channel;
  final bool isCurrent;
  final bool showError;
  final bool showSpinner;
  final bool showPreview;
  final Widget? previewView;
  final FocusNode focusNode;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      key: ValueKey('quick-browse-${channel.id}'),
      focusNode: focusNode,
      semanticLabel: channel.name,
      onFocus: onFocus,
      onSelect: onSelect,
      child: Container(
        padding: const EdgeInsets.all(AiroSpacing.sm),
        decoration: BoxDecoration(
          color: isCurrent
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(AiroSpacing.radiusSm),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AiroSpacing.radiusXs),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ChannelLogo(
                      logoUrl: channel.logoUrl,
                      channelName: channel.name,
                      size: 72,
                      width: 144,
                      fit: BoxFit.contain,
                      isAudioOnly: channel.isAudioOnly,
                    ),
                    if (showPreview && previewView != null)
                      ColoredBox(
                        key: ValueKey('mini-guide-preview-${channel.id}'),
                        color: Colors.black,
                        child: IgnorePointer(child: previewView),
                      ),
                    if (showSpinner)
                      const ColoredBox(
                        color: Colors.black54,
                        child: Center(
                          child: SizedBox(
                            width: AiroSpacing.lg,
                            height: AiroSpacing.lg,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    if (showError)
                      ColoredBox(
                        key: ValueKey('mini-guide-error-${channel.id}'),
                        color: Colors.black54,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(AiroSpacing.xs),
                            child: Text(
                              'Preview unavailable',
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AiroTypography.labelSmall.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (showPreview)
                      Positioned(
                        top: AiroSpacing.xs,
                        left: AiroSpacing.xs,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.red.shade700,
                            borderRadius: BorderRadius.circular(
                              AiroSpacing.radiusXs,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AiroSpacing.xs,
                              vertical: AiroSpacing.xxs,
                            ),
                            child: Text(
                              'LIVE',
                              style: AiroTypography.labelSmall.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AiroSpacing.xs),
            if (isCurrent)
              Text(
                'ON NOW',
                style: AiroTypography.labelSmall.copyWith(
                  color: Colors.greenAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            Text(
              channel.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AiroTypography.labelLarge.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
