import 'package:equatable/equatable.dart';

/// Zapping latency budgets defined for IPTV playback (channel switch to first frame).
///
/// Based on competitive parity research with TiviMate and OTT Navigator:
/// - Target budget (P50): <= 1500ms
/// - Hard budget cap (P95 threshold): <= 3000ms
const Duration kZappingTargetLatency = Duration(milliseconds: 1500);
const Duration kZappingHardBudget = Duration(milliseconds: 3000);

/// Individual channel zapping latency measurement.
class AiroZappingMeasurement extends Equatable {
  const AiroZappingMeasurement({
    required this.channelId,
    this.channelName,
    required this.switchInitiatedAt,
    this.firstFrameAt,
    this.latency,
  });

  final String channelId;
  final String? channelName;
  final DateTime switchInitiatedAt;
  final DateTime? firstFrameAt;
  final Duration? latency;

  bool get isCompleted => latency != null;

  /// Whether the channel switch completed within the P50 target budget (<= 1500ms).
  bool get isWithinTarget =>
      latency != null && latency! <= kZappingTargetLatency;

  /// Whether the channel switch completed within the hard budget cap (<= 3000ms).
  bool get isWithinHardBudget =>
      latency != null && latency! <= kZappingHardBudget;

  /// Human-readable label for diagnostics and telemetry.
  String get budgetStatus {
    if (latency == null) return 'in_progress';
    if (isWithinTarget) return 'optimal';
    if (isWithinHardBudget) return 'acceptable';
    return 'exceeded';
  }

  AiroZappingMeasurement complete(DateTime firstFrame) {
    final duration = firstFrame.difference(switchInitiatedAt);
    return AiroZappingMeasurement(
      channelId: channelId,
      channelName: channelName,
      switchInitiatedAt: switchInitiatedAt,
      firstFrameAt: firstFrame,
      latency: duration.isNegative ? Duration.zero : duration,
    );
  }

  @override
  List<Object?> get props => [
    channelId,
    channelName,
    switchInitiatedAt,
    firstFrameAt,
    latency,
  ];
}
