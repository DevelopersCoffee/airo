import 'package:airo_app/features/music/application/providers/music_provider.dart';
import 'package:airo_app/features/music/application/providers/music_tracks_provider.dart';
import 'package:airo_app/features/music/domain/services/music_service.dart';
import 'package:airo_app/features/music/presentation/screens/music_screen.dart';
import 'package:airo_app/features/music/presentation/widgets/mini_player.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestMusicService implements MusicService {
  _TestMusicService(this._state);

  final MusicPlayerState _state;
  final played = <(List<String>, int)>[];
  int resumes = 0;

  @override
  Future<void> dispose() async {}

  @override
  Stream<MusicPlayerState> getStateStream() async* {
    yield _state;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> next() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> playQueue(List<MusicTrack> tracks, {int startIndex = 0}) async {
    played.add(([for (final track in tracks) track.id], startIndex));
  }

  @override
  Future<void> playTrack(MusicTrack track) async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> resume() async => resumes++;

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> stop() async {}
}

void main() {
  const tracks = [
    MusicTrack(
      id: '1',
      title: 'Calm Start',
      artist: 'Asha',
      duration: Duration(minutes: 3, seconds: 12),
      streamUrl: 'https://example.com/stream1.m3u8',
    ),
    MusicTrack(
      id: '2',
      title: 'Focus Lane',
      artist: 'Ravi',
      duration: Duration(minutes: 2, seconds: 58),
      streamUrl: 'https://example.com/stream2.mp3',
    ),
    MusicTrack(
      id: '3',
      title: 'Night Echo',
      artist: 'Asha',
      duration: Duration(minutes: 4, seconds: 4),
      streamUrl: 'https://example.com/stream3.m3u8',
    ),
  ];

  late _TestMusicService service;

  Future<void> pumpBeats(
    WidgetTester tester, {
    MusicPlayerState state = const MusicPlayerState(),
    List<MusicTrack> library = tracks,
    double textScale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    service = _TestMusicService(state);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicTracksProvider.overrideWith((ref) async => library),
          musicServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Column(
            children: [
              Expanded(child: MusicScreen()),
              MiniPlayer(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // The page itself; each row of covers is a scrollable of its own.
  final page = find
      .descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      )
      .first;

  final playing = MusicPlayerState(
    currentTrack: tracks[0],
    isPlaying: true,
    position: const Duration(minutes: 1),
    duration: const Duration(minutes: 3, seconds: 12),
    queue: tracks,
    currentIndex: 0,
  );

  testWidgets('leads with covers and claims no history before any play', (
    tester,
  ) async {
    await pumpBeats(tester);

    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('Artists'), findsOneWidget);
    expect(find.text('Recently played'), findsNothing);
    expect(find.byType(AiroCoverArt), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Focus Lane'),
      200,
      scrollable: page,
    );
    expect(find.text('Focus Lane'), findsOneWidget);
  });

  testWidgets('shows recently played once a song has played', (tester) async {
    await pumpBeats(tester, state: playing);
    expect(find.text('Recently played'), findsOneWidget);
  });

  testWidgets('artists are left out when there is only one', (tester) async {
    await pumpBeats(tester, library: [tracks[0], tracks[2]]);
    expect(find.text('Artists'), findsNothing);
  });

  testWidgets('choosing a song queues the ones after it', (tester) async {
    await pumpBeats(tester);
    await tester.scrollUntilVisible(
      find.text('Focus Lane'),
      200,
      scrollable: page,
    );
    await tester.ensureVisible(find.text('Focus Lane'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Focus Lane'));
    expect(service.played.single.$1, ['1', '2', '3']);
    expect(service.played.single.$2, 1);
  });

  testWidgets('search filters songs and artists in place', (tester) async {
    await pumpBeats(tester);

    await tester.enterText(find.byType(TextField), 'asha');
    await tester.pumpAndSettle();
    expect(find.text('2 matches'), findsOneWidget);
    expect(find.text('Calm Start'), findsOneWidget);
    expect(find.text('Night Echo'), findsOneWidget);
    expect(find.text('Focus Lane'), findsNothing);
    expect(find.text('Playlists'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No songs or artists match "zzz".'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Playlists'), findsOneWidget);
  });

  testWidgets('queue sheet lists what is queued', (tester) async {
    await pumpBeats(tester, state: playing);
    await tester.tap(find.byTooltip('Open queue'));
    await tester.pumpAndSettle();
    expect(find.text('Queue'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Night Echo'), findsOneWidget);
  });

  testWidgets('mini player opens the full player', (tester) async {
    await pumpBeats(tester, state: playing);
    await tester.tap(find.bySemanticsLabel(RegExp('^Open player')));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('1:00'), findsOneWidget);
    expect(find.text('3:12'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsWidgets);
    expect(find.byTooltip('Previous song'), findsOneWidget);
  });

  testWidgets('a song that will not play says so and offers a retry', (
    tester,
  ) async {
    await pumpBeats(
      tester,
      state: MusicPlayerState(
        currentTrack: tracks[0],
        queue: tracks,
        currentIndex: 0,
        errorMessage: 'No connection.',
      ),
    );
    expect(find.text("Couldn't play"), findsOneWidget);
    await tester.tap(find.byTooltip('Try again'));
    expect(service.resumes, 1);
  });

  testWidgets('nothing overflows at twice the text size', (tester) async {
    await pumpBeats(tester, state: playing, textScale: 2);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
