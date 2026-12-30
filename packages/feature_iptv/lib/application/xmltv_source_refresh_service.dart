import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:platform_epg/platform_epg.dart';
import 'package:platform_worker_jobs/platform_worker_jobs.dart';

import 'content_load_tracker.dart';
import 'guide_channel_id_matcher.dart';
import 'mutable_xmltv_compact_epg_repository.dart';
import 'xmltv_source_store.dart';

/// Whether [config] is the system guide's manifest row rather than an XMLTV
/// file URL.
bool isSystemManifestSource(XmltvSourceConfig config) =>
    config.kind == XmltvSourceKind.system &&
    (Uri.tryParse(config.url)?.path.toLowerCase().endsWith('.json') ?? false);

/// Downloads and parses a user-configured XMLTV URL, then swaps the result
/// into [MutableXmltvCompactEpgRepository] — the user-triggerable
/// counterpart to `main_tv.dart`'s existing debug-only
/// `warmTvDebugDefaultEpgCache`, but producing a full-timetable
/// [XmltvCompactEpgRepository] (via the native parse binding) rather than a
/// current/next-only snapshot.
class XmltvSourceRefreshService {
  XmltvSourceRefreshService({
    required this.dio,
    required this.sourceStore,
    required this.repository,
    required this.downloadDirectoryProvider,
    Duration Function()? naiveOffsetProvider,
  }) : naiveOffsetProvider =
           naiveOffsetProvider ?? (() => DateTime.now().timeZoneOffset);

  final Dio dio;
  final XmltvSourceStore sourceStore;
  final MutableXmltvCompactEpgRepository repository;
  final Future<Directory> Function() downloadDirectoryProvider;
  final Duration Function() naiveOffsetProvider;

  /// Downloads [url], parses it, and updates [repository]. Throws
  /// [ArgumentError] for an invalid URL (after recording the error to
  /// [sourceStore] so the UI can show it) and rethrows any download/parse
  /// failure after recording it — the caller decides how to surface it.
  Future<void> refresh(
    String url, {
    XmltvSourceKind kind = XmltvSourceKind.user,
    String? expectedSha256,
    String position = '',
  }) async {
    final trimmedUrl = url.trim();
    final uri = Uri.tryParse(trimmedUrl);
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      const message = 'Enter a valid HTTP(S) XMLTV URL.';
      await _recordFailureKeepingExistingUrl(
        trimmedUrl,
        message,
        kind: kind,
        expectedSha256: expectedSha256,
      );
      throw ArgumentError.value(url, 'url', message);
    }

    XmltvIngestGuard.assertSafeUrl(uri);

    // Note: the new URL is intentionally NOT persisted here. Persisting it
    // before the download succeeds would overwrite a previously-working
    // source's config (wiping its lastRefreshedAt) with an unconfirmed one —
    // if the download below then fails, the working URL would be lost with
    // no way to recover it. The URL only becomes the saved source on success
    // (below) or, in the failure path, if nothing was configured before.

