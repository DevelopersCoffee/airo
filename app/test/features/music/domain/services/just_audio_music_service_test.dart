import 'dart:async';

import 'package:airo_app/features/music/domain/services/just_audio_music_service.dart';
import 'package:airo_app/features/music/domain/services/music_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

class _FakePlayer extends Fake implements AudioPlayer {
  final playerStates = StreamController<PlayerState>.broadcast();
  final processing = StreamController<ProcessingState>.broadcast();
  final positions = StreamController<Duration>.broadcast();
  final errors = StreamController<PlayerException>.broadcast();
  final loads = <String, Completer<Duration?>>{};
  final loaded = <String>[];

  @override
  bool playing = false;
  @override
  Duration position = Duration.zero;
  @override
  Duration? duration;

  @override
  Stream<PlayerState> get playerStateStream => playerStates.stream;
  @override
  Stream<ProcessingState> get processingStateStream => processing.stream;
  @override
  Stream<PlayerException> get errorStream => errors.stream;

  @override
  Stream<Duration> createPositionStream({
    int steps = 800,
    Duration minPeriod = const Duration(milliseconds: 200),
    Duration maxPeriod = const Duration(milliseconds: 200),
  }) => positions.stream;

  @override
  Future<Duration?> setUrl(
    String url, {
    Map<String, String>? headers,
    Duration? initialPosition,
    bool preload = true,
    dynamic tag,
  }) {
    loaded.add(url);
    return loads[url]?.future ?? Future.value(duration);
  }

  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> pause() async => playing = false;
  @override
  Future<void> seek(Duration? position, {int? index}) async =>
      this.position = position ?? Duration.zero;
}

MusicTrack _track(String id, {bool hasAudio = true}) => MusicTrack(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  duration: const Duration(minutes: 3),
  streamUrl: hasAudio ? 'https://example.com/$id.mp3' : null,
);

void main() {
  late _FakePlayer player;
  late JustAudioMusicService service;
  late List<MusicPlayerState> states;

  setUp(() async {
    player = _FakePlayer();
    service = JustAudioMusicService(player: player);
    await service.initialize();
    states = [];
    final subscription = service.getStateStream().listen(states.add);
    addTearDown(subscription.cancel);
    await pumpEventQueue();
  });

  test('a song that cannot load says so, and resume tries it again', () async {
    player.loads['https://example.com/a.mp3'] = Completer()
      ..completeError(Exception('404'));
    await service.playTrack(_track('a'));
    await pumpEventQueue();

    expect(states.last.currentTrack?.id, 'a');
    expect(states.last.isPlaying, isFalse);
    expect(states.last.isLoading, isFalse);
    expect(states.last.errorMessage, JustAudioMusicService.loadFailedMessage);

    player.loads.clear();
    await service.resume();
    await pumpEventQueue();
    expect(player.loaded, hasLength(2));
    expect(states.last.errorMessage, isNull);
    expect(states.last.isPlaying, isTrue);
  });

  test('a song without audio says so', () async {
    await service.playTrack(_track('a', hasAudio: false));
    await pumpEventQueue();
    expect(states.last.errorMessage, JustAudioMusicService.noSourceMessage);
  });

  test('a late failure does not disturb the song chosen after it', () async {
    final slow = player.loads['https://example.com/a.mp3'] = Completer();
    final first = service.playTrack(_track('a'));
    await pumpEventQueue();
    expect(states.last.isLoading, isTrue);

    await service.playTrack(_track('b'));
    slow.completeError(Exception('timed out'));
    await first;
    await pumpEventQueue();

    expect(states.last.currentTrack?.id, 'b');
    expect(states.last.errorMessage, isNull);
    expect(states.last.isPlaying, isTrue);
  });

  test('a stream that drops mid-song says so', () async {
    await service.playTrack(_track('a'));
    player.errors.add(PlayerException(0, 'connection lost', null));
    await pumpEventQueue();
    expect(states.last.errorMessage, JustAudioMusicService.loadFailedMessage);
    expect(states.last.isPlaying, isFalse);
  });

  test('progress follows the position while a song plays', () async {
    await service.playTrack(_track('a'));
    player.position = const Duration(seconds: 42);
    player.positions.add(player.position);
    await pumpEventQueue();
    expect(states.last.position, const Duration(seconds: 42));
  });

  test('the end of a song moves on, and the last one stops', () async {
    await service.playQueue([_track('a'), _track('b')]);
    player.processing.add(ProcessingState.completed);
    await pumpEventQueue();
    expect(states.last.currentTrack?.id, 'b');
    expect(states.last.isPlaying, isTrue);

    player.position = const Duration(minutes: 3);
    player.processing.add(ProcessingState.completed);
    await pumpEventQueue();
    expect(states.last.currentTrack?.id, 'b');
    expect(states.last.isPlaying, isFalse);
    expect(states.last.position, Duration.zero);
  });
}
