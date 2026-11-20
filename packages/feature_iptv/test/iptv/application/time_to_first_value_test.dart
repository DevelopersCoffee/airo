import 'package:core_data/core_data.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_playlist/platform_playlist.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AiroDemoPlaylist (#1751)', () {
    test('demo channels are non-empty and carry fictional, legal test media', () {
      final channels = AiroDemoPlaylist.channels;
      expect(channels, isNotEmpty);
      expect(channels.length, 6);

      // Acceptance Criteria 5: No fabricated channel names that resemble real broadcasters.
      final forbiddenBroadcasters = [
        'bbc',
        'cnn',
        'espn',
        'hbo',
        'sky',
        'nbc',
        'cbs',
        'abc',
        'fox',
      ];
      for (final channel in channels) {
        expect(channel.name, contains('(Demo)'));
        expect(channel.streamUrl, isNotEmpty);
        expect(Uri.tryParse(channel.streamUrl)?.hasScheme, isTrue);

        final lowerName = channel.name.toLowerCase();
        for (final broad in forbiddenBroadcasters) {
          expect(
            lowerName.startsWith(broad) || lowerName.contains(' $broad '),
            isFalse,
            reason: '${channel.name} must not imitate real broadcaster $broad',
          );
        }
      }
    });

    test('isDemoConfig recognizes demo source config', () {
      final config = AiroDemoPlaylist.createConfig();
      expect(AiroDemoPlaylist.isDemoConfig(config), isTrue);

      final otherConfig = const ContentSourceConfig(
        id: 'user-m3u-1',
        kind: ContentSourceKind.m3u,
        label: 'My Provider',
        url: 'https://example.com/playlist.m3u',
      );
      expect(AiroDemoPlaylist.isDemoConfig(otherConfig), isFalse);
    });

    test('activate adds demo config to ContentSourceStore', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = ContentSourceStore(PreferencesStore(prefs));
      expect(await store.getAll(), isEmpty);

      await AiroDemoPlaylist.activate(store);
      final sources = await store.getAll();
      expect(sources.length, 1);
      expect(sources.first.id, AiroDemoPlaylist.sourceId);
      expect(sources.first.label, AiroDemoPlaylist.sourceLabel);
    });
  });

  group('PlaylistLoadingProgress & Honest Progress (#1751)', () {
    test('PlaylistLoadingProgress reports honest counted progress', () {
      const empty = PlaylistLoadingProgress();
      expect(empty.displayCount, isEmpty);
      expect(empty.displayStatus, 'Loading channels...');

      const progressWithTotal = PlaylistLoadingProgress(
        stage: 'Parsing playlist',
        loadedCount: 2300,
        totalCount: 10000,
        fraction: 0.23,
      );
      // Acceptance Criteria 4: Counted progress ("2,300 / 10,000 channels")
      expect(progressWithTotal.displayCount, '2300 / 10000 channels');
      expect(progressWithTotal.displayStatus, 'Parsing playlist (2300 / 10000 channels)');
      expect(progressWithTotal.fraction, 0.23);

      const progressWithoutTotal = PlaylistLoadingProgress(
        stage: 'Downloading',
        loadedCount: 50,
      );
      expect(progressWithoutTotal.displayCount, '50 channels loaded');
      expect(progressWithoutTotal.displayStatus, 'Downloading (50 channels loaded)');
    });

    test('PlaylistLoadingProgressNotifier reports chunks and progressive channels', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(playlistLoadingProgressProvider.notifier);
      expect(container.read(playlistLoadingProgressProvider).isLoading, isFalse);

      const testChunk = [
        IPTVChannel(
          id: 'chunk-1',
          name: 'First Chunk Channel 1',
          streamUrl: 'https://example.com/ch1.m3u8',
        ),
        IPTVChannel(
          id: 'chunk-2',
          name: 'First Chunk Channel 2',
          streamUrl: 'https://example.com/ch2.m3u8',
        ),
      ];

      notifier.reportChunk(testChunk, totalCount: 10000);
      final progress = container.read(playlistLoadingProgressProvider);
      expect(progress.isLoading, isTrue);
      expect(progress.hasPartialChannels, isTrue);
      expect(progress.loadedCount, 2);
      expect(progress.totalCount, 10000);
      expect(progress.partialChannels.length, 2);

      notifier.complete();
      expect(container.read(playlistLoadingProgressProvider).isLoading, isFalse);
    });
  });
}
