import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';

import 'iptv_providers.dart' show iptvChannelsProvider;

/// Honest progress state tracking channel ingestion and playlist parsing (#1751).
///
/// Replaces indefinite spinners with counted progress ("2,300 / 10,000 channels").
/// When [partialChannels] is non-empty, UI surfaces (e.g. Guide and Home) can
/// render progressively before full parsing completes.
class PlaylistLoadingProgress {
  const PlaylistLoadingProgress({
    this.stage = 'Idle',
    this.loadedCount = 0,
    this.totalCount,
    this.fraction,
    this.message,
    this.partialChannels = const [],
    this.isLoading = false,
  });

  /// The active processing stage (e.g. 'Downloading', 'Parsing', 'Ready').
  final String stage;

  /// Count of channels processed so far.
  final int loadedCount;

  /// Total count of channels if known from headers, categories, or stream lists.
  final int? totalCount;

  /// Fractional progress `0.0 .. 1.0` if total is known.
  final double? fraction;

  /// Optional extra message.
  final String? message;

  /// Progressively parsed channels available for immediate rendering.
  final List<IPTVChannel> partialChannels;

  /// Whether loading or background parsing is currently active.
  final bool isLoading;

  /// Returns true if progressive chunk channels are ready to display.
  bool get hasPartialChannels => partialChannels.isNotEmpty;

  /// Formatted counted progress string (e.g. '2,300 / 10,000 channels').
  String get displayCount {
    if (totalCount != null && totalCount! > 0) {
      return '$loadedCount / $totalCount channels';
    } else if (loadedCount > 0) {
      return '$loadedCount channels loaded';
    }
    return '';
  }

  /// Full user-facing progress summary text.
  String get displayStatus {
    if (message != null && message!.isNotEmpty) {
      return message!;
    }
    if (stage.isNotEmpty && stage != 'Idle') {
      final count = displayCount;
      return count.isNotEmpty ? '$stage ($count)' : stage;
    }
    return 'Loading channels...';
  }
}

class PlaylistLoadingProgressNotifier extends Notifier<PlaylistLoadingProgress> {
  @override
  PlaylistLoadingProgress build() => const PlaylistLoadingProgress();

  /// Updates progress stage, counts, and optional partial channel chunks.
  void reportProgress({
    required String stage,
    int loadedCount = 0,
    int? totalCount,
    double? fraction,
    String? message,
    List<IPTVChannel>? partialChannels,
  }) {
    final effectiveFraction = fraction ??
        (totalCount != null && totalCount > 0
            ? (loadedCount / totalCount).clamp(0.0, 1.0)
            : null);

    state = PlaylistLoadingProgress(
      stage: stage,
      loadedCount: loadedCount,
      totalCount: totalCount,
      fraction: effectiveFraction,
      message: message,
      partialChannels: partialChannels ?? state.partialChannels,
      isLoading: true,
    );
  }

  /// Appends or replaces an initial progressive chunk of channels.
  void reportChunk(
    List<IPTVChannel> chunk, {
    required int totalCount,
    String stage = 'Parsing playlist',
  }) {
    reportProgress(
      stage: stage,
      loadedCount: chunk.length,
      totalCount: totalCount,
      partialChannels: chunk,
    );
  }

  /// Marks loading as complete with the final merged channel list.
  void complete([List<IPTVChannel>? finalChannels]) {
    final count = finalChannels?.length ?? state.loadedCount;
    state = PlaylistLoadingProgress(
      stage: 'Ready',
      loadedCount: count,
      totalCount: count,
      fraction: 1.0,
      partialChannels: finalChannels ?? state.partialChannels,
      isLoading: false,
    );
  }

  /// Resets progress state back to idle.
  void reset() {
    state = const PlaylistLoadingProgress();
  }
}

final playlistLoadingProgressProvider =
    NotifierProvider<PlaylistLoadingProgressNotifier, PlaylistLoadingProgress>(
  PlaylistLoadingProgressNotifier.new,
);

/// Progressive channel provider that returns full channels when loaded,
/// or the partial progressive chunk while parsing is still active (#1751).
final progressiveChannelsProvider = Provider<List<IPTVChannel>>((ref) {
  final channelsAsync = ref.watch(iptvChannelsProvider);
  if (channelsAsync.hasValue && channelsAsync.value!.isNotEmpty) {
    return channelsAsync.value!;
  }
  final progress = ref.watch(playlistLoadingProgressProvider);
  return progress.partialChannels;
});
