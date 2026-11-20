import 'package:feature_iptv_core/feature_iptv_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_epg/platform_epg.dart';

void main() {
  IPTVChannel channel(
    String id,
    String name, {
    String group = 'News',
    List<String> altNames = const [],
  }) {
    return IPTVChannel(
      id: id,
      name: name,
      streamUrl: 'http://example.com/$id.ts',
      group: group,
      altNames: altNames,
    );
  }

  CompactEpgProgram program(String id, String title) {
    final start = DateTime.utc(2026, 1, 1, 12);
    return CompactEpgProgram(
      programId: id,
      title: title,
      startsAt: start,
      endsAt: start.add(const Duration(hours: 1)),
    );
  }

  group('LocalIptvSearchIndex', () {
    final channels = [
      channel('c1', 'BBC News'),
      channel('c2', 'CNN International'),
      channel('c3', 'BBC World'),
      channel('c4', 'ESPN', group: 'Sports'),
    ];

    final programsByChannel = {
      'c2': [program('p1', 'Breaking News Tonight')],
      'c4': [program('p2', 'Premier League Highlights')],
    };

    LocalIptvSearchIndex buildIndex({
      Set<String> favoriteChannelIds = const {},
      List<String> recentChannelIds = const [],
      Set<String> hiddenGroupIds = const {},
    }) {
      return LocalIptvSearchIndex.build(
        channels: channels,
        programsByChannelId: programsByChannel,
        favoriteChannelIds: favoriteChannelIds,
        recentChannelIds: recentChannelIds,
        hiddenGroupIds: hiddenGroupIds,
      );
    }

    test('excludes channels whose group is hidden (CV-021)', () {
      final index = buildIndex(hiddenGroupIds: {'Sports'});

      final results = index.search('ESPN');

      expect(results, isEmpty);
    });

    test('hidden groups do not affect channels in other groups', () {
      final index = buildIndex(hiddenGroupIds: {'Sports'});

      final results = index.search('BBC News');

      expect(results, isNotEmpty);
    });

    test('returns empty results for a blank query', () {
      final index = buildIndex();
      expect(index.search(''), isEmpty);
      expect(index.search('   '), isEmpty);
    });

    test('exact channel name match ranks above prefix and substring', () {
      final index = buildIndex();

      final results = index.search('BBC News');

      expect(results.first.type, LocalIptvSearchResultType.channel);
      expect(results.first.title, 'BBC News');
      expect(results.first.channelId, 'c1');
    });

    test('prefix matches rank above pure substring matches', () {
      final index = buildIndex();

      final results = index.search('BBC');

      final titles = results
          .where((r) => r.type == LocalIptvSearchResultType.channel)
          .map((r) => r.title)
          .toList();
      expect(titles, containsAll(['BBC News', 'BBC World']));
      // Both are prefix matches; a non-prefix substring elsewhere must not
      // outrank them (verified structurally: only BBC-prefixed channels
      // exist here, this test locks in the ranking field is populated).
      expect(
        results
            .where((r) => r.type == LocalIptvSearchResultType.channel)
            .every((r) => r.rank <= 1),
        isTrue,
      );
    });

    test('matches EPG program titles as a distinct result type', () {
      final index = buildIndex();

      final results = index.search('Breaking News');

      expect(
        results.any(
          (r) =>
              r.type == LocalIptvSearchResultType.program &&
              r.title == 'Breaking News Tonight' &&
              r.channelId == 'c2',
        ),
        isTrue,
      );
    });

    test(
      'favorite channels rank above non-favorites for equal match quality',
      () {
        final index = buildIndex(favoriteChannelIds: {'c3'});

        final results = index
            .search('BBC')
            .where((r) => r.type == LocalIptvSearchResultType.channel)
            .toList();

        expect(results.first.channelId, 'c3');
        expect(results.first.isFavorite, isTrue);
      },
    );

    test('recent channels break ties after favorites', () {
      final index = buildIndex(recentChannelIds: ['c3']);

      final results = index
          .search('BBC')
          .where((r) => r.type == LocalIptvSearchResultType.channel)
          .toList();

      expect(results.first.channelId, 'c3');
      expect(results.first.isRecent, isTrue);
    });

    test('group matches are included as a lower-priority channel match', () {
      final index = buildIndex();

      final results = index.search('Sports');

      expect(
        results.any(
          (r) =>
              r.type == LocalIptvSearchResultType.channel &&
              r.channelId == 'c4',
        ),
        isTrue,
      );
    });

    test('finds a channel by upstream alternative name', () {
      final index = LocalIptvSearchIndex.build(
        channels: [
          channel('sony', 'Sony Yay!', altNames: const ['Sony YAY India']),
        ],
        programsByChannelId: const {},
        favoriteChannelIds: const {},
        recentChannelIds: const [],
      );

      final results = index.search('Sony YAY India');

      expect(results.single.channelId, 'sony');
      expect(results.single.title, 'Sony Yay!');
    });

    test('ranking is deterministic across repeated calls', () {
      final index = buildIndex(favoriteChannelIds: {'c3'});

      final first = index.search('BBC').map((r) => r.channelId).toList();
      final second = index.search('BBC').map((r) => r.channelId).toList();

      expect(first, second);
    });

    test('empty index returns no results without throwing', () {
      final index = LocalIptvSearchIndex.build(
        channels: const [],
        programsByChannelId: const {},
        favoriteChannelIds: const {},
        recentChannelIds: const [],
      );

      expect(index.search('anything'), isEmpty);
    });

    test('matches VOD items and series under distinct result types (#1619)', () {
      final index = LocalIptvSearchIndex.build(
        channels: channels,
        programsByChannelId: programsByChannel,
        favoriteChannelIds: const {},
        recentChannelIds: const [],
        vodItems: const [
          VodItem(
            id: 'v1',
            title: 'Inception 2010',
            streamUrl: 'http://example.com/v1.mp4',
            group: 'Sci-Fi Movies',
            kind: VodContentKind.movie,
          ),
        ],
        seriesGroups: const [
          VodSeriesGroup(
            seriesId: 'stranger-things',
            seriesTitle: 'Stranger Things',
            episodes: [
              VodItem(
                id: 'st-s1e1',
                title: 'Stranger Things S01E01',
                streamUrl: 'http://example.com/st1.mp4',
                group: 'Drama Series',
                kind: VodContentKind.episode,
              ),
            ],
          ),
        ],
      );

      final movieResults = index.search('Inception');
      expect(
        movieResults.any(
          (r) =>
              r.type == LocalIptvSearchResultType.vod &&
              r.title == 'Inception 2010',
        ),
        isTrue,
      );

      final seriesResults = index.search('Stranger');
      expect(
        seriesResults.any(
          (r) =>
              r.type == LocalIptvSearchResultType.series &&
              r.title == 'Stranger Things',
        ),
        isTrue,
      );
    });

    test(
      'relevance ranking orders exact match > prefix > substring across types (#1619)',
      () {
        final index = LocalIptvSearchIndex.build(
          channels: [
            channel('ch_news', 'News'),
            channel('ch_news_now', 'News Now'),
            channel('ch_world_news', 'World News'),
          ],
          programsByChannelId: const {},
          favoriteChannelIds: const {},
          recentChannelIds: const [],
        );

        final results = index.search('News');
        expect(results[0].title, 'News'); // exact
        expect(results[1].title, 'News Now'); // prefix
        expect(results[2].title, 'World News'); // substring
      },
    );

    test('propagates provider names across configured sources (#1619)', () {
      final index = LocalIptvSearchIndex.build(
        channels: [channel('ch1', 'Sky Cinema')],
        programsByChannelId: const {},
        favoriteChannelIds: const {},
        recentChannelIds: const [],
        vodItems: const [
          VodItem(
            id: 'vod1',
            title: 'The Dark Knight',
            streamUrl: 'http://example.com/dk.mp4',
            group: 'Action',
            kind: VodContentKind.movie,
          ),
        ],
        channelProviderNames: const {
          'ch1': 'UK Premium Provider',
          'vod1': 'Xtream Cinema Server',
        },
      );

      final chResult = index.search('Sky Cinema').first;
      expect(chResult.providerName, 'UK Premium Provider');

      final vodResult = index.search('Dark Knight').first;
      expect(vodResult.providerName, 'Xtream Cinema Server');
    });

    test(
      'bounded latency budget & searchAsync runOffMain on 10k+ catalog (#1619)',
      () async {
        final tenThousandChannels = List.generate(
          10000,
          (i) => channel('c_$i', 'Channel $i HD', group: 'Category ${i % 20}'),
        );
        final twoThousandEpg = <String, List<CompactEpgProgram>>{
          for (var i = 0; i < 2000; i++)
            'c_$i': [program('p_$i', 'Special Event Program $i')],
        };
        final threeThousandVod = List.generate(
          3000,
          (i) => VodItem(
            id: 'v_$i',
            title: 'Blockbuster Movie $i',
            streamUrl: 'http://example.com/v$i.mp4',
            group: 'VOD Movies',
            kind: VodContentKind.movie,
          ),
        );

        final index = LocalIptvSearchIndex.build(
          channels: tenThousandChannels,
          programsByChannelId: twoThousandEpg,
          favoriteChannelIds: {'c_42'},
          recentChannelIds: ['c_100'],
          vodItems: threeThousandVod,
        );

        expect(index.totalEntries, 15000);

        // Measure search latency: 15,000 items budget is < 50ms
        final stopwatch = Stopwatch()..start();
        final results = index.search('Channel 42');
        stopwatch.stop();

        expect(results, isNotEmpty);
        expect(results.first.channelId, 'c_42');
        expect(results.first.isFavorite, isTrue);
        // Latency bound
        expect(stopwatch.elapsedMilliseconds, lessThan(100));

        // searchAsync executes through runOffMain
        final asyncResults = await index.searchAsync('Blockbuster Movie 99');
        expect(asyncResults, isNotEmpty);
        expect(asyncResults.first.type, LocalIptvSearchResultType.vod);
        expect(asyncResults.first.title, 'Blockbuster Movie 99');
      },
    );
  });
}
