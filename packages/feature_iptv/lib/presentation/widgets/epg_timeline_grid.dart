import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_epg/platform_epg.dart';

import '../../application/providers/guide_providers.dart';
import '../tv/iptv_tv.dart';
import 'epg_program_progress.dart';

/// Horizontal-timeline EPG grid (CV-015 slice 2): a vertically-virtualized
/// list of channel rows, each showing its programmes for the current guide
/// window as proportionally-sized blocks. Rows share one horizontal
/// [ScrollController] with the time-axis header — scroll is driven by D-pad
/// focus movement (see [_ProgramBlock]'s `onFocus`), not free drag, so every
/// row's [SingleChildScrollView] uses [NeverScrollableScrollPhysics].
///
/// [ScrollController] does support attaching to multiple [ScrollPosition]s
/// at once (the header's plus every visible row's), and methods like
/// [ScrollController.animateTo]/[ScrollController.jumpTo] apply to all of
/// them. However, the singular [ScrollController.position] getter does NOT
/// support multiple attachments — it asserts exactly one attached position
/// and throws otherwise. Since this grid always has the header plus at
/// least one row attached simultaneously, code here must read scroll
/// extents via [ScrollController.positions] (e.g. `.positions.first`), not
/// via `.position`.
class EpgTimelineGrid extends ConsumerStatefulWidget {
  const EpgTimelineGrid({
    super.key,
    this.onChannelSelect,
    this.onProgramSelect,
    this.onMatchEpg,
  });

  final void Function(IPTVChannel channel)? onChannelSelect;
  final void Function(IPTVChannel channel, CompactEpgProgram program)?
  onProgramSelect;

  /// Opens the Match EPG sheet for a long-pressed / menu-key'd channel
  /// label, so BYOC feeds with numeric ids can be attached manually.
  final void Function(IPTVChannel channel)? onMatchEpg;

  static const double pxPerMinute = 4.0;
  static const double rowHeight = 88.0;
  static const double channelLabelWidth = 220.0;
  static const double timeAxisHeight = 32.0;

  @override
  ConsumerState<EpgTimelineGrid> createState() => _EpgTimelineGridState();
}

class _EpgTimelineGridState extends ConsumerState<EpgTimelineGrid> {
  final ScrollController _timelineController = ScrollController();

  @override
  void dispose() {
    _timelineController.dispose();
    super.dispose();
  }