    try {
      final parsed = await _downloadAndParse(
        trimmedUrl,
        expectedSha256: expectedSha256,
        position: position,
      );
      repository.updateNamedSource(
        sourceId: 'xmltv-${kind.name}',
        priority: kind == XmltvSourceKind.user ? 0 : 1,
        repository: parsed,
      );
      // Only now, after a successful download and parse, does the new URL
      // become the saved source.
      await sourceStore.save(
        XmltvSourceConfig(
          url: trimmedUrl,
          kind: kind,
          expectedSha256: expectedSha256,
          lastRefreshedAt: DateTime.now().toUtc(),
        ),
      );
    } on XmltvIngestBannedUrlException {
      rethrow;
    } catch (e) {
      await _recordFailureKeepingExistingUrl(
        trimmedUrl,
        e.toString(),
        kind: kind,
        expectedSha256: expectedSha256,
      );
      rethrow;
    }
  }

  Future<bool> _isGzip(File file, String url) async {
    if (url.toLowerCase().endsWith('.gz')) return true;
    final input = await file.open();
    try {
      final bytes = await input.read(2);
      return bytes.length == 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;
    } finally {
      await input.close();
    }
  }

  /// Records a failed refresh attempt without discarding a previously
  /// working source. If a source was already configured, its URL and
  /// [XmltvSourceConfig.lastRefreshedAt] are preserved and only [error] is
  /// attached. If nothing was configured yet, [attemptedUrl] is saved
  /// alongside [error] so the UI can show what was tried.
  Future<void> _recordFailureKeepingExistingUrl(
    String attemptedUrl,
    String error, {
    required XmltvSourceKind kind,
    String? expectedSha256,
  }) async {
    final existing = (await sourceStore.loadAll())
        .where((source) => source.kind == kind)
        .firstOrNull;
    if (existing != null) {
      await sourceStore.recordRefreshError(error, kind: kind);
    } else {
      await sourceStore.save(
        XmltvSourceConfig(
          url: attemptedUrl,
          kind: kind,
          expectedSha256: expectedSha256,
          lastError: error,
        ),
      );
    }
  }

  Future<void> refreshCountryShard(String country) async {
    final uri = Epgshare01CountryShard.resolve(country);
    await refresh(uri.toString(), kind: XmltvSourceKind.system);
  }

  /// Refreshes whatever source is already saved in [sourceStore]. No-op if
  /// nothing is configured yet.
  Future<void> refreshConfiguredSource() async {
    final config = await sourceStore.load();
    if (config == null) return;
    await refresh(
      config.url,
      kind: config.kind,
      expectedSha256: config.expectedSha256,
    );
  }

  Future<void> refreshConfiguredSources() async {
    // A system row recorded by [refreshSystemGuidesForCountries] holds the
    // manifest URL, not an XMLTV file. Refreshing it as XMLTV always fails
    // and would mark a healthy guide as broken; the manifest path owns it.
    final configs = [
      for (final config in await sourceStore.loadAll())
        if (!isSystemManifestSource(config)) config,
    ];
    for (final (index, config) in configs.indexed) {
      try {
        await refresh(
          config.url,
          kind: config.kind,
          expectedSha256: config.expectedSha256,
          position: ContentLoadProgress.position(index, configs.length),
        );
      } on Object {
        // Per-source state already records the error. A failed system guide
        // must not prevent a working user guide from refreshing.
      }
    }
  }

  Future<void> refreshSystemSourceFromManifest({
    required String manifestUrl,
    required String country,
  }) async {
    final manifestUri = _validManifestUri(manifestUrl);
    final manifest = await _loadManifest(manifestUri);
    final normalizedCountry = country.trim().toUpperCase();
    final guideUri = _resolveGuideUri(
      manifest,
      manifestUri: manifestUri,
      country: normalizedCountry,
    );
    if (guideUri == null) {
      throw StateError('System guide is unavailable for $normalizedCountry.');
    }
    final checksum = _checksumFor(manifest, country: normalizedCountry)!;
    await refresh(
      guideUri.toString(),
      kind: XmltvSourceKind.system,
      expectedSha256: checksum,
    );
  }

  /// Fetches only the `guide_$CC` shards present in the manifest for
  /// [countries] — never `guide_ALL` (a CDN/tooling artifact, not a device
  /// boot fetch; see the BYOC XMLTV system guide design doc) and never any
  /// country outside the caller's playlist. A country with no matching
  /// manifest entry is skipped rather than treated as an error, since the
  /// system guide only ever covers a subset of countries. Each fetched
  /// shard becomes its own named source (`xmltv-system-$CC`, priority 1)
  /// so one country's parse failure doesn't drop another's already-merged
  /// data. On success for at least one country, persists a single system
  /// [XmltvSourceConfig] (keyed on [manifestUrl]) recording the refresh —
  /// the store tracks one row per [XmltvSourceKind], matching the existing
  /// single-source system/user model.
  Future<void> refreshSystemGuidesForCountries({
    required String manifestUrl,
    required Set<String> countries,
  }) async {
    if (countries.isEmpty) return;
    final manifestUri = _validManifestUri(manifestUrl);
    final manifest = await _loadManifest(manifestUri);

    var anySucceeded = false;
    var anyAttempted = false;
    Object? lastFailure;
    final guides = <(String, Uri)>[];
    for (final country in countries) {
      final normalizedCountry = country.trim().toUpperCase();
      if (normalizedCountry.isEmpty) continue;
      final guideUri = _resolveGuideUri(
        manifest,
        manifestUri: manifestUri,
        country: normalizedCountry,
      );
      if (guideUri != null) guides.add((normalizedCountry, guideUri));
    }
    for (final (index, (normalizedCountry, guideUri)) in guides.indexed) {
      final checksum = _checksumFor(manifest, country: normalizedCountry)!;
      anyAttempted = true;
      try {
        final parsed = await _downloadAndParse(
          guideUri.toString(),
          expectedSha256: checksum,
          position: ContentLoadProgress.position(index, guides.length),
        );
        repository.updateNamedSource(
          sourceId: 'xmltv-system-$normalizedCountry',
          priority: 1,
          repository: parsed,
        );
        anySucceeded = true;
      } on Object catch (error) {
        lastFailure = error;
        // One country's bad shard must not drop guides already merged for
        // other countries, or block the caller's other playlist countries.
      }
    }

    if (anySucceeded) {
      await sourceStore.save(
        XmltvSourceConfig(
          url: manifestUri.toString(),
          kind: XmltvSourceKind.system,
          lastRefreshedAt: DateTime.now().toUtc(),
        ),
      );
    } else if (anyAttempted) {
      // Every shard failed: keep the guides already merged and the last
      // success time, but record that the source failed (#2163).
      await _recordFailureKeepingExistingUrl(
        manifestUri.toString(),
        lastFailure.toString(),
        kind: XmltvSourceKind.system,
      );
    }
  }

  Uri _validManifestUri(String manifestUrl) {
    final manifestUri = Uri.tryParse(manifestUrl.trim());
    if (manifestUri == null ||
        manifestUri.host.isEmpty ||
        manifestUri.scheme != 'https') {
      throw ArgumentError.value(
        manifestUrl,
        'manifestUrl',
        'System guide manifest must use HTTPS.',
      );
    }
    return manifestUri;
  }

  Future<Map<String, dynamic>> _loadManifest(Uri manifestUri) async {
    final response = await dio.get<dynamic>(
      manifestUri.toString(),
      options: Options(
        receiveTimeout: const Duration(seconds: 30),
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    return response.data as Map<String, dynamic>;
  }

  String? _checksumFor(
    Map<String, dynamic> manifest, {
    required String country,
  }) {
    final key = 'guide_$country';
    final checksum =
        (manifest['fileChecksums'] as Map<String, dynamic>?)?[key] as String?;
    if (checksum == null || !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(checksum)) {
      return null;
    }
    return checksum;
  }

  /// Resolves the same-origin URI for `guide_$country`, or null when the
  /// manifest has no entry (missing filename/checksum) for it.
  Uri? _resolveGuideUri(
    Map<String, dynamic> manifest, {
    required Uri manifestUri,
    required String country,
  }) {
    final key = 'guide_$country';
    final filename =
        (manifest['files'] as Map<String, dynamic>?)?[key] as String?;
    if (filename == null || _checksumFor(manifest, country: country) == null) {
      return null;
    }
    final guideUri = manifestUri.resolve(filename);
    if (guideUri.scheme != manifestUri.scheme ||
        guideUri.host != manifestUri.host ||
        guideUri.port != manifestUri.port) {
      throw StateError('System guide manifest attempted a cross-origin URL.');
    }
    return guideUri;
  }

  /// Downloads, checksum-verifies, ungzips if needed, and natively parses
  /// one XMLTV URL. Shared by [refresh] (single source, records to
  /// [sourceStore]) and [refreshSystemGuidesForCountries] (multiple
  /// per-country sources, records one summary row).
  Future<CompactEpgRepository> _downloadAndParse(
    String url, {
    String? expectedSha256,
    String position = '',
  }) async {
    XmltvIngestGuard.assertSafeUrl(Uri.parse(url));
    final load = repository.loadTracker.begin();
    void reportDownload(int received, int total) => load.report(
      ContentLoadProgress.download(
        label: 'Downloading guide$position...',
        receivedBytes: received,
        totalBytes: total,
      ),
    );
    final downloadDirectory = await downloadDirectoryProvider();
    await downloadDirectory.create(recursive: true);
    final token = DateTime.now().microsecondsSinceEpoch;
    final downloadFile = File(
      '${downloadDirectory.path}/xmltv_source_$token.download',
    );
    final guideFile = File('${downloadDirectory.path}/xmltv_source_$token.xml');
    try {
      reportDownload(0, -1);
      await dio.download(
        url,
        downloadFile.path,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 120),
          validateStatus: (status) =>
              status != null && status >= 200 && status < 300,
        ),
        onReceiveProgress: (received, total) {
          XmltvIngestGuard.assertSafeLength(compressedBytes: received);
          if (total > 0) {
            XmltvIngestGuard.assertSafeLength(compressedBytes: total);
          }
          reportDownload(received, total);
        },
      );
      load.report(ContentLoadProgress(label: 'Reading guide$position...'));
      XmltvIngestGuard.assertSafeLength(
        compressedBytes: await downloadFile.length(),
      );
      if (!await downloadFile.exists() || await downloadFile.length() == 0) {
        throw StateError('Downloaded XMLTV file was empty.');
      }
      if (expectedSha256 != null) {
        final actualSha256 = await const AiroWorkerExecutor().run(
          debugName: 'xmltv_source_checksum',
          kind: AiroWorkerJobKind.epgRefresh,
          computation: () => sha256.bind(downloadFile.openRead()).first,
        );
        if (actualSha256.toString().toLowerCase() !=
            expectedSha256.toLowerCase()) {
          throw StateError('Downloaded XMLTV checksum did not match manifest.');
        }
      }
      if (await _isGzip(downloadFile, url)) {
        await const AiroWorkerExecutor().run<void>(
          debugName: 'xmltv_source_decompress',
          kind: AiroWorkerJobKind.epgRefresh,
          computation: () => XmltvIngestGuard.gunzipFile(
            input: downloadFile,
            output: guideFile,
          ),
        );
      } else {
        await downloadFile.rename(guideFile.path);
      }
      return await _parseGuideOffMain(
        path: guideFile.path,
        ingestedAt: DateTime.now().toUtc(),
        naiveOffset: naiveOffsetProvider(),
      );
    } finally {
      load.end();
      if (await guideFile.exists()) {
        await guideFile.delete();
      }
      if (await downloadFile.exists()) {
        await downloadFile.delete();
      }
    }
  }
}

