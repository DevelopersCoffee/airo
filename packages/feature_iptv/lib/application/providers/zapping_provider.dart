import 'package:flutter_riverpod/legacy.dart';
import 'package:platform_player/platform_player.dart';

class ZappingState {
  const ZappingState({
    this.lastMeasurement,
    this.averageLatency,
    this.p50Latency,
    this.history = const [],
  });

  final AiroZappingMeasurement? lastMeasurement;
  final Duration? averageLatency;
  final Duration? p50Latency;
  final List<AiroZappingMeasurement> history;

  bool get isWithinBudget => lastMeasurement?.isWithinTarget ?? true;
}

class ZappingNotifier extends StateNotifier<ZappingState> {
  ZappingNotifier([AiroZappingLatencyTracker? tracker])
      : _tracker = tracker ?? AiroZappingLatencyTracker(),
        super(const ZappingState());

  final AiroZappingLatencyTracker _tracker;

  void recordSwitchStart(
    String channelId, {
    String? channelName,
    DateTime? timestamp,
  }) {
    _tracker.recordSwitchStart(
      channelId,
      channelName: channelName,
      timestamp: timestamp,
    );
  }

  void recordFirstFrame(
    String channelId, {
    DateTime? timestamp,
  }) {
    final completed = _tracker.recordFirstFrame(
      channelId,
      timestamp: timestamp,
    );
    if (completed != null) {
      state = ZappingState(
        lastMeasurement: completed,
        averageLatency: _tracker.averageLatency,
        p50Latency: _tracker.p50Latency,
        history: _tracker.history,
      );
    }
  }

  void cancelSwitch(String channelId) {
    _tracker.cancelSwitch(channelId);
  }

  void clear() {
    _tracker.clear();
    state = const ZappingState();
  }
}

final zappingProvider = StateNotifierProvider<ZappingNotifier, ZappingState>((ref) {
  return ZappingNotifier();
});
