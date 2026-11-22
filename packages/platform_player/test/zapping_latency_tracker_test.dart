import 'package:flutter_test/flutter_test.dart';
import 'package:platform_player/platform_player.dart';

void main() {
  group('AiroZappingMeasurement', () {
    test('computes latency and budget compliance', () {
      final start = DateTime(2026, 11, 22, 10, 0, 0);
      final firstFrameTarget = start.add(const Duration(milliseconds: 1200));

      final measurement = AiroZappingMeasurement(
        channelId: 'ch-1',
        channelName: 'Channel One',
        switchInitiatedAt: start,
      );

      expect(measurement.isCompleted, isFalse);
      expect(measurement.budgetStatus, 'in_progress');

      final completedOptimal = measurement.complete(firstFrameTarget);
      expect(completedOptimal.isCompleted, isTrue);
      expect(completedOptimal.latency, const Duration(milliseconds: 1200));
      expect(completedOptimal.isWithinTarget, isTrue);
      expect(completedOptimal.isWithinHardBudget, isTrue);
      expect(completedOptimal.budgetStatus, 'optimal');

      final firstFrameAcceptable = start.add(const Duration(milliseconds: 2200));
      final completedAcceptable = measurement.complete(firstFrameAcceptable);
      expect(completedAcceptable.isWithinTarget, isFalse);
      expect(completedAcceptable.isWithinHardBudget, isTrue);
      expect(completedAcceptable.budgetStatus, 'acceptable');

      final firstFrameExceeded = start.add(const Duration(milliseconds: 3500));
      final completedExceeded = measurement.complete(firstFrameExceeded);
      expect(completedExceeded.isWithinTarget, isFalse);
      expect(completedExceeded.isWithinHardBudget, isFalse);
      expect(completedExceeded.budgetStatus, 'exceeded');
    });
  });

  group('AiroZappingLatencyTracker', () {
    test('tracks switch start and first frame latency', () {
      final tracker = AiroZappingLatencyTracker();
      final t0 = DateTime(2026, 11, 22, 12, 0, 0);

      tracker.recordSwitchStart('ch-1', channelName: 'News', timestamp: t0);
      expect(tracker.lastCompleted, isNull);

      final t1 = t0.add(const Duration(milliseconds: 850));
      final completed = tracker.recordFirstFrame('ch-1', timestamp: t1);

      expect(completed, isNotNull);
      expect(completed!.latency, const Duration(milliseconds: 850));
      expect(completed.isWithinTarget, isTrue);
      expect(tracker.lastCompleted, completed);
      expect(tracker.history.length, 1);

      // Record second switch
      final t2 = DateTime(2026, 11, 22, 12, 5, 0);
      tracker.recordSwitchStart('ch-2', timestamp: t2);
      final t3 = t2.add(const Duration(milliseconds: 1650));
      tracker.recordFirstFrame('ch-2', timestamp: t3);

      expect(tracker.history.length, 2);
      expect(tracker.averageLatency, const Duration(milliseconds: 1250));
      expect(tracker.p50Latency, const Duration(milliseconds: 1650));
    });

    test('ignores untracked first frames and handles cancellations', () {
      final tracker = AiroZappingLatencyTracker();
      expect(tracker.recordFirstFrame('non-existent'), isNull);

      tracker.recordSwitchStart('cancel-me');
      tracker.cancelSwitch('cancel-me');
      expect(tracker.recordFirstFrame('cancel-me'), isNull);
    });
  });
}
