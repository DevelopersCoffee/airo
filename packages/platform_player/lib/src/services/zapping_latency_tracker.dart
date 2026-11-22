import '../models/zapping_latency_budget.dart';

/// Tracks channel switch-to-first-frame latency and evaluates against defined budgets.
class AiroZappingLatencyTracker {
  AiroZappingLatencyTracker({
    this.targetBudget = kZappingTargetLatency,
    this.hardBudget = kZappingHardBudget,
    this.maxHistory = 50,
  });

  final Duration targetBudget;
  final Duration hardBudget;
  final int maxHistory;

  final Map<String, AiroZappingMeasurement> _pendingSwitches = {};
  final List<AiroZappingMeasurement> _history = [];
  AiroZappingMeasurement? _lastCompleted;

  AiroZappingMeasurement? get lastCompleted => _lastCompleted;
  List<AiroZappingMeasurement> get history => List.unmodifiable(_history);

  /// Mark the start of a channel switch.
  void recordSwitchStart(
    String channelId, {
    String? channelName,
    DateTime? timestamp,
  }) {
    final start = timestamp ?? DateTime.now();
    _pendingSwitches[channelId] = AiroZappingMeasurement(
      channelId: channelId,
      channelName: channelName,
      switchInitiatedAt: start,
    );
  }

  /// Mark when the first frame renders for [channelId].
  AiroZappingMeasurement? recordFirstFrame(
    String channelId, {
    DateTime? timestamp,
  }) {
    final pending = _pendingSwitches.remove(channelId);
    if (pending == null) return null;

    final firstFrame = timestamp ?? DateTime.now();
    final completed = pending.complete(firstFrame);
    _lastCompleted = completed;
    _history.add(completed);
    if (_history.length > maxHistory) {
      _history.removeAt(0);
    }
    return completed;
  }

  /// Cancel an ongoing switch measurement (e.g. user switched away before first frame).
  void cancelSwitch(String channelId) {
    _pendingSwitches.remove(channelId);
  }

  /// Computes average latency of completed switches.
  Duration? get averageLatency {
    if (_history.isEmpty) return null;
    final totalMs = _history.fold<int>(
      0,
      (sum, m) => sum + (m.latency?.inMilliseconds ?? 0),
    );
    return Duration(milliseconds: (totalMs / _history.length).round());
  }

  /// Computes P50 (median) latency of completed switches.
  Duration? get p50Latency {
    if (_history.isEmpty) return null;
    final latencies =
        _history
            .map((m) => m.latency?.inMilliseconds ?? 0)
            .toList(growable: false)
          ..sort();
    final median = latencies[latencies.length ~/ 2];
    return Duration(milliseconds: median);
  }

  /// Clears history and pending switches.
  void clear() {
    _pendingSwitches.clear();
    _history.clear();
    _lastCompleted = null;
  }
}