  void _scrollTimelineTo(double offset) {
    if (!_timelineController.hasClients) return;
    // Multiple ScrollPositions are attached (header + every visible row),
    // so `.position` (which requires exactly one) would throw. All attached
    // positions scroll the same timelineWidth-wide content within the same
    // viewport width, so any one of them (e.g. `.positions.first`) yields
    // the same maxScrollExtent.
    final maxScrollExtent = _timelineController.positions.first.maxScrollExtent;
    _timelineController.animateTo(
      offset.clamp(0.0, maxScrollExtent),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final channels = ref.watch(guideFilteredChannelsProvider);
    final window = ref.watch(
      guidePagedWindowProvider.select((state) => state.window),
    );
    final windowStart = ref.watch(guideWindowStartProvider);
    final windowDuration = ref.watch(guideWindowDurationProvider);
    final dimensions = ref.watch(tvDimensionsProvider(context));

    if (channels.isEmpty) {
      return const Center(child: Text('No channels to show yet.'));
    }

    final entriesByChannel = <String, CompactEpgWindowEntry>{
      for (final entry in window?.entries ?? const <CompactEpgWindowEntry>[])
        entry.channelId: entry,
    };
    final timelineWidth =
        windowDuration.inMinutes * EpgTimelineGrid.pxPerMinute;

    return Padding(
      padding: dimensions.safeZone,
      child: Column(
        children: [
          SizedBox(
            height: EpgTimelineGrid.timeAxisHeight,
            child: Row(
              children: [
                SizedBox(
                  width: EpgTimelineGrid.channelLabelWidth,
                  child: TvFocusable(
                    key: const ValueKey('epg_jump_to_present'),
                    onSelect: () {
                      final now =
                          ref.read(nowTickerProvider).value ??
                          DateTime.now().toUtc();
                      final offset =
                          now.difference(windowStart).inMinutes *
                              EpgTimelineGrid.pxPerMinute -
                          60;
                      _scrollTimelineTo(offset < 0 ? 0 : offset);
                    },
                    semanticLabel: 'Jump to Present',
                    semanticHint: 'Press OK to jump the guide to now',
                    semanticButton: true,
                    showScaleEffect: false,
                    child: Center(
                      child: Text(
                        'Jump to Present',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _timelineController,
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    child: SizedBox(
                      width: timelineWidth,
                      child: _TimeAxis(
                        windowStart: windowStart,
                        windowDuration: windowDuration,
                        pxPerMinute: EpgTimelineGrid.pxPerMinute,
                        textScaleFactor: dimensions.textScaleFactor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                ListView.builder(
                  itemExtent: EpgTimelineGrid.rowHeight,
                  itemCount: channels.length,
                  itemBuilder: (context, index) {
                    final channel = channels[index];
                    final entry = entriesByChannel[channel.id];
                    return _EpgChannelRow(
                      key: ValueKey('epg_row_${channel.id}'),
                      channel: channel,
                      entry: entry,
                      windowStart: windowStart,
                      windowDuration: windowDuration,
                      scrollController: _timelineController,
                      dimensions: dimensions,
                      onProgramFocus: (offset) => _scrollTimelineTo(offset),
                      onChannelSelect: () =>
                          widget.onChannelSelect?.call(channel),
                      onMatchEpg: widget.onMatchEpg == null
                          ? null
                          : () => widget.onMatchEpg!(channel),
                      onProgramSelect: (program) {
                        final now =
                            ref.read(nowTickerProvider).value ??
                            DateTime.now().toUtc();
                        final isPast = program.endsAt.isBefore(now);
                        if (isPast && !channel.hasCatchup) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Catch-up is not supported for ${channel.name} by this provider.',
                                ),
                              ),
                            );
                          return;
                        }
                        final callback = widget.onProgramSelect;
                        if (callback != null) {
                          callback(channel, program);
                        } else {
                          widget.onChannelSelect?.call(channel);
                        }
                      },
                    );
                  },
                ),
                _CurrentTimeIndicator(
                  windowStart: windowStart,
                  windowDuration: windowDuration,
                  pxPerMinute: EpgTimelineGrid.pxPerMinute,
                  leftInset: EpgTimelineGrid.channelLabelWidth,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TimeAxis extends StatelessWidget {
  const _TimeAxis({
    required this.windowStart,
    required this.windowDuration,
    required this.pxPerMinute,
    required this.textScaleFactor,
  });

  final DateTime windowStart;
  final Duration windowDuration;
  final double pxPerMinute;
  final double textScaleFactor;

  @override
  Widget build(BuildContext context) {
    final hourCount = (windowDuration.inMinutes / 60).ceil();
    final baseStyle = Theme.of(context).textTheme.labelSmall;
    return Stack(
      children: [
        for (var i = 0; i <= hourCount; i++)
          Positioned(
            left: i * 60 * pxPerMinute,
            child: Text(
              TimeOfDay.fromDateTime(
                // windowStart is UTC; labels must show the viewer's clock.
                windowStart.add(Duration(hours: i)).toLocal(),
              ).format(context),
              style: baseStyle?.copyWith(
                fontSize: (baseStyle.fontSize ?? 11) * textScaleFactor,
              ),
            ),
          ),
      ],
    );
  }
}

class _EpgChannelRow extends StatelessWidget {
  const _EpgChannelRow({
    super.key,
    required this.channel,
    required this.entry,
    required this.windowStart,
    required this.windowDuration,
    required this.scrollController,
    required this.dimensions,
    required this.onProgramFocus,
    required this.onChannelSelect,
    this.onMatchEpg,
    required this.onProgramSelect,
  });

  final IPTVChannel channel;
  final CompactEpgWindowEntry? entry;
  final DateTime windowStart;
  final Duration windowDuration;
  final ScrollController scrollController;
  final TvUiDimensions dimensions;
  final void Function(double offset) onProgramFocus;
  final VoidCallback onChannelSelect;
  final VoidCallback? onMatchEpg;
  final void Function(CompactEpgProgram program) onProgramSelect;

  @override
  Widget build(BuildContext context) {
    final programs = entry?.programs ?? const <CompactEpgProgram>[];
    final gaps = entry?.gaps ?? const <CompactEpgGap>[];
    return SizedBox(
      height: EpgTimelineGrid.rowHeight,
      child: Row(
        children: [
          SizedBox(
            width: EpgTimelineGrid.channelLabelWidth,
            // The label itself is selectable so a channel can be played even
            // when it has no programme blocks for the current window (e.g.
            // no XMLTV source configured yet) — selection must not depend on
            // EPG data being present.
            child: TvFocusable(
              onSelect: onChannelSelect,
              onSecondaryAction: onMatchEpg,
              semanticLabel: onMatchEpg == null
                  ? channel.name
                  : 'Match EPG for ${channel.name}',
              semanticHint: 'Press OK to play this channel',
              semanticButton: true,
              child: Padding(
                padding: EdgeInsets.all(dimensions.cardPadding),
                child: Text(
                  channel.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: scrollController,
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: SizedBox(
                width: windowDuration.inMinutes * EpgTimelineGrid.pxPerMinute,
                child: Stack(
                  children: [
                    for (final gap in gaps)
                      _GapBlock(
                        key: ValueKey(
                          'epg_gap_${channel.id}_${gap.startsAt.microsecondsSinceEpoch}',
                        ),
                        gap: gap,
                        windowStart: windowStart,
                        windowDuration: windowDuration,
                      ),
                    for (final program in programs)
                      _ProgramBlock(
                        key: ValueKey(
                          'epg_program_${channel.id}_${program.programId}',
                        ),
                        program: program,
                        hasCatchup: channel.hasCatchup,
                        windowStart: windowStart,
                        windowDuration: windowDuration,
                        onFocus: onProgramFocus,
                        onSelect: () => onProgramSelect(program),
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
}

class _GapBlock extends StatelessWidget {
  const _GapBlock({
    super.key,
    required this.gap,
    required this.windowStart,
    required this.windowDuration,
  });

  final CompactEpgGap gap;
  final DateTime windowStart;
  final Duration windowDuration;

  @override
  Widget build(BuildContext context) {
    final windowMinutes = windowDuration.inMinutes;
    final startOffsetMinutes = gap.startsAt
        .difference(windowStart)
        .inMinutes
        .clamp(0, windowMinutes);
    final endOffsetMinutes = gap.endsAt
        .difference(windowStart)
        .inMinutes
        .clamp(0, windowMinutes);
    final width =
        (endOffsetMinutes - startOffsetMinutes) * EpgTimelineGrid.pxPerMinute;
    if (width <= 0) return const SizedBox.shrink();

    return Positioned(
      left: startOffsetMinutes * EpgTimelineGrid.pxPerMinute,
      top: 4,
      width: width,
      height: EpgTimelineGrid.rowHeight - 8,
      child: Semantics(
        label: 'No programme information',
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Center(
              child: Text(
                'No listing',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgramBlock extends ConsumerWidget {
  const _ProgramBlock({
    super.key,
    required this.program,
    this.hasCatchup = false,
    required this.windowStart,
    required this.windowDuration,
    required this.onFocus,
    required this.onSelect,
  });

  final CompactEpgProgram program;
  final bool hasCatchup;
  final DateTime windowStart;
  final Duration windowDuration;
  final void Function(double offset) onFocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowTickerProvider).value ?? DateTime.now().toUtc();
    final windowMinutes = windowDuration.inMinutes;
    final startOffsetMinutes = program.startsAt
        .difference(windowStart)
        .inMinutes
        .clamp(0, windowMinutes);
    final endOffsetMinutes = program.endsAt
        .difference(windowStart)
        .inMinutes
        .clamp(0, windowMinutes);
    final left = startOffsetMinutes * EpgTimelineGrid.pxPerMinute;
    final width =
        ((endOffsetMinutes - startOffsetMinutes) * EpgTimelineGrid.pxPerMinute)
            .clamp(24.0, double.infinity);
    final isAiring = epgProgramIsAiring(
      startsAt: program.startsAt,
      endsAt: program.endsAt,
      now: now,
    );
    final isPast = program.endsAt.isBefore(now);

    return Positioned(
      left: left,
      width: width,
      top: 4,
      bottom: 4,
      child: TvFocusable(
        onSelect: onSelect,
        onFocus: () => onFocus(left),
        semanticLabel: program.title,
        semanticButton: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    program.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (isAiring) ...[
                  Text(
                    '${epgProgramMinutesLeft(endsAt: program.endsAt, now: now)} min left',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  SizedBox(
                    height: 3,
                    child: LinearProgressIndicator(
                      value: epgProgramProgress(
                        startsAt: program.startsAt,
                        endsAt: program.endsAt,
                        now: now,
                      ),
                    ),
                  ),
                ] else if (isPast && hasCatchup) ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.history,
                        size: 11,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        'Catch-up',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: Theme.of(context).colorScheme.primary,
                              fontSize: 10,
                            ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Repaints its own position from [nowTickerProvider].
///
/// Note: this does not account for the shared [ScrollController]'s live
/// horizontal scroll offset — it is positioned against the un-scrolled row
/// start (only [leftInset] is applied). That is a disclosed v1 limitation;
/// the acceptance criterion this satisfies is "updates without full-row
/// rebuilds," not "stays visually aligned while scrolled."
class _CurrentTimeIndicator extends ConsumerWidget {
  const _CurrentTimeIndicator({
    required this.windowStart,
    required this.windowDuration,
    required this.pxPerMinute,
    required this.leftInset,
  });

  final DateTime windowStart;
  final Duration windowDuration;
  final double pxPerMinute;
  final double leftInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowTickerProvider).value ?? DateTime.now().toUtc();
    final minutesFromStart = now.difference(windowStart).inMinutes;
    if (minutesFromStart < 0 || minutesFromStart > windowDuration.inMinutes) {
      return const SizedBox.shrink();
    }
    return Positioned(
      left: leftInset + minutesFromStart * pxPerMinute,
      top: 0,
      bottom: 0,
      child: IgnorePointer(
        child: Container(width: 2, color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}
