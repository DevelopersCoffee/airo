import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feature_iptv/application/providers/zapping_provider.dart';

void main() {
  group('zappingProvider', () {
    test('records switch start, first frame, and calculates latency metrics', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(zappingProvider.notifier);
      expect(container.read(zappingProvider).lastMeasurement, isNull);

      final t0 = DateTime(2026, 11, 22, 14, 0, 0);
      notifier.recordSwitchStart('ch-sports', channelName: 'Sports One', timestamp: t0);

      final t1 = t0.add(const Duration(milliseconds: 950));
      notifier.recordFirstFrame('ch-sports', timestamp: t1);

      final state = container.read(zappingProvider);
      expect(state.lastMeasurement, isNotNull);
      expect(state.lastMeasurement!.channelId, 'ch-sports');
      expect(state.lastMeasurement!.channelName, 'Sports One');
      expect(state.lastMeasurement!.latency, const Duration(milliseconds: 950));
      expect(state.lastMeasurement!.isWithinTarget, isTrue);
      expect(state.isWithinBudget, isTrue);
      expect(state.averageLatency, const Duration(milliseconds: 950));
    });
  });
}
