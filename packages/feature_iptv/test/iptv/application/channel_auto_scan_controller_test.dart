import 'package:feature_iptv/application/channel_auto_scan_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_streams/platform_streams.dart';

void main() {
  test(
    'removes only unavailable channels from the completed scan scope',
    () async {
      final transport = _FakeProbeTransport({
        'available': const StreamProbeHttpResponse(statusCode: 206),
        'unavailable': const StreamProbeHttpResponse(statusCode: 404),
        'restricted': const StreamProbeHttpResponse(statusCode: 451),
      });
      final controller = ChannelAutoScanController(
        probe: StreamAvailabilityProbe(transport: transport),
      );
      addTearDown(controller.dispose);
      final channels = [
        _channel('available'),
        _channel('unavailable'),
        _channel('restricted'),
      ];

      await controller.start(
        scopeId: 'news',
        channels: channels,
        maxConcurrentRequests: 3,
      );
      controller.removeUnavailable();

      expect(controller.state.unavailableCount, 1);
      expect(
        controller
            .channelsForScope(scopeId: 'news', channels: channels)
            .map((channel) => channel.id),
        ['available', 'restricted'],
      );

      controller.restore();

      expect(
        controller
            .channelsForScope(scopeId: 'news', channels: channels)
            .map((channel) => channel.id),
        ['available', 'unavailable', 'restricted'],
      );
    },
  );

  test(
    'coalesces probe results into one state change per event-loop turn',
    () async {
      // Every probe result used to publish its own state change. Each one
      // invalidates the providers derived from availability -- the browse
      // rails among them -- so a full-list scan on the rig (12,843 channels)
      // meant that many invalidations of the browse grid.
      final responses = <String, StreamProbeHttpResponse>{
        for (var i = 0; i < 12; i++)
          'ch-$i': const StreamProbeHttpResponse(statusCode: 200),
      };
      final controller = ChannelAutoScanController(
        probe: StreamAvailabilityProbe(
          transport: _FakeProbeTransport(responses),
        ),
      );
      addTearDown(controller.dispose);

      final emitted = <int>[];
      controller.addListener(
        (state) => emitted.add(state.availabilityByChannelId.length),
      );

      await controller.start(
        scopeId: 'coalesce',
        channels: [for (var i = 0; i < 12; i++) _channel('ch-$i')],
        maxConcurrentRequests: 12,
      );

      expect(
        controller.state.availabilityByChannelId.length,
        12,
        reason: 'coalescing must not drop or delay any result',
      );
      expect(controller.state.phase, ChannelAutoScanPhase.complete);
      expect(
        emitted.length,
        4,
        reason:
            'scan start, two coalesced result flushes, and completion -- '
            'before coalescing the same twelve results cost 15 state changes',
      );
    },
  );

  test(
    'uses the active player as an available result without probing it',
    () async {
      final transport = _FakeProbeTransport({
        'other': const StreamProbeHttpResponse(statusCode: 200),
      });
      final controller = ChannelAutoScanController(
        probe: StreamAvailabilityProbe(transport: transport),
      );
      addTearDown(controller.dispose);
      final channels = [_channel('playing'), _channel('other')];

      await controller.start(
        scopeId: 'all',
        channels: channels,
        currentPlayingChannelId: 'playing',
        maxConcurrentRequests: 1,
      );

      expect(controller.state.completedCount, 2);
      expect(
        controller.state.availabilityByChannelId['playing'],
        StreamAvailability.available,
      );
      expect(transport.requestedChannelIds, ['other']);
    },
  );

  test('a playback failure outranks an address that answers', () async {
    final transport = _FakeProbeTransport({
      'dead': const StreamProbeHttpResponse(statusCode: 200),
    });
    final controller = ChannelAutoScanController(
      probe: StreamAvailabilityProbe(transport: transport),
    );
    addTearDown(controller.dispose);
    StreamAvailability? dot() =>
        controller.state.availabilityByChannelId['dead'];
    Future<void> scan() => controller.start(
      scopeId: 'all',
      channels: [_channel('dead')],
      currentPlayingChannelId: 'dead',
      maxConcurrentRequests: 1,
    );

    await scan();
    expect(dot(), StreamAvailability.available);

    controller.recordPlayback('dead', played: false);
    await pumpEventQueue();
    expect(dot(), StreamAvailability.playbackFailed);
    expect(controller.state.unavailableCount, 0, reason: 'still selectable');

    await scan();
    expect(dot(), StreamAvailability.playbackFailed);

    controller.recordPlayback('dead', played: true);
    await pumpEventQueue();
    expect(dot(), StreamAvailability.available);
  });

  test('keeps removal scoped to the filter that was scanned', () async {
    final controller = ChannelAutoScanController(
      probe: StreamAvailabilityProbe(
        transport: _FakeProbeTransport({
          'news': const StreamProbeHttpResponse(statusCode: 404),
        }),
      ),
    );
    addTearDown(controller.dispose);
    final channels = [_channel('news')];

    await controller.start(
      scopeId: 'news-filter',
      channels: channels,
      maxConcurrentRequests: 1,
    );
    controller.removeUnavailable();

    expect(
      controller.channelsForScope(scopeId: 'sports-filter', channels: channels),
      channels,
    );
  });

  test('reuses cached stream results when the preload window moves', () async {
    final transport = _FakeProbeTransport({
      'one': const StreamProbeHttpResponse(statusCode: 200),
      'two': const StreamProbeHttpResponse(statusCode: 206),
      'three': const StreamProbeHttpResponse(statusCode: 404),
    });
    final controller = ChannelAutoScanController(
      probe: StreamAvailabilityProbe(transport: transport),
    );
    addTearDown(controller.dispose);

    await controller.start(
      scopeId: 'visible|one-two',
      channels: [_channel('one'), _channel('two')],
      maxConcurrentRequests: 2,
    );
    await controller.start(
      scopeId: 'visible|two-three',
      channels: [_channel('two'), _channel('three')],
      maxConcurrentRequests: 2,
    );

    expect(transport.requestedChannelIds, ['one', 'two', 'three']);
    expect(
      controller.state.availabilityByChannelId['two'],
      StreamAvailability.available,
    );
    expect(
      controller.state.availabilityByChannelId['three'],
      StreamAvailability.unavailable,
    );
  });
}

IPTVChannel _channel(String id) {
  return IPTVChannel(
    id: id,
    name: id,
    streamUrl: 'https://streams.example/$id.m3u8',
  );
}

class _FakeProbeTransport implements StreamProbeTransport {
  _FakeProbeTransport(this.responses);

  final Map<String, StreamProbeHttpResponse> responses;
  final List<String> requestedChannelIds = [];

  @override
  Future<StreamProbeHttpResponse> get(
    StreamProbeRequest request, {
    required StreamProbeCancellation cancellation,
  }) async {
    requestedChannelIds.add(request.channelId);
    return responses[request.channelId]!;
  }
}
