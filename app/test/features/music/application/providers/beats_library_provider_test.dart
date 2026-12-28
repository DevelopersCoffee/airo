import 'dart:async';

import 'package:airo_app/features/music/application/providers/beats_library_provider.dart';
import 'package:airo_app/features/music/application/providers/music_provider.dart';
import 'package:airo_app/features/music/domain/services/music_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

MusicTrack _track(String title, String artist, int seconds) => MusicTrack(
  id: title,
  title: title,
  artist: artist,
  duration: Duration(seconds: seconds),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final short = _track('Carefree', 'Kevin MacLeod', 120);
  final long = _track('Night Echo', 'Asha', 240);

  test('search matches songs and artists, in any word order', () {
    final tracks = [short, long];
    expect(searchBeatsTracks(tracks, 'macleod'), [short]);
    expect(searchBeatsTracks(tracks, 'echo ASHA'), [long]);
    expect(searchBeatsTracks(tracks, 'asha carefree'), isEmpty);
    expect(searchBeatsTracks(tracks, '  '), isEmpty);
  });

  test('playlists that would repeat the whole library are left out', () {
    expect(beatsPlaylistsFor([]), isEmpty);
    expect(beatsPlaylistsFor([long]).single.title, 'Play everything');
    final playlists = beatsPlaylistsFor([short, long]);
    expect(playlists.map((playlist) => playlist.tracks), [
      [short, long],
      [short],
      [long],
    ]);
  });

  test(
    'history holds only songs that played, newest first, and is saved',
    () async {
      SharedPreferences.setMockInitialValues({
        BeatsHistoryNotifier.storageKey: ['old', 'Carefree'],
      });
      final states = StreamController<MusicPlayerState>();
      final container = ProviderContainer(
        overrides: [
          musicPlayerStateProvider.overrideWith((ref) => states.stream),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(states.close);
      container.listen(beatsHistoryProvider, (_, _) {});
      await pumpEventQueue();
      expect(container.read(beatsHistoryProvider), ['old', 'Carefree']);

      // Chosen but failed: not played.
      states.add(
        MusicPlayerState(currentTrack: long, errorMessage: 'No audio'),
      );
      await pumpEventQueue();
      expect(container.read(beatsHistoryProvider), ['old', 'Carefree']);

      states.add(MusicPlayerState(currentTrack: short, isPlaying: true));
      await pumpEventQueue();
      expect(container.read(beatsHistoryProvider), ['Carefree', 'old']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(BeatsHistoryNotifier.storageKey), [
        'Carefree',
        'old',
      ]);
    },
  );
}
