import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/services/music_service.dart';
import 'music_provider.dart';

/// Ids of the songs that really played, newest first, kept between launches.
final beatsHistoryProvider =
    NotifierProvider<BeatsHistoryNotifier, List<String>>(
      BeatsHistoryNotifier.new,
    );

class BeatsHistoryNotifier extends Notifier<List<String>> {
  static const storageKey = 'beats.recently_played.v1';
  static const maxEntries = 12;

  @override
  List<String> build() {
    ref.listen(musicPlayerStateProvider, (_, next) {
      final id = _playingId(next.value);
      if (id != null) _record(id);
    });
    unawaited(_restore());
    // A song may already be playing when Beats is first opened.
    final playing = _playingId(ref.read(musicPlayerStateProvider).value);
    return playing == null ? const [] : [playing];
  }

  static String? _playingId(MusicPlayerState? state) =>
      state != null && state.isPlaying ? state.currentTrack?.id : null;

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(storageKey) ?? const <String>[];
      if (!ref.mounted) return;
      final playedMeanwhile = state;
      if (saved.isNotEmpty) state = _merge(playedMeanwhile, saved);
      // Songs played while this was loading are newer than what was saved.
      if (playedMeanwhile.isNotEmpty) await _save(state);
    } on Object catch (error) {
      debugPrint('[BEATS] Could not read play history: $error');
    }
  }

  void _record(String id) {
    if (state.isNotEmpty && state.first == id) return;
    state = _merge([id], state);
    unawaited(_save(state));
  }

  static List<String> _merge(List<String> newer, List<String> older) =>
      <String>{...newer, ...older}.take(maxEntries).toList(growable: false);

  Future<void> _save(List<String> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(storageKey, ids);
    } on Object catch (error) {
      debugPrint('[BEATS] Could not save play history: $error');
    }
  }
}

/// A group of songs shown as one cover.
@immutable
class BeatsPlaylist {
  const BeatsPlaylist({
    required this.title,
    required this.subtitle,
    required this.tracks,
  });

  final String title;
  final String subtitle;
  final List<MusicTrack> tracks;
}

/// Playlists worked out from the songs themselves, so each name is true of
/// what is inside. One that would repeat the whole library is left out.
List<BeatsPlaylist> beatsPlaylistsFor(List<MusicTrack> tracks) {
  String count(int n) => n == 1 ? '1 song' : '$n songs';
  final short = tracks
      .where((track) => track.duration < const Duration(minutes: 3))
      .toList();
  final long = tracks
      .where((track) => track.duration >= const Duration(minutes: 3))
      .toList();
  return [
    if (tracks.isNotEmpty)
      BeatsPlaylist(
        title: 'Play everything',
        subtitle: count(tracks.length),
        tracks: tracks,
      ),
    if (short.isNotEmpty && long.isNotEmpty) ...[
      BeatsPlaylist(
        title: 'Quick listens',
        subtitle: 'Under 3 min · ${count(short.length)}',
        tracks: short,
      ),
      BeatsPlaylist(
        title: 'Longer listens',
        subtitle: '3 min and up · ${count(long.length)}',
        tracks: long,
      ),
    ],
  ];
}

/// Songs whose title or artist contains every word of [query].
List<MusicTrack> searchBeatsTracks(List<MusicTrack> tracks, String query) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return const [];
  return tracks.where((track) {
    final text = '${track.title} ${track.artist}'.toLowerCase();
    return words.every(text.contains);
  }).toList();
}
