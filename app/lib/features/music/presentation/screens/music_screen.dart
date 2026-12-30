import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/providers/beats_library_provider.dart';
import '../../application/providers/music_provider.dart';
import '../../application/providers/music_tracks_provider.dart';
import '../../domain/services/music_service.dart';
import '../music_duration_format.dart';
import '../widgets/beats_cover_card.dart';
import '../widgets/track_credits.dart';
import '../../../../shared/widgets/responsive_center.dart';

/// Beats home: covers first, with a search field that filters in place.
///
/// The player itself is the docked mini player and the sheet it opens, so this
/// screen is only for choosing what to play.
class MusicScreen extends ConsumerStatefulWidget {
  const MusicScreen({super.key});

  @override
  ConsumerState<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends ConsumerState<MusicScreen> {
  final _searchController = TextEditingController();
  bool _showSongsAsList = false;

  static const _padding = EdgeInsets.symmetric(horizontal: 16);
  static const _gap = 12.0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(musicTracksProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Beats'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.queue_music),
            tooltip: 'Open queue',
            onPressed: () => _showQueueSheet(context),
          ),
        ],
      ),
      body: tracks.when(
        data: (tracks) => tracks.isEmpty
            ? _Message(
                icon: Icons.library_music_outlined,
                text: 'No songs yet',
                onRetry: () => ref.invalidate(musicTracksProvider),
              )
            : _buildLibrary(context, tracks),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => _Message(
          icon: Icons.error_outline,
          text: "Your songs couldn't be loaded.",
          onRetry: () => ref.invalidate(musicTracksProvider),
        ),
      ),
    );
  }

  Widget _buildLibrary(BuildContext context, List<MusicTrack> tracks) {
    // Only the current song matters here. Watching the whole state would
    // rebuild every cover each time the position moves.
    final currentId = ref.watch(
      musicPlayerStateProvider.select((state) => state.value?.currentTrack?.id),
    );
    final history = ref.watch(beatsHistoryProvider);
    final query = _searchController.text.trim();

    return ResponsiveCenter(
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverToBoxAdapter(child: _buildSearchField()),
          ),
          if (query.isNotEmpty)
            ..._buildResults(context, tracks, query, currentId)
          else
            ..._buildBrowse(context, tracks, history, currentId),
          SliverToBoxAdapter(
            child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: (_) => setState(() {}),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search songs and artists',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.clear),
                onPressed: () => setState(_searchController.clear),
              ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        filled: true,
      ),
    );
  }

  List<Widget> _buildResults(
    BuildContext context,
    List<MusicTrack> tracks,
    String query,
    String? currentId,
  ) {
    final results = searchBeatsTracks(tracks, query);
    if (results.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'No songs or artists match "$query".',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ];
    }
    return [
      _header(
        context,
        results.length == 1 ? '1 match' : '${results.length} matches',
      ),
      _songList(results, currentId),
    ];
  }

  List<Widget> _buildBrowse(
    BuildContext context,
    List<MusicTrack> tracks,
    List<String> history,
    String? currentId,
  ) {
    final byId = {for (final track in tracks) track.id: track};
    final recent = history.map((id) => byId[id]).nonNulls.toList();
    final artists = <String, List<MusicTrack>>{};
    for (final track in tracks) {
      (artists[track.artist] ??= []).add(track);
    }

    return [
      _header(context, 'Playlists'),
      _coverRow(
        context,
        side: 176,
        children: [
          for (final playlist in beatsPlaylistsFor(tracks))
            BeatsCoverCard(
              title: playlist.title,
              subtitle: playlist.subtitle,
              semanticLabel:
                  'Play playlist ${playlist.title}. ${playlist.subtitle}',
              cover: BeatsMosaicCover(
                covers: [
                  for (final track in playlist.tracks)
                    (title: track.title, imageUrl: track.albumArt),
                ],
              ),
              onTap: () => _play(playlist.tracks),
            ),
        ],
      ),
      if (recent.isNotEmpty) ...[
        _header(context, 'Recently played'),
        _coverRow(
          context,
          side: 128,
          children: [
            for (final track in recent) _songCard(track, recent, currentId),
          ],
        ),
      ],
      // With one artist this row would only repeat "Play everything".
      if (artists.length > 1) ...[
        _header(context, 'Artists'),
        _coverRow(
          context,
          side: 104,
          children: [
            for (final MapEntry(key: artist, value: songs) in artists.entries)
              BeatsCoverCard(
                title: artist,
                subtitle: songs.length == 1
                    ? '1 song'
                    : '${songs.length} songs',
                semanticLabel: 'Play songs by $artist',
                circular: true,
                cover: AiroCoverArt(
                  title: artist,
                  borderRadius: BorderRadius.circular(999),
                ),
                onTap: () => _play(songs),
              ),
          ],
        ),
      ],
      _header(
        context,
        'All songs',
        trailing: SegmentedButton<bool>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: false, label: Text('Covers')),
            ButtonSegment(value: true, label: Text('List')),
          ],
          selected: {_showSongsAsList},
          onSelectionChanged: (choice) =>
              setState(() => _showSongsAsList = choice.single),
        ),
      ),
      if (_showSongsAsList)
        _songList(tracks, currentId)
      else
        _songGrid(tracks, currentId),
      // The songs' licences require this credit to stay visible in the app.
      SliverPadding(
        padding: _padding,
        sliver: SliverToBoxAdapter(child: TrackCredits(tracks: tracks)),
      ),
    ];
  }

  Widget _header(BuildContext context, String title, {Widget? trailing}) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
      sliver: SliverToBoxAdapter(
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }

  Widget _coverRow(
    BuildContext context, {
    required double side,
    required List<Widget> children,
  }) {
    return SliverToBoxAdapter(
      child: SizedBox(
        height: side + BeatsCoverCard.textHeight(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: _padding,
          itemCount: children.length,
          separatorBuilder: (_, _) => const SizedBox(width: _gap),
          itemBuilder: (_, index) =>
              SizedBox(width: side, child: children[index]),
        ),
      ),
    );
  }

  Widget _songGrid(List<MusicTrack> tracks, String? currentId) {
    return SliverPadding(
      padding: _padding,
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final columns = ResponsiveBreakpoints.getGridColumns(width);
          final side = (width - _gap * (columns - 1)) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: _gap,
              mainAxisSpacing: 16,
              mainAxisExtent: side + BeatsCoverCard.textHeight(context),
            ),
            itemCount: tracks.length,
            itemBuilder: (_, index) =>
                _songCard(tracks[index], tracks, currentId),
          );
        },
      ),
    );
  }

  Widget _songCard(
    MusicTrack track,
    List<MusicTrack> queue,
    String? currentId,
  ) {
    return BeatsCoverCard(
      title: track.title,
      subtitle: track.artist,
      semanticLabel: 'Play ${track.title} by ${track.artist}',
      isCurrent: track.id == currentId,
      cover: AiroCoverArt(title: track.title, imageUrl: track.albumArt),
      onTap: () => _play(queue, start: track),
    );
  }

  Widget _songList(List<MusicTrack> tracks, String? currentId) {
    return SliverList.builder(
      itemCount: tracks.length,
      itemBuilder: (context, index) {
        final track = tracks[index];
        return _SongTile(
          track: track,
          isCurrent: track.id == currentId,
          onTap: () => _play(tracks, start: track),
        );
      },
    );
  }

  /// Plays [queue] from [start], so Next carries on through what was on screen.
  void _play(List<MusicTrack> queue, {MusicTrack? start}) {
    final index = start == null ? 0 : queue.indexOf(start);
    ref.read(musicControllerProvider).playQueue(queue, startIndex: index);
  }

  Future<void> _showQueueSheet(BuildContext context) {
    return showAiroGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _QueueSheet(),
    );
  }
}

