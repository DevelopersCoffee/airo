import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_playlist_import/platform_playlist_import.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Startup resilience of `M3UParserService.fetchPlaylistOutcome` (#2157):
/// a stale cache must not hold startup on a full download, a cache that is
/// gone or corrupt must not leave the source failing on every launch, and a
/// slow download must give up in bounded time.
void main() {
  late SharedPreferences prefs;
  late Directory cacheDir;
  late HttpServer server;
  late String body;
  late Duration responseDelay;
  late bool contentLength;
  late List<String?> ifNoneMatchSeen;

  String playlist(String name) =>
      '#EXTM3U\n#EXTINF:-1 group-title="News",$name\n'
      'https://cdn.example.com/${name.toLowerCase().replaceAll(' ', '-')}.m3u8\n';

  M3UParserService newParser({
    Duration loadTimeout = M3UParserService.defaultLoadTimeout,
  }) => M3UParserService(
    dio: Dio(),
    prefs: prefs,
    cacheDirectoryProvider: () async => cacheDir,
    downloadDirectoryProvider: () async => cacheDir,
    loadTimeout: loadTimeout,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheDir = await Directory.systemTemp.createTemp('m3u_resilience_test_');
    body = playlist('First News');
    responseDelay = Duration.zero;
    contentLength = false;
    ifNoneMatchSeen = [];

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final ifNoneMatch = request.headers.value(HttpHeaders.ifNoneMatchHeader);
      ifNoneMatchSeen.add(ifNoneMatch);
      await Future<void>.delayed(responseDelay);
      final etag = '"${body.hashCode}"';
      if (ifNoneMatch == etag) {
        request.response.statusCode = HttpStatus.notModified;
      } else {
        request.response.headers.set(HttpHeaders.etagHeader, etag);
        if (contentLength) request.response.contentLength = body.length;
        request.response.write(body);
      }
      await request.response.close();
    });

    addTearDown(() async {
      await M3UParserService.debugWaitForInFlightFetches();
      await server.close(force: true);
      if (cacheDir.existsSync()) {
        await cacheDir.delete(recursive: true);
      }
    });
  });

  String url() => 'http://${server.address.address}:${server.port}/p.m3u';

  test(
    'reports download percent when the size is known, then parsing',
    () async {
      contentLength = true;
      final parser = newParser();
      await parser.setPlaylistUrl(url());
      final seen = <ImportProgress>[];

      await parser.fetchPlaylistOutcome(onProgress: seen.add);

      expect(seen.first.stage, ImportStage.download);
      final finished = seen.lastWhere((p) => p.stage == ImportStage.download);
      expect(finished.fraction, 1);
      expect(finished.totalBytes, body.length);
      expect(seen.last.stage, ImportStage.parse);

      seen.clear();
      await newParser().fetchPlaylistOutcome(onProgress: seen.add);
      expect(seen, isEmpty, reason: 'a cache hit downloads nothing');
    },
  );

  test('reports bytes without a percentage when the size is unknown', () async {
    final parser = newParser();
    await parser.setPlaylistUrl(url());
    final seen = <ImportProgress>[];

    await parser.fetchPlaylistOutcome(onProgress: seen.add);

    final received = seen.where((p) => p.receivedBytes != null);
    expect(received, isNotEmpty);
    expect(received.every((p) => p.totalBytes == null), isTrue);
    expect(received.every((p) => p.fraction == 0), isTrue);
  });

  test('a Retry that joins a running download gets its progress', () async {
    responseDelay = const Duration(milliseconds: 300);
    final parser = newParser(loadTimeout: const Duration(milliseconds: 50));
    await parser.setPlaylistUrl(url());
    final first = <ImportProgress>[];
    await parser.fetchPlaylistOutcome(onProgress: first.add);
    final countAtTimeout = first.length;

    final second = <ImportProgress>[];
    final outcome = await newParser().fetchPlaylistOutcome(
      onProgress: second.add,
    );

    expect(outcome.channels, hasLength(1));
    expect(second.first.stage, ImportStage.download);
    expect(second.last.stage, ImportStage.parse);
    expect(first, hasLength(countAtTimeout));
  });

  test('a stale cache loads at once and refreshes in the background', () async {
    final parser = newParser();
    await parser.setPlaylistUrl(url());
    expect(
      (await parser.fetchPlaylistOutcome()).channels.single.name,
      'First News',
    );

    // Age the cache past its validity and change the source.
    await prefs.setInt(
      'iptv_playlist_timestamp',
      DateTime.now().subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
    );
    body = playlist('Second News');
    responseDelay = const Duration(seconds: 2);

    final stopwatch = Stopwatch()..start();
    final stale = await newParser().fetchPlaylistOutcome();
    stopwatch.stop();

    expect(stale.channels.single.name, 'First News');
    expect(
      stopwatch.elapsed,
      lessThan(const Duration(seconds: 1)),
      reason: 'the stale copy must not wait on the download',
    );

    await M3UParserService.debugWaitForInFlightFetches();
    final refreshed = await newParser().fetchPlaylistOutcome();
    expect(refreshed.channels.single.name, 'Second News');
  });

  test('a corrupt cache is discarded and the source reloads', () async {
    final parser = newParser();
    await parser.setPlaylistUrl(url());
    await parser.fetchPlaylistOutcome();

    final cacheFile = File('${cacheDir.path}/iptv_channel_cache.json');
    expect(cacheFile.existsSync(), isTrue);
    await cacheFile.writeAsString('{not json');

    final outcome = await newParser().fetchPlaylistOutcome();

    expect(outcome.sourceUnavailable, isFalse);
    expect(outcome.channels.single.name, 'First News');
    expect(
      ifNoneMatchSeen.last,
      isNull,
      reason: 'a discarded cache must not be revalidated with its ETag',
    );
  });

  test('a 304 with no usable cache refetches without validators', () async {
    final parser = newParser();
    await parser.setPlaylistUrl(url());
    await parser.fetchPlaylistOutcome();

    // Cache metadata lost while the ETag survived: the server will answer
    // 304 to a copy the app no longer has.
    await prefs.remove('iptv_playlist_timestamp');

    final outcome = await newParser().fetchPlaylistOutcome();

    expect(outcome.sourceUnavailable, isFalse);
    expect(outcome.channels.single.name, 'First News');
    expect(ifNoneMatchSeen, hasLength(3));
    expect(ifNoneMatchSeen[1], isNotNull);
    expect(ifNoneMatchSeen[2], isNull);
  });

  test('a slow first load times out, then Retry is served from the cache '
      'the download filled', () async {
    responseDelay = const Duration(seconds: 1);
    final parser = newParser(loadTimeout: const Duration(milliseconds: 100));
    await parser.setPlaylistUrl(url());

    final first = await parser.fetchPlaylistOutcome();
    expect(first.sourceUnavailable, isTrue);

    await M3UParserService.debugWaitForInFlightFetches();
    final retry = await newParser(
      loadTimeout: const Duration(milliseconds: 100),
    ).fetchPlaylistOutcome();
    expect(retry.channels.single.name, 'First News');
    expect(
      ifNoneMatchSeen,
      hasLength(1),
      reason: 'Retry must not start a second download',
    );
  });

  test('a Retry during a slow load joins the running download', () async {
    responseDelay = const Duration(milliseconds: 500);
    final parser = newParser(loadTimeout: const Duration(milliseconds: 50));
    await parser.setPlaylistUrl(url());

    expect((await parser.fetchPlaylistOutcome()).sourceUnavailable, isTrue);
    expect(
      (await newParser(
        loadTimeout: const Duration(seconds: 5),
      ).fetchPlaylistOutcome()).channels.single.name,
      'First News',
    );
    expect(ifNoneMatchSeen, hasLength(1));
  });
}
