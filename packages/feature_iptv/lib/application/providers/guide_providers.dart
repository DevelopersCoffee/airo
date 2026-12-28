import 'dart:async';
import 'dart:io';

import 'package:core_data/core_data.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_epg/platform_epg.dart';

import '../../presentation/widgets/epg_program_progress.dart';
import '../country_xmltv_guide_coordinator.dart';
import '../epg_channel_match_override_store.dart';
import '../guide_window_query.dart';
import '../mutable_xmltv_compact_epg_repository.dart';
import '../xmltv_source_refresh_service.dart';
import '../xmltv_source_store.dart';
import 'channel_filters_provider.dart';
import 'iptv_providers.dart';

final epgChannelMatchOverrideStoreProvider =
    Provider<EpgChannelMatchOverrideStore>((ref) {
      return EpgChannelMatchOverrideStore(
        PreferencesStore(ref.watch(sharedPreferencesProvider)),
      );
    });

final xmltvSourceStoreProvider = Provider<XmltvSourceStore>((ref) {
  return XmltvSourceStore(
    PreferencesStore(ref.watch(sharedPreferencesProvider)),
  );
});

/// One app-lifetime instance — [XmltvSourceRefreshService] mutates it via
/// [MutableXmltvCompactEpgRepository.updateSource]; nothing re-creates it.
final mutableXmltvCompactEpgRepositoryProvider =
    Provider<MutableXmltvCompactEpgRepository>((ref) {
      final repository = MutableXmltvCompactEpgRepository();
      ref.onDispose(repository.dispose);
      return repository;
    });

final xmltvSourceRefreshServiceProvider = Provider<XmltvSourceRefreshService>((
  ref,
) {
  return XmltvSourceRefreshService(
    dio: ref.watch(dioProvider),
    sourceStore: ref.watch(xmltvSourceStoreProvider),
    repository: ref.watch(mutableXmltvCompactEpgRepositoryProvider),
    downloadDirectoryProvider: () async => Directory.systemTemp,
  );
});

final countryXmltvGuideCoordinatorProvider =
    Provider<CountryXmltvGuideCoordinator>((ref) {
      return CountryXmltvGuideCoordinator(
        sourceStore: ref.watch(xmltvSourceStoreProvider),
        refreshCountryShard: (country) => ref
            .read(xmltvSourceRefreshServiceProvider)
            .refreshCountryShard(country),
      );
    });

/// Keep-alive: first-run prompt and Settings both write
/// [channelFiltersProvider.country], so this is the single fetch edge.
final countryXmltvGuideSyncProvider = Provider<void>((ref) {
  ref.listen<String?>(
    channelFiltersProvider.select((filters) => filters.country),
    (previous, next) {
      unawaited(
        ref
            .read(countryXmltvGuideCoordinatorProvider)
            .sync(country: next)
            .catchError((Object error, StackTrace stackTrace) {
              debugPrint('[CountryXmltvGuide] sync failed for $next: $error');
            })
            .then((_) {
              ref.invalidate(xmltvSourceConfigProvider);
              ref.invalidate(guidePagedWindowProvider);
            }),
      );
    },
    fireImmediately: true,
  );
});

final xmltvSourceConfigProvider = FutureProvider<XmltvSourceConfig?>((
  ref,
) async {
  return ref.watch(xmltvSourceStoreProvider).load();
});

/// Every configured guide source (system and user), for the guide health
/// panel (#2163).
final xmltvSourcesProvider = FutureProvider<List<XmltvSourceConfig>>((
  ref,
) async {
  return ref.watch(xmltvSourceStoreProvider).loadAll();
});

