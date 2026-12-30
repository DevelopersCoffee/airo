import 'package:flutter/foundation.dart';
import 'package:platform_epg/platform_epg.dart';

import 'content_load_tracker.dart';

/// A [CompactEpgRepository] whose underlying data source can be swapped at
/// runtime. Used as the `fallback` of the app's [SnapshotBackedCompactEpgRepository]
/// in `main_tv.dart`: starts out delegating to [EmptyCompactEpgRepository]
/// (matching today's behavior, no regression), then [updateSource] is called
/// by [XmltvSourceRefreshService] once the user configures and successfully
/// refreshes an XMLTV source — no Riverpod provider re-override needed,
/// callers just re-query the same [compactEpgWindowProvider]/`.family`
/// instance after invalidation.
class MutableXmltvCompactEpgRepository implements CompactEpgRepository {
  MutableXmltvCompactEpgRepository({CompactEpgRepository? initial}) {
    if (initial != null) updateSource(initial);
  }

  final Map<String, _XmltvRepositorySource> _sources = {};
  final ValueNotifier<int> _revision = ValueNotifier(0);

  /// Changes each time a source delivers a newly parsed guide.
  ValueListenable<int> get revision => _revision;

  /// Progress of the guide refresh feeding this repository. Lives here because
  /// startup refreshes run outside the provider graph and share only this
  /// object with the UI.
  final ContentLoadTracker loadTracker = ContentLoadTracker();

  /// User-chosen correction for a guide that runs ahead of or behind local
  /// broadcast time (#2163). Positive values move every programme later.
  /// Applied to query bounds and results, so cached sources need no re-parse.
  Duration timeOffset = Duration.zero;

  var _disposed = false;

  void dispose() {
    _disposed = true;
    _revision.dispose();
    loadTracker.dispose();
  }

  /// Swaps the delegate. Pass `null` to revert to unavailable (e.g. when a
  /// source is removed).
  void updateSource(CompactEpgRepository? repository) {
    _sources.clear();
    if (repository != null) {
      updateNamedSource(
        sourceId: 'xmltv-user',
        priority: 0,
        repository: repository,
      );
    }
  }

  void updateNamedSource({
    required String sourceId,
    required int priority,
    required CompactEpgRepository repository,
  }) {
    final revision = _revision.value + 1;
    _sources[sourceId] = _XmltvRepositorySource(
      sourceId: sourceId,
      priority: priority,
      revision: '$revision',
      repository: repository,
    );
    // A refresh can outlive the provider scope that owned this repository.
    if (!_disposed) _revision.value = revision;
  }

  bool removeNamedSource(String sourceId) => _sources.remove(sourceId) != null;

  @override
  Future<CompactEpgSlice> loadCurrentNext({
    required Iterable<String> channelIds,
    required DateTime now,
  }) async {
    final window = await loadWindow(
      GuideWindowQuery(
        channelIds: channelIds,
        windowStart: now.toUtc(),
        windowEnd: now.toUtc().add(const Duration(days: 1)),
        now: now.toUtc(),
      ),
    );
    final entries = [
      for (final entry in window.entries)
        CompactEpgEntry.fromPrograms(
          channelId: entry.channelId,
          channelName: entry.channelName,
          channelNumber: entry.channelNumber,
          now: now.toUtc(),
          programs: entry.programs,
        ),
    ]..removeWhere((entry) => !entry.hasPrograms);
    return CompactEpgSlice(
      entries: entries,
      generatedAt: window.generatedAt,
      expiresAt: window.expiresAt,
      source: window.source,
    );
  }

  @override
  Future<CompactEpgWindow> loadWindow(GuideWindowQuery query) async {
    final offset = timeOffset;
    if (offset == Duration.zero) return _loadUnshifted(query);
    final window = await _loadUnshifted(
      GuideWindowQuery(
        channelIds: query.channelIds,
        windowStart: query.windowStart.subtract(offset),
        windowEnd: query.windowEnd.subtract(offset),
        now: query.now.subtract(offset),
      ),
    );
    return _shiftWindow(window, offset);
  }

  Future<CompactEpgWindow> _loadUnshifted(GuideWindowQuery query) async {
    if (_sources.isEmpty) {
      return const EmptyCompactEpgRepository().loadWindow(query);
    }
    final sources = _sources.values.toList(growable: false);
    final windows = await Future.wait([
      for (final source in sources) source.repository.loadWindow(query),
    ]);
    // The merger scans every entry for each requested channel. Playlists run to
    // thousands of channels and guides cover a few hundred, so ask only for the
    // ones that have programmes.
    final coveredIds = {
      for (final window in windows)
        for (final entry in window.entries) entry.channelId,
    };
    return const MultiSourceEpgMerger().merge(
      query: GuideWindowQuery(
        channelIds: query.channelIds.where(coveredIds.contains),
        windowStart: query.windowStart,
        windowEnd: query.windowEnd,
        now: query.now,
      ),
      sources: [
        for (var index = 0; index < sources.length; index++)
          EpgSourceWindow(
            source: EpgSourceDescriptor(
              sourceId: sources[index].sourceId,
              priority: sources[index].priority,
              revision: sources[index].revision,
            ),
            windowStart: windows[index].windowStart,
            windowEnd: windows[index].windowEnd,
            entries: windows[index].entries,
            generatedAt: windows[index].generatedAt,
            expiresAt: windows[index].expiresAt,
          ),
      ],
    );
  }
}

CompactEpgWindow _shiftWindow(CompactEpgWindow window, Duration offset) {
  return CompactEpgWindow(
    entries: [
      for (final entry in window.entries)
        CompactEpgWindowEntry(
          channelId: entry.channelId,
          channelName: entry.channelName,
          channelNumber: entry.channelNumber,
          programs: [
            for (final program in entry.programs)
              _shiftProgram(program, offset),
          ],
          gaps: [
            for (final gap in entry.gaps)
              CompactEpgGap(
                startsAt: gap.startsAt.add(offset),
                endsAt: gap.endsAt.add(offset),
                kind: gap.kind,
                adjacentProgramId: gap.adjacentProgramId,
              ),
          ],
          sourceRef: entry.sourceRef,
        ),
    ],
    windowStart: window.windowStart.add(offset),
    windowEnd: window.windowEnd.add(offset),
    generatedAt: window.generatedAt,
    expiresAt: window.expiresAt,
    source: window.source,
    schemaVersion: window.schemaVersion,
  );
}

CompactEpgProgram _shiftProgram(CompactEpgProgram program, Duration offset) {
  return CompactEpgProgram(
    programId: program.programId,
    title: program.title,
    startsAt: program.startsAt.add(offset),
    endsAt: program.endsAt.add(offset),
    eventId: program.eventId,
    subtitle: program.subtitle,
    category: program.category,
    rating: program.rating,
    description: program.description,
    categories: program.categories,
    episodeNumber: program.episodeNumber,
    iconUrl: program.iconUrl,
    isNew: program.isNew,
    isPremiere: program.isPremiere,
    previouslyShown: program.previouslyShown,
    kind: program.kind,
    schemaVersion: program.schemaVersion,
  );
}

class _XmltvRepositorySource {
  const _XmltvRepositorySource({
    required this.sourceId,
    required this.priority,
    required this.revision,
    required this.repository,
  });

  final String sourceId;
  final int priority;
  final String revision;
  final CompactEpgRepository repository;
}
