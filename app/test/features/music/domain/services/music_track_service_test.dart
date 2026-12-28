import 'package:airo_app/features/music/domain/services/music_track_service.dart';
import 'package:airo_app/features/music/presentation/widgets/track_credits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every sample streams its own file from its licensed source', () async {
    final tracks = await MusicTrackService.getSampleTracks();

    expect(tracks, hasLength(5));
    expect(tracks.map((track) => track.id).toSet(), hasLength(5));
    expect(tracks.map((track) => track.streamUrl).toSet(), hasLength(5));
    for (final track in tracks) {
      final stream = Uri.parse(track.streamUrl!);
      expect(stream.scheme, 'https');
      expect(stream.host, Uri.parse(track.credit!.sourceUrl).host);
      expect(track.credit!.licenseName, 'CC BY 4.0');
    }
  });

  testWidgets('credits name every sample, its author and licence', (
    tester,
  ) async {
    final tracks = await MusicTrackService.getSampleTracks();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TrackCredits(tracks: tracks)),
      ),
    );

    for (final track in tracks) {
      expect(find.textContaining(track.title), findsOneWidget);
    }
    expect(find.textContaining('by Kevin MacLeod'), findsOneWidget);
    expect(find.text('CC BY 4.0 licence'), findsOneWidget);
    expect(find.text('incompetech.com'), findsOneWidget);
  });
}