/// Refreshes every configured guide source now: the user's XMLTV URL and,
/// when the built-in guide comes from the published manifest, its shards
/// for the countries in the loaded playlist. Failures stay recorded per
/// source; the last good guide is kept (#2163).
final guideManualRefreshProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    final service = ref.read(xmltvSourceRefreshServiceProvider);
    final sources = await ref.read(xmltvSourceStoreProvider).loadAll();
    await service.refreshConfiguredSources();

    final manifest = sources.where(isSystemManifestSource).firstOrNull;
    if (manifest != null) {
      final channels = await ref.read(iptvChannelsProvider.future);
      final countries = {
        for (final channel in channels)
          if (channel.country != null && channel.country!.isNotEmpty)
            channel.country!.toUpperCase(),
      };
      if (countries.isNotEmpty) {
        try {
          await service.refreshSystemGuidesForCountries(
            manifestUrl: manifest.url,
            countries: countries,
          );
        } on Object catch (error) {
          await ref
              .read(xmltvSourceStoreProvider)
              .recordRefreshError(
                error.toString(),
                kind: XmltvSourceKind.system,
              );
        }
      }
    }
    ref.invalidate(xmltvSourcesProvider);
    ref.invalidate(xmltvSourceConfigProvider);
    ref.invalidate(guidePagedWindowProvider);
  };
});

/// Preference key for [guideTimeOffsetProvider], in whole minutes.
const String guideTimeOffsetMinutesKey = 'iptv_guide_time_offset_minutes';

/// Largest correction the guide time offset accepts in either direction.
const Duration guideTimeOffsetLimit = Duration(hours: 12);

/// User correction for a guide that runs ahead of or behind local time,
/// applied to every XMLTV source through
/// [MutableXmltvCompactEpgRepository.timeOffset] (#2163).
final guideTimeOffsetProvider =
    NotifierProvider<GuideTimeOffsetNotifier, Duration>(
      GuideTimeOffsetNotifier.new,
    );

class GuideTimeOffsetNotifier extends Notifier<Duration> {
  @override
  Duration build() {
    int minutes;
    try {
      minutes =
          ref
              .watch(sharedPreferencesProvider)
              .getInt(guideTimeOffsetMinutesKey) ??
          0;
    } on Object {
      // Shells and tests without preferences get an uncorrected guide rather
      // than an EPG that fails to load.
      minutes = 0;
    }
    final offset = _clamp(Duration(minutes: minutes));
    ref.read(mutableXmltvCompactEpgRepositoryProvider).timeOffset = offset;
    return offset;
  }

  Future<void> set(Duration offset) async {
    final clamped = _clamp(offset);
    ref.read(mutableXmltvCompactEpgRepositoryProvider).timeOffset = clamped;
    state = clamped;
    final prefs = ref.read(sharedPreferencesProvider);
    if (clamped == Duration.zero) {
      await prefs.remove(guideTimeOffsetMinutesKey);
    } else {
      await prefs.setInt(guideTimeOffsetMinutesKey, clamped.inMinutes);
    }
  }

  static Duration _clamp(Duration offset) {
    if (offset > guideTimeOffsetLimit) return guideTimeOffsetLimit;
    if (offset < -guideTimeOffsetLimit) return -guideTimeOffsetLimit;
    return offset;
  }
}

final guideWindowDurationProvider = StateProvider<Duration>(
  (ref) => const Duration(hours: 3),
);

/// "Now," floored to the nearest 30 minutes, so the window doesn't shift on
/// every rebuild — matches the fixed-window UX competitive guides use.
final guideWindowStartProvider = Provider<DateTime>((ref) {
  final now = DateTime.now().toUtc();
  final flooredMinute = now.minute < 30 ? 0 : 30;
  return DateTime.utc(now.year, now.month, now.day, now.hour, flooredMinute);
});

final guideEpgOverridesProvider = FutureProvider<Map<String, String>>((
  ref,
) async {
  return ref.watch(epgChannelMatchOverrideStoreProvider).getOverrides();
});

/// How far ahead one guide page spans.
const Duration guidePageDuration = Duration(hours: 3);

/// How far ahead the initial load covers.
const Duration guideInitialForward = Duration(hours: 6);

/// Hard cap on forward paging.
const Duration guideMaxForward = Duration(hours: 24);

/// How far into the past the timeline reaches (past blocks render dimmed).
const Duration guideBackward = Duration(minutes: 30);

/// Accumulated state for the paged guide window (Live Grid Navigation): a
/// merged [window] spanning `[earliestStart, loadedThrough)`, grown in
/// [guidePageDuration] pages toward the [guideMaxForward] cap as the user
/// scrolls forward.
class GuidePagedWindowState extends Equatable {
  const GuidePagedWindowState({
    required this.earliestStart,
    required this.loadedThrough,
    this.window,
    this.isLoadingForward = false,
    this.forwardLoadFailed = false,
  });