class _SongTile extends StatelessWidget {
  const _SongTile({
    required this.track,
    required this.isCurrent,
    required this.onTap,
  });

  final MusicTrack track;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: isCurrent,
      leading: SizedBox.square(
        dimension: 56,
        child: AiroCoverArt(
          title: track.title,
          imageUrl: track.albumArt,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${track.artist} · ${formatMusicTrackDuration(track.duration)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Icon(
        isCurrent ? Icons.graphic_eq : Icons.play_arrow,
        semanticLabel: isCurrent ? 'Current song' : 'Play',
      ),
      onTap: onTap,
    );
  }
}

class _QueueSheet extends ConsumerWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (queue, currentIndex) = ref.watch(
      musicPlayerStateProvider.select(
        (state) => (
          state.value?.queue ?? const <MusicTrack>[],
          state.value?.currentIndex ?? -1,
        ),
      ),
    );

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text('Queue', style: Theme.of(context).textTheme.titleLarge),
        ),
        if (queue.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Text('Play a song and the ones after it will show here.'),
          ),
        for (final (index, track) in queue.indexed)
          _SongTile(
            track: track,
            isCurrent: index == currentIndex,
            onTap: () => ref
                .read(musicControllerProvider)
                .playQueue(queue, startIndex: index),
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    required this.onRetry,
  });

  final IconData icon;
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 64, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}
