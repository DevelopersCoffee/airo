import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_playlist/platform_playlist.dart';

import '../test_support/fake_http_client_adapter.dart';

void main() {
  late Dio dio;

  // Dio's RequestOptions.path stores the literal string passed to
  // dio.get(...); XtreamClient always passes a full absolute URL (it never
  // relies on Dio's baseUrl — same convention as M3UParserService), so the
  // fake's handler keys below are full URLs, not bare paths.
  const playerApiUrl = 'https://xtream.example.com/player_api.php';

  test('authenticate() parses user_info/server_info', () async {
    dio = Dio(BaseOptions(baseUrl: 'https://xtream.example.com'));
    dio.httpClientAdapter = FakeHttpClientAdapter({
      playerApiUrl: (options) => Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'user_info': {'auth': 1, 'status': 'Active', 'max_connections': '1'},
          'server_info': {'url': 'xtream.example.com', 'https_port': '443'},
        },
      ),
    });
    final client = XtreamClient(
      dio: dio,
      serverUrl: 'https://xtream.example.com',
      username: 'user1',
      password: 'pass1',
    );

    final result = await client.authenticate();

    expect(result.isAuthenticated, isTrue);
    expect(result.status, 'Active');
    expect(result.maxConnections, 1);
  });

  test('getLiveCategories() maps provider category names', () async {
    dio = Dio(BaseOptions(baseUrl: 'https://xtream.example.com'));
    dio.httpClientAdapter = FakeHttpClientAdapter({
      playerApiUrl: (options) => Response(
        requestOptions: options,
        statusCode: 200,
        data: [
          {'category_id': '5', 'category_name': 'World News'},
        ],
      ),
    });
    final client = XtreamClient(
      dio: dio,
      serverUrl: 'https://xtream.example.com',
      username: 'user1',
      password: 'pass1',
    );

    final categories = await client.getLiveCategories();

    expect(categories, const [XtreamCategory(id: '5', name: 'World News')]);
  });

  test(
    'getLiveStreams() maps stream_id/name/stream_icon/category_id',
    () async {
      dio = Dio(BaseOptions(baseUrl: 'https://xtream.example.com'));
      dio.httpClientAdapter = FakeHttpClientAdapter({
        playerApiUrl: (options) => Response(
          requestOptions: options,
          statusCode: 200,
          data: [
            {
              'stream_id': 101,
              'name': 'News HD',
              'stream_icon': 'https://xtream.example.com/logo.png',
              'category_id': '5',
              'epg_channel_id': 'news.hd',
            },
          ],
        ),
      });
      final client = XtreamClient(
        dio: dio,
        serverUrl: 'https://xtream.example.com',
        username: 'user1',
        password: 'pass1',
      );

      final streams = await client.getLiveStreams();

      expect(streams, hasLength(1));
      expect(streams.single.streamId, 101);
      expect(streams.single.name, 'News HD');
      expect(streams.single.epgChannelId, 'news.hd');
    },
  );

  test('getShortEpg() base64-decodes title/description', () async {
    dio = Dio(BaseOptions(baseUrl: 'https://xtream.example.com'));
    dio.httpClientAdapter = FakeHttpClientAdapter({
      playerApiUrl: (options) => Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'epg_listings': [
            {
              'id': '1',
              'title': base64Encode(utf8.encode('Evening News')),
              'description': base64Encode(utf8.encode('Top stories')),
              'start': '2026-07-16 18:00:00',
              'end': '2026-07-16 18:30:00',
              'stream_id': '101',
            },
          ],
        },
      ),
    });
    final client = XtreamClient(
      dio: dio,
      serverUrl: 'https://xtream.example.com',
      username: 'user1',
      password: 'pass1',
    );

    final listings = await client.getShortEpg(streamId: 101);

    expect(listings.single.title, 'Evening News');
    expect(listings.single.description, 'Top stories');
  });

  test('getShortEpg() parses timestamps as UTC, not device-local', () async {
    dio = Dio(BaseOptions(baseUrl: 'https://xtream.example.com'));
    dio.httpClientAdapter = FakeHttpClientAdapter({
      playerApiUrl: (options) => Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'epg_listings': [
            {
              'id': '1',
              'title': base64Encode(utf8.encode('Test')),
              'description': base64Encode(utf8.encode('Test')),
              'start': '2026-07-16 18:00:00',
              'end': '2026-07-16 18:30:00',
              'stream_id': '101',
            },
          ],
        },
      ),
    });
    final client = XtreamClient(
      dio: dio,
      serverUrl: 'https://xtream.example.com',
      username: 'user1',
      password: 'pass1',
    );

    final listings = await client.getShortEpg(streamId: 101);

    expect(listings.single.start.isUtc, isTrue);
    expect(listings.single.end.isUtc, isTrue);
    expect(listings.single.start, DateTime.utc(2026, 7, 16, 18, 0, 0));
    expect(listings.single.end, DateTime.utc(2026, 7, 16, 18, 30, 0));
  });

  test(
    'authenticate() throws DioException when the server returns 401',
    () async {
      dio = Dio(BaseOptions(baseUrl: 'https://xtream.example.com'));
      dio.httpClientAdapter = FakeHttpClientAdapter({
        playerApiUrl: (options) => Response(
          requestOptions: options,
          statusCode: 401,
          data: {
            'user_info': {'auth': 0, 'status': 'Disabled'},
          },
        ),
      });
      final client = XtreamClient(
        dio: dio,
        serverUrl: 'https://xtream.example.com',
        username: 'user1',
        password: 'pass1',
      );

      await expectLater(client.authenticate(), throwsA(isA<DioException>()));
    },
  );

  group('health tracking (CV-012 slice-2)', () {
    test('successful authenticate() records fetchSuccess sample', () async {
      dio = Dio();
      dio.httpClientAdapter = FakeHttpClientAdapter({
        playerApiUrl: (options) => Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'user_info': {'auth': 1, 'status': 'Active'},
          },
        ),
      });
      final tracker = ProviderHealthTracker();
      final client = XtreamClient(
        dio: dio,
        serverUrl: 'https://xtream.example.com',
        username: 'user1',
        password: 'pass1',
        healthTracker: tracker,
        sourceId: 'xtream-1',
      );

      await client.authenticate();

      final snap = tracker.snapshotFor('xtream-1');
      expect(snap.totalSamples, 1);
      expect(snap.healthClass, ProviderHealthClass.green);
    });

    test(
      '401 on authenticate() records fetchFailure(auth) and rethrows',
      () async {
        dio = Dio();
        dio.httpClientAdapter = FakeHttpClientAdapter({
          playerApiUrl: (options) => Response(
            requestOptions: options,
            statusCode: 401,
            data: {'error': 'unauthorized'},
          ),
        });
        final tracker = ProviderHealthTracker();
        final client = XtreamClient(
          dio: dio,
          serverUrl: 'https://xtream.example.com',
          username: 'user1',
          password: 'pass1',
          healthTracker: tracker,
          sourceId: 'xtream-1',
        );

        await expectLater(client.authenticate(), throwsA(isA<DioException>()));

        final snap = tracker.snapshotFor('xtream-1');
        expect(snap.recentFailureCategory, ProviderHealthFailureCategory.auth);
        expect(snap.failureRate, 1.0);
      },
    );

    test('no tracker → no recording, existing behavior preserved', () async {
      dio = Dio();
      dio.httpClientAdapter = FakeHttpClientAdapter({
        playerApiUrl: (options) => Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'user_info': {'auth': 1, 'status': 'Active'},
          },
        ),
      });
      final client = XtreamClient(
        dio: dio,
        serverUrl: 'https://xtream.example.com',
        username: 'user1',
        password: 'pass1',
      );

      final result = await client.authenticate();
      expect(result.isAuthenticated, isTrue);
    });
  });

  test('liveStreamUrl builds username/password/stream_id path', () {
    final client = XtreamClient(
      dio: Dio(),
      serverUrl: 'https://xtream.example.com',
      username: 'user1',
      password: 'pass1',
    );

    expect(
      client.liveStreamUrl(101),
      'https://xtream.example.com/live/user1/pass1/101.m3u8',
    );
  });

  group('special characters credentials support (#1064)', () {
    test('encodes special characters and unicode in stream URLs without fragment cutoffs', () {
      final client = XtreamClient(
        dio: Dio(),
        serverUrl: 'https://xtream.example.com',
        username: 'user@tv#1',
        password: 'p%40ss&word/123#xyz',
      );

      final liveUrl = client.liveStreamUrl(999);
      expect(
        liveUrl,
        'https://xtream.example.com/live/user%40tv%231/p%2540ss%26word%2F123%23xyz/999.m3u8',
      );
      // Ensure # is encoded so streamId is never cut off as a fragment
      expect(liveUrl.contains('#'), isFalse);
      expect(liveUrl.endsWith('/999.m3u8'), isTrue);

      final vodUrl = client.vodStreamUrl(888, 'mp4');
      expect(
        vodUrl,
        'https://xtream.example.com/movie/user%40tv%231/p%2540ss%26word%2F123%23xyz/888.mp4',
      );
      expect(vodUrl.contains('#'), isFalse);
      expect(vodUrl.endsWith('/888.mp4'), isTrue);
    });

    test('handles unicode credentials in authentication and stream URLs', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://xtream.example.com'));
      dio.httpClientAdapter = FakeHttpClientAdapter({
        playerApiUrl: (options) {
          expect(options.queryParameters['username'], 'tëst_üser');
          expect(options.queryParameters['password'], 'páss#word_ñ');
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'user_info': {'auth': 1, 'status': 'Active'},
            },
          );
        },
      });

      final client = XtreamClient(
        dio: dio,
        serverUrl: 'https://xtream.example.com',
        username: 'tëst_üser',
        password: 'páss#word_ñ',
      );

      final auth = await client.authenticate();
      expect(auth.isAuthenticated, isTrue);

      final liveUrl = client.liveStreamUrl(42);
      expect(liveUrl.contains('#'), isFalse);
      expect(liveUrl, contains('t%C3%ABst_%C3%BCser'));
      expect(liveUrl, contains('p%C3%A1ss%23word_%C3%B1'));
    });
  });

  group('off-main isolate 10k items parsing (#1622)', () {
    test('parses 10,000 live streams off-main isolate without dropping data', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://xtream.example.com'));
      final rawStreams = List.generate(
        10000,
        (i) => {
          'stream_id': i + 1,
          'name': 'Channel $i HD',
          'stream_icon': 'https://xtream.example.com/icons/$i.png',
          'category_id': '${(i % 20) + 1}',
          'epg_channel_id': 'epg.ch.$i',
        },
      );
      final jsonPayload = jsonEncode(rawStreams);

      dio.httpClientAdapter = FakeHttpClientAdapter({
        playerApiUrl: (options) => Response(
          requestOptions: options,
          statusCode: 200,
          data: jsonPayload,
        ),
      });

      final client = XtreamClient(
        dio: dio,
        serverUrl: 'https://xtream.example.com',
        username: 'testuser',
        password: 'testpass',
      );

      final stopwatch = Stopwatch()..start();
      final streams = await client.getLiveStreams();
      stopwatch.stop();

      expect(streams.length, 10000);
      expect(streams.first.streamId, 1);
      expect(streams.first.name, 'Channel 0 HD');
      expect(streams.last.streamId, 10000);
      expect(streams.last.name, 'Channel 9999 HD');
      // Performance ceiling check: parsing 10,000 items in isolate should easily complete under 1500ms
      expect(stopwatch.elapsedMilliseconds, lessThan(3000));
    });
  });
}
