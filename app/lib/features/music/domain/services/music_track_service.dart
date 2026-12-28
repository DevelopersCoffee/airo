import 'music_service.dart';

/// Simple music track service with sample tracks
class MusicTrackService {
  static const _artist = 'Kevin MacLeod';
  static const _streamBase =
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree';

  /// CC BY 4.0 lets the app stream these tracks as long as it shows this.
  static const _credit = TrackCredit(
    author: _artist,
    licenseName: 'CC BY 4.0',
    licenseUrl: 'https://creativecommons.org/licenses/by/4.0/',
    sourceUrl: 'https://incompetech.com/',
  );

  /// Openly licensed sample tracks. Ids are the recordings' ISRCs; file names
  /// come from https://incompetech.com/music/royalty-free/pieces.json, because
  /// some differ from the title.
  static Future<List<MusicTrack>> getSampleTracks() async {
    return const [
      MusicTrack(
        id: 'USUAN2300003',
        title: 'Morning',
        artist: _artist,
        duration: Duration(minutes: 2, seconds: 33),
        streamUrl: '$_streamBase/Morning.mp3',
        credit: _credit,
      ),
      MusicTrack(
        id: 'USUAN2300002',
        title: 'Evening',
        artist: _artist,
        duration: Duration(minutes: 3, seconds: 6),
        streamUrl: '$_streamBase/Evening.mp3',
        credit: _credit,
      ),
      MusicTrack(
        id: 'USUAN1800008',
        title: 'Almost New',
        artist: _artist,
        duration: Duration(minutes: 3, seconds: 23),
        streamUrl: '$_streamBase/Almost%20New.mp3',
        credit: _credit,
      ),
      MusicTrack(
        id: 'USUAN1800004',
        title: 'Getting it Done',
        artist: _artist,
        duration: Duration(minutes: 3, seconds: 30),
        streamUrl: '$_streamBase/Getting%20it%20Done.mp3',
        credit: _credit,
      ),
      MusicTrack(
        id: 'USUAN1800019',
        title: 'Dream Catcher',
        artist: _artist,
        duration: Duration(minutes: 6, seconds: 17),
        streamUrl: '$_streamBase/Dream%20Catcher.mp3',
        credit: _credit,
      ),
    ];
  }
}