/// How long a downloaded guide counts as current. Published guides cover days
/// and are rebuilt daily; the parser's 15-minute default would call the guide
/// out of date while its programmes are still right.
const Duration _guideMaxAge = Duration(days: 1);

/// Reads and parses the guide in a worker.
///
/// The parser is synchronous Dart: on the UI isolate a country guide stopped
/// Live for over three seconds, long enough for Android to report a key press
/// as "not responding".
///
/// Top level so the job captures only these values, not the service.
Future<CompactEpgRepository> _parseGuideOffMain({
  required String path,
  required DateTime ingestedAt,
  required Duration naiveOffset,
}) => const AiroWorkerExecutor().run(
  debugName: 'xmltv_source_parse',
  kind: AiroWorkerJobKind.epgRefresh,
  computation: () {
    final content = File(path).readAsStringSync();
    return ChannelMatchedEpgRepository(
      guide: XmltvCompactEpgRepository.fromXmltv(
        content: content,
        ingestedAt: ingestedAt,
        maxAge: _guideMaxAge,
        naiveOffset: naiveOffset,
      ),
      guideIds: _programmeChannelIds(content),
    );
  },
);

/// Channel ids that have programmes. `<channel>` elements are not enough:
/// guides declare channels they carry no listings for.
Set<String> _programmeChannelIds(String content) {
  final pattern = RegExp(
    r'''<programme\b[^>]*?\bchannel\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  final raw = {
    for (final match in pattern.allMatches(content)) match.group(1)!,
  };
  return {
    for (final id in raw)
      id
          .trim()
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&apos;', "'")
          .replaceAll('&amp;', '&'),
  };
}