  /// Fixed lower bound of the timeline: now minus [guideBackward], floored
  /// to the nearest 30 minutes so it doesn't shift on rebuilds.
  final DateTime earliestStart;

  /// Forward edge of loaded guide data; grows via `extendForward()`.
  final DateTime loadedThrough;

  /// Merged window across all loaded pages; null until the first page lands.
  final CompactEpgWindow? window;

  final bool isLoadingForward;
  final bool forwardLoadFailed;

  GuidePagedWindowState copyWith({
    DateTime? earliestStart,
    DateTime? loadedThrough,
    CompactEpgWindow? Function()? window,
    bool? isLoadingForward,
    bool? forwardLoadFailed,
  }) {
    return GuidePagedWindowState(
      earliestStart: earliestStart ?? this.earliestStart,
      loadedThrough: loadedThrough ?? this.loadedThrough,
      window: window != null ? window() : this.window,
      isLoadingForward: isLoadingForward ?? this.isLoadingForward,
      forwardLoadFailed: forwardLoadFailed ?? this.forwardLoadFailed,
    );
  }

  @override
  List<Object?> get props => [
    earliestStart,
    loadedThrough,
    window,
    isLoadingForward,
    forwardLoadFailed,
  ];
}

/// Paged guide-window provider backing both guide grids (Live Grid
/// Navigation). The phone grid drives [extendForward] from its scroll-edge
/// listener; the TV grid renders its fixed 3h viewport from the initially
/// loaded pages and never pages.
class GuidePagedWindowNotifier extends Notifier<GuidePagedWindowState> {
  DateTime Function()? _nowOverride;
  var _loadGeneration = 0;
  Future<void>? _inFlight;
  DateTime? _anchorNow;

  DateTime _now() => _nowOverride?.call() ?? DateTime.now().toUtc();
  DateTime _capNow() => _anchorNow ?? _now();

  bool _isActive(int generation) =>
      ref.mounted && generation == _loadGeneration;

  @visibleForTesting
  void debugSetNow(DateTime Function() now) => _nowOverride = now;

  static DateTime _floorToThirtyMinutes(DateTime value) {
    final flooredMinute = value.minute < 30 ? 0 : 30;
    return DateTime.utc(
      value.year,
      value.month,
      value.day,
      value.hour,
      flooredMinute,
    );
  }

  @override
  GuidePagedWindowState build() {
    ref.watch(guideTimeOffsetProvider);
    ref.watch(iptvChannelsProvider.future);
    ref.watch(guideEpgOverridesProvider.future);
    ref.watch(hiddenGroupIdsProvider.future);
    ref.watch(compactEpgRepositoryProvider);
    ref.watch(xmltvSourceConfigProvider.future);
    _reloadWhenFirstGuideArrives();

    final generation = ++_loadGeneration;
    _inFlight = null;
    _anchorNow = null;
    Future.microtask(() => _loadInitialPages(generation));
    final earliest = _floorToThirtyMinutes(_now().subtract(guideBackward));
    return GuidePagedWindowState(
      earliestStart: earliest,
      loadedThrough: earliest,
      isLoadingForward: true,
    );
  }

  /// Startup refreshes run outside the provider graph, so an open guide with
  /// nothing to show has to notice for itself that programmes arrived. A
  /// guide already on screen is left alone to keep its scroll position.
  void _reloadWhenFirstGuideArrives() {
    final revision = ref
        .watch(mutableXmltvCompactEpgRepositoryProvider)
        .revision;
    void onNewGuide() {
      final availability = state.window?.availabilityAt(_now());
      if (availability != CompactEpgAvailability.available)
        ref.invalidateSelf();
    }

    revision.addListener(onNewGuide);
    ref.onDispose(() => revision.removeListener(onNewGuide));
  }

