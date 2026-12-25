import 'dart:async';

import 'package:feature_iptv/application/providers/last_channel_provider.dart';
import 'package:feature_iptv/application/resume_last_channel_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_channels/platform_channels.dart';

IPTVChannel channel(String id) =>
    IPTVChannel(id: id, name: id, streamUrl: 'https://example.com/$id.m3u8');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer makeContainer({
    IPTVChannel? resumeTarget,
    required List<String> playedIds,
    bool playThrows = false,
  }) {
    final container = ProviderContainer(
      overrides: [
        resumeChannelProvider.overrideWith((ref) async => resumeTarget),
        playChannelDelegateProvider.overrideWithValue((channel) async {
          playedIds.add(channel.id);
          if (playThrows) throw StateError('boom');
        }),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('tunes resume target and lands in done', () async {
    final played = <String>[];
    final container = makeContainer(
      resumeTarget: channel('aajtak'),
      playedIds: played,
    );

    await container
        .read(resumeLastChannelControllerProvider.notifier)
        .attemptResume();

    expect(played, ['aajtak']);
    expect(
      container.read(resumeLastChannelControllerProvider),
      ResumeStatus.done,
    );
  });

  test('skip rules out a later resume', () async {
    final played = <String>[];
    final container = makeContainer(
      resumeTarget: channel('aajtak'),
      playedIds: played,
    );

    final controller = container.read(
      resumeLastChannelControllerProvider.notifier,
    )..skip();
    await controller.attemptResume();

    expect(played, isEmpty);
    expect(
      container.read(resumeLastChannelControllerProvider),
      ResumeStatus.noTarget,
    );
  });

  test('skip cancels a resume that is still looking up its channel', () async {
    final played = <String>[];
    final lookup = Completer<IPTVChannel?>();
    final container = ProviderContainer(
      overrides: [
        resumeChannelProvider.overrideWith((ref) => lookup.future),
        playChannelDelegateProvider.overrideWithValue(
          (channel) async => played.add(channel.id),
        ),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(
      resumeLastChannelControllerProvider.notifier,
    );
    final resuming = controller.attemptResume();
    controller.skip();
    lookup.complete(channel('aajtak'));
    await resuming;

    expect(played, isEmpty);
    expect(
      container.read(resumeLastChannelControllerProvider),
      ResumeStatus.noTarget,
    );
  });

  test('no stored target lands in noTarget without tuning', () async {
    final played = <String>[];
    final container = makeContainer(resumeTarget: null, playedIds: played);

    await container
        .read(resumeLastChannelControllerProvider.notifier)
        .attemptResume();

    expect(played, isEmpty);
    expect(
      container.read(resumeLastChannelControllerProvider),
      ResumeStatus.noTarget,
    );
  });

  test('second resume attempt is a no-op', () async {
    final played = <String>[];
    final container = makeContainer(
      resumeTarget: channel('aajtak'),
      playedIds: played,
    );
    final controller = container.read(
      resumeLastChannelControllerProvider.notifier,
    );

    await controller.attemptResume();
    await controller.attemptResume();

    expect(played, ['aajtak']);
  });

  test('play failure lands in failed without a retry', () async {
    final played = <String>[];
    final container = makeContainer(
      resumeTarget: channel('aajtak'),
      playedIds: played,
      playThrows: true,
    );

    await container
        .read(resumeLastChannelControllerProvider.notifier)
        .attemptResume();

    expect(played, ['aajtak']);
    expect(
      container.read(resumeLastChannelControllerProvider),
      ResumeStatus.failed,
    );
  });

  test('stalled target lookup fails before it can tune later', () async {
    final played = <String>[];
    final neverCompletes = Completer<IPTVChannel?>();
    final container = ProviderContainer(
      overrides: [
        resumeChannelProvider.overrideWith((ref) => neverCompletes.future),
        resumeLookupTimeoutProvider.overrideWithValue(Duration.zero),
        playChannelDelegateProvider.overrideWithValue((channel) async {
          played.add(channel.id);
        }),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(resumeLastChannelControllerProvider.notifier)
        .attemptResume();

    expect(
      container.read(resumeLastChannelControllerProvider),
      ResumeStatus.failed,
    );
    expect(played, isEmpty);

    neverCompletes.complete(channel('late'));
    await Future<void>.delayed(Duration.zero);
    expect(played, isEmpty);
  });

  test('a tune that never completes releases the splash as failed', () async {
    final neverOpens = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        resumeChannelProvider.overrideWith((ref) async => channel('aajtak')),
        resumeTuneTimeoutProvider.overrideWithValue(Duration.zero),
        playChannelDelegateProvider.overrideWithValue(
          (channel) => neverOpens.future,
        ),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(resumeLastChannelControllerProvider.notifier)
        .attemptResume();

    expect(
      container.read(resumeLastChannelControllerProvider),
      ResumeStatus.failed,
    );
  });
}