  Future<void> _loadPage({
    required int generation,
    required DateTime windowStart,
    required DateTime windowEnd,
  }) async {
    final channels = await ref.read(iptvChannelsProvider.future);
    if (!_isActive(generation)) return;
    final overrides = await ref.read(guideEpgOverridesProvider.future);
    if (!_isActive(generation)) return;
    final hiddenGroupIds = await ref.read(hiddenGroupIdsProvider.future);
    if (!_isActive(generation)) return;
    final repository = ref.read(compactEpgRepositoryProvider);
    final page = await queryGuideWindowWithOverrides(
      channels: channels,
      overrides: overrides,
      hiddenGroupIds: hiddenGroupIds,
      repository: repository,
      windowStart: windowStart,
      windowEnd: windowEnd,
      now: _now(),
    );
    if (!_isActive(generation)) return;
    state = state.copyWith(
      window: () => mergeGuideWindowPage(state.window, page),
      loadedThrough: windowEnd,
    );
  }

  Future<void> _loadInitialPages(int generation) async {
    // Re-anchor here (not only in build) so tests can inject the clock via
    // [debugSetNow] after reading `.notifier` — that read already runs
    // build(), but this microtask only runs afterwards.
    final anchorNow = _now();
    _anchorNow = anchorNow;
    final earliest = _floorToThirtyMinutes(anchorNow.subtract(guideBackward));
    if (!_isActive(generation)) return;
    state = state.copyWith(earliestStart: earliest, loadedThrough: earliest);

    final target = anchorNow.add(guideInitialForward);
    try {
      while (state.loadedThrough.isBefore(target)) {
        await _loadPage(
          generation: generation,
          windowStart: state.loadedThrough,
          windowEnd: state.loadedThrough.add(guidePageDuration),
        );
        if (!_isActive(generation)) return;
      }
      if (!_isActive(generation)) return;
      state = state.copyWith(isLoadingForward: false);
    } catch (_) {
      if (!_isActive(generation)) return;
      state = state.copyWith(isLoadingForward: false, forwardLoadFailed: true);
    }
  }

  /// Loads the next forward page, unless the [guideMaxForward] cap is
  /// reached or a load is already in flight. No-op while
  /// [GuidePagedWindowState.forwardLoadFailed] is set — the UI must call
  /// [retryForward] explicitly so a flaky source isn't hammered on every
  /// scroll event.
  Future<void> extendForward() {
    if (state.forwardLoadFailed) return Future.value();
    final generation = _loadGeneration;
    return _inFlight ??= _extendForwardOnce().whenComplete(() {
      if (_isActive(generation)) _inFlight = null;
    });
  }

  Future<void> _extendForwardOnce() async {
    final generation = _loadGeneration;
    if (state.isLoadingForward) return;
    final cap = _capNow().add(guideMaxForward);
    if (!state.loadedThrough.isBefore(cap)) return;

    state = state.copyWith(isLoadingForward: true);
    try {
      final pageEnd = state.loadedThrough.add(guidePageDuration);
      await _loadPage(
        generation: generation,
        windowStart: state.loadedThrough,
        windowEnd: pageEnd.isAfter(cap) ? cap : pageEnd,
      );
      if (!_isActive(generation)) return;
      state = state.copyWith(isLoadingForward: false);
    } catch (_) {
      if (!_isActive(generation)) return;
      state = state.copyWith(isLoadingForward: false, forwardLoadFailed: true);
    }
  }

  /// Retries the forward page after a failure (inline retry cell).
  Future<void> retryForward() async {
    if (!state.forwardLoadFailed) return;
    state = state.copyWith(forwardLoadFailed: false);
    await extendForward();
  }
}

final guidePagedWindowProvider =
    NotifierProvider<GuidePagedWindowNotifier, GuidePagedWindowState>(
      GuidePagedWindowNotifier.new,
    );

/// Shared 30s UTC clock for the now-line, progress fills, and "N min left"
/// labels on both guide grids (Live Grid Navigation). Emits the current
/// instant immediately, then every 30 seconds.
final nowTickerProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now().toUtc();
  yield* Stream.periodic(
    const Duration(seconds: 30),
    (_) => DateTime.now().toUtc(),
  );
});

/// Now-playing program titles keyed by playlist [IPTVChannel.id].
///
/// Empty only when the paged guide [GuidePagedWindowState.window] has not
/// landed yet. A later page failure ([GuidePagedWindowState.forwardLoadFailed])
/// must not wipe titles already mapped from the loaded hours.
final browseNowPlayingByChannelIdProvider = Provider<Map<String, String>>((
  ref,
) {
  final window = ref.watch(guidePagedWindowProvider.select((s) => s.window));
  if (window == null) return const {};
  final now = ref.watch(nowTickerProvider).asData?.value;
  if (now == null) return const {};
  return _browseNowPlayingTitles(window: window, now: now);
});

Map<String, String> _browseNowPlayingTitles({
  required CompactEpgWindow window,
  required DateTime now,
}) {
  final titles = <String, String>{};
  for (final entry in window.entries) {
    CompactEpgProgram? airing;
    for (final program in entry.programs) {
      if (epgProgramIsAiring(
        startsAt: program.startsAt,
        endsAt: program.endsAt,
        now: now,
      )) {
        airing = program;
        break;
      }
    }
    final title = airing?.title.trim();
    if (title == null || title.isEmpty) continue;
    titles[entry.channelId] = title;
  }
  return titles;
}

/// Independent of [channelSearchQueryProvider] (the main Live TV screen's
/// search state) — navigating to the guide must not perturb that screen.
final guideSearchQueryProvider = StateProvider<String>((ref) => '');

/// Guide-local category filter, independent of the main browse screen's
/// `channelFiltersProvider.category` — same isolation rule as
/// [guideSearchQueryProvider] (see [applyChannelScope]'s doc comment: search
/// and category are each surface's own concern).
final guideCategoryFilterProvider = StateProvider<String?>((ref) => null);

/// Guide-local country filter (ISO code), set when Home opens the Guide on one
/// of its country rows. Unlike `channelFiltersProvider.country` it is not saved
/// and does not narrow other screens.
final guideCountryFilterProvider = StateProvider<String?>((ref) => null);

/// Guide-local favorites-only toggle.
final guideFavoritesOnlyProvider = StateProvider<bool>((ref) => false);

/// Category labels present across every currently-loaded channel, sorted
/// for a stable chip order. Computed from the full channel list (not the
/// already-filtered one) so a selected chip never disappears because it
/// narrowed itself out of its own source list.
final guideAvailableCategoriesProvider = Provider<List<String>>((ref) {
  final channels = ref.watch(iptvChannelsProvider).value ?? const [];
  final categoriesByKey = <String, String>{};
  for (final channel in channels) {
    for (final category in channelCategoryLabels(channel.group)) {
      categoriesByKey.putIfAbsent(categoryFilterKey(category), () => category);
    }
  }
  return categoriesByKey.values.toList()..sort();
});

/// Reuses [channelSearchIndexProvider]/[AiroChannelSearchIndex] — the same
/// index/algorithm the main channel list uses (CV-006), per this issue's
/// "do not build a second search stack" constraint.
final guideFilteredChannelsProvider = Provider<List<IPTVChannel>>((ref) {
  final index = ref.watch(channelSearchIndexProvider);
  final query = ref.watch(guideSearchQueryProvider);
  final filters = ref.watch(channelFiltersProvider);
  final hiddenGroupIds =
      ref.watch(hiddenGroupIdsProvider).value ?? const <String>{};
  if (index == null) return const [];

  var channels = applyChannelScope(
    channels: index.filterAndSort(query: query),
    filters: filters,
    metadataByChannelId: const {},
  );
  if (hiddenGroupIds.isNotEmpty) {
    channels = channels
        .where((channel) => !hiddenGroupIds.contains(channel.group))
        .toList(growable: false);
  }

  final category = ref.watch(guideCategoryFilterProvider);
  if (category != null) {
    final key = categoryFilterKey(category);
    channels = channels
        .where(
          (channel) => channelCategoryLabels(
            channel.group,
          ).map(categoryFilterKey).contains(key),
        )
        .toList(growable: false);
  }

  final country = ref.watch(guideCountryFilterProvider);
  if (country != null) {
    channels = channels
        .where((channel) => channel.country?.trim().toUpperCase() == country)
        .toList(growable: false);
  }

  if (ref.watch(guideFavoritesOnlyProvider)) {
    final favoriteIds =
        ref.watch(favoriteChannelIdsProvider).value ?? const <String>{};
    channels = channels
        .where((channel) => favoriteIds.contains(channel.id))
        .toList(growable: false);
  }

  return channels;
});
