import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:platform_channels/platform_channels.dart';

import 'iptv_providers.dart' show sharedPreferencesProvider;

const channelFilterSearchStorageKey = 'iptv_filter_search';
const channelFilterCategoryStorageKey = 'iptv_filter_category';
const channelFilterCountryStorageKey = 'iptv_filter_country';
const channelFilterLanguageStorageKey = 'iptv_filter_language';
const channelCountryPromptCompletedStorageKey = 'iptv_country_prompt_completed';
const recentFilterCategoriesStorageKey = 'iptv_filter_recent_categories';
const recentFilterCountriesStorageKey = 'iptv_filter_recent_countries';
const recentFilterLanguagesStorageKey = 'iptv_filter_recent_languages';

/// Which [TvLongListPicker] a recently-picked value belongs to.
enum ChannelFilterDimension { category, country, language }

/// Metadata eligible for display in the responsive channel browser.
///
/// Country and language stay nullable because an [IPTVChannel]'s model
/// defaults cannot prove that a playlist supplied either value. Callers may
/// populate them only from a verified playlist field or enrichment match.
class ChannelBrowseMetadata extends Equatable {
  const ChannelBrowseMetadata({this.country, this.language});

  final String? country;
  final String? language;

  @override
  List<Object?> get props => [country, language];
}

class ChannelFilters extends Equatable {
  const ChannelFilters({
    this.search = '',
    this.category,
    this.country,
    this.language,
  });

  final String search;
  final String? category;
  final String? country;
  final String? language;

  bool get isActive =>
      search.isNotEmpty ||
      category != null ||
      country != null ||
      language != null;

  ChannelFilters copyWith({
    String? search,
    String? category,
    String? country,
    String? language,
    bool clearCategory = false,
    bool clearCountry = false,
    bool clearLanguage = false,
  }) {
    return ChannelFilters(
      search: search ?? this.search,
      category: clearCategory ? null : category ?? this.category,
      country: clearCountry ? null : country ?? this.country,
      language: clearLanguage ? null : language ?? this.language,
    );
  }

  Map<String, String> toJson() => {
    'search': search,
    'category': ?category,
    'country': ?country,
    'language': ?language,
  };

  factory ChannelFilters.fromJson(Map<String, Object?> json) {
    return ChannelFilters(
      search: json['search'] as String? ?? '',
      category: json['category'] as String?,
      country: json['country'] as String?,
      language: json['language'] as String?,
    );
  }

  @override
  List<Object?> get props => [search, category, country, language];
}

class ChannelFiltersNotifier extends StateNotifier<ChannelFilters> {
  ChannelFiltersNotifier(this._ref) : super(const ChannelFilters()) {
    unawaited(_load());
  }

  final Ref _ref;

  void setSearch(String value) {
    _update(state.copyWith(search: value.trim()));
  }

  void setCategory(String? value) {
    _update(state.copyWith(category: value, clearCategory: value == null));
  }

  void setCountry(String? value) {
    _update(
      state.copyWith(
        country: value,
        clearCountry: value == null,
        // A language is meaningful only within its country. Reset it whenever
        // the parent country changes so a stale selection cannot leave the
        // user with an empty browse list.
        clearLanguage: value != state.country,
      ),
    );
  }

  void setLanguage(String? value) {
    _update(state.copyWith(language: value, clearLanguage: value == null));
  }

  void clear() => _update(const ChannelFilters());

  void restore(ChannelFilters filters) => _update(filters);

  void _update(ChannelFilters next) {
    state = next;
    unawaited(_save(next));
  }

  Future<void> _load() async {
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      state = ChannelFilters(
        search: prefs.getString(channelFilterSearchStorageKey) ?? '',
        category: prefs.getString(channelFilterCategoryStorageKey),
        country: prefs.getString(channelFilterCountryStorageKey),
        language: prefs.getString(channelFilterLanguageStorageKey),
      );
    } catch (_) {
      // Preference failures leave the browser usable with empty filters.
    }
  }

  Future<void> _save(ChannelFilters filters) async {
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      await Future.wait([
        prefs.setString(channelFilterSearchStorageKey, filters.search),
        _setOptional(
          key: channelFilterCategoryStorageKey,
          value: filters.category,
        ),
        _setOptional(
          key: channelFilterCountryStorageKey,
          value: filters.country,
        ),
        _setOptional(
          key: channelFilterLanguageStorageKey,
          value: filters.language,
        ),
      ]);
    } catch (_) {
      // Preference failures must not prevent local browsing.
    }
  }

  Future<bool> _setOptional({required String key, required String? value}) {
    final prefs = _ref.read(sharedPreferencesProvider);
    return value == null ? prefs.remove(key) : prefs.setString(key, value);
  }
}

final channelFiltersProvider =
    StateNotifierProvider<ChannelFiltersNotifier, ChannelFilters>(
      (ref) => ChannelFiltersNotifier(ref),
    );

const _maxRecentFilterValues = 5;

/// Most-recently-picked values per [TvLongListPicker] dimension, most recent
/// first. Feeds the picker's "Recent" jump-rail group (issues/03).
class RecentFilterValues extends Equatable {
  const RecentFilterValues({
    this.categories = const [],
    this.countries = const [],
    this.languages = const [],
  });

  final List<String> categories;
  final List<String> countries;
  final List<String> languages;

  List<String> forDimension(ChannelFilterDimension dimension) =>
      switch (dimension) {
        ChannelFilterDimension.category => categories,
        ChannelFilterDimension.country => countries,
        ChannelFilterDimension.language => languages,
      };

  RecentFilterValues _withDimension(
    ChannelFilterDimension dimension,
    List<String> values,
  ) {
    return RecentFilterValues(
      categories: dimension == ChannelFilterDimension.category
          ? values
          : categories,
      countries: dimension == ChannelFilterDimension.country
          ? values
          : countries,
      languages: dimension == ChannelFilterDimension.language
          ? values
          : languages,
    );
  }

  @override
  List<Object?> get props => [categories, countries, languages];
}

class RecentFilterValuesNotifier extends StateNotifier<RecentFilterValues> {
  RecentFilterValuesNotifier(this._ref) : super(const RecentFilterValues()) {
    unawaited(_load());
  }

  final Ref _ref;

  /// Moves [value] to the front of [dimension]'s recent list, capped at
  /// [_maxRecentFilterValues]. Called whenever a picker selection is applied.
  void record(ChannelFilterDimension dimension, String value) {
    final updated = [
      value,
      ...state.forDimension(dimension).where((existing) => existing != value),
    ].take(_maxRecentFilterValues).toList(growable: false);
    state = state._withDimension(dimension, updated);
    unawaited(_save(dimension, updated));
  }

  Future<void> _load() async {
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      state = RecentFilterValues(
        categories:
            prefs.getStringList(recentFilterCategoriesStorageKey) ?? const [],
        countries:
            prefs.getStringList(recentFilterCountriesStorageKey) ?? const [],
        languages:
            prefs.getStringList(recentFilterLanguagesStorageKey) ?? const [],
      );
    } catch (_) {
      // Preference failures leave pickers usable without a Recent group.
    }
  }

  Future<void> _save(ChannelFilterDimension dimension, List<String> values) {
    final key = switch (dimension) {
      ChannelFilterDimension.category => recentFilterCategoriesStorageKey,
      ChannelFilterDimension.country => recentFilterCountriesStorageKey,
      ChannelFilterDimension.language => recentFilterLanguagesStorageKey,
    };
    try {
      return _ref.read(sharedPreferencesProvider).setStringList(key, values);
    } catch (_) {
      // Preference failures must not prevent local browsing.
      return Future<void>.value();
    }
  }
}

final recentFilterValuesProvider =
    StateNotifierProvider<RecentFilterValuesNotifier, RecentFilterValues>(
      (ref) => RecentFilterValuesNotifier(ref),
    );

class ChannelCountryPromptNotifier extends StateNotifier<AsyncValue<bool>> {
  ChannelCountryPromptNotifier(this._ref) : super(const AsyncValue.loading()) {
    unawaited(_load());
  }

  final Ref _ref;

  Future<void> markCompleted() async {
    state = const AsyncValue.data(true);
    try {
      await _ref
          .read(sharedPreferencesProvider)
          .setBool(channelCountryPromptCompletedStorageKey, true);
    } catch (_) {
      // Preference failures must not block the TV browser.
    }
  }

  Future<void> _load() async {
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      final hasSavedCountry = _isPresent(
        prefs.getString(channelFilterCountryStorageKey),
      );
      state = AsyncValue.data(
        prefs.getBool(channelCountryPromptCompletedStorageKey) == true ||
            hasSavedCountry,
      );
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }
}

final channelCountryPromptProvider =
    StateNotifierProvider<ChannelCountryPromptNotifier, AsyncValue<bool>>(
      (ref) => ChannelCountryPromptNotifier(ref),
    );

enum ChannelSortColumn { name, category, country, language, type }

class ChannelSort extends Equatable {
  const ChannelSort({
    this.column = ChannelSortColumn.name,
    this.ascending = true,
  });

  final ChannelSortColumn column;
  final bool ascending;

  ChannelSort toggle(ChannelSortColumn nextColumn) {
    if (nextColumn != column) {
      return ChannelSort(column: nextColumn);
    }
    return ChannelSort(column: column, ascending: !ascending);
  }

  @override
  List<Object?> get props => [column, ascending];
}

final channelSortProvider = StateProvider<ChannelSort>(
  (ref) => const ChannelSort(),
);

/// Phone-width channel browser layout. Tablet/TV widths always get the
/// dynamic tile grid regardless of this value -- there's no cramped single
/// column to choose an alternative to there.
enum ChannelViewMode { list, grid }

const channelViewModeStorageKey = 'iptv_channel_view_mode';

/// Phone-width tile grid density. List mode ignores this; tablet/TV keep
/// their width-derived column count.
enum ChannelGridDensity {
  comfortable(2),
  standard(3),
  compact(4),
  dense(5);

  const ChannelGridDensity(this.columns);
  final int columns;

  String get settingsLabel => switch (this) {
    ChannelGridDensity.comfortable => '2 columns · larger',
    ChannelGridDensity.standard => '3 columns · standard',
    ChannelGridDensity.compact => '4 columns · compact',
    ChannelGridDensity.dense => '5 columns · dense',
  };
}

const channelGridDensityStorageKey = 'iptv_channel_grid_density';

/// Homepage Fav chip. Session-only so a cold start always shows the full
/// library rather than an empty favorites list.
final phoneLibraryFavoritesOnlyProvider = StateProvider<bool>((ref) => false);

class ChannelViewModeNotifier extends StateNotifier<ChannelViewMode> {
  ChannelViewModeNotifier(this._ref) : super(ChannelViewMode.list) {
    _load();
  }

  final Ref _ref;

  void setMode(ChannelViewMode mode) {
    if (mode == state) return;
    state = mode;
    unawaited(_save(mode));
  }

  Future<void> _save(ChannelViewMode mode) async {
    try {
      await _ref
          .read(sharedPreferencesProvider)
          .setString(channelViewModeStorageKey, mode.name);
    } catch (_) {
      // Keep the in-memory choice when local persistence is unavailable.
    }
  }

  void _load() {
    try {
      final stored = _ref
          .read(sharedPreferencesProvider)
          .getString(channelViewModeStorageKey);
      for (final mode in ChannelViewMode.values) {
        if (mode.name == stored) {
          state = mode;
          break;
        }
      }
    } catch (_) {
      // Defaults keep the browser usable when preferences are unavailable.
    }
  }
}

final channelViewModeProvider =
    StateNotifierProvider<ChannelViewModeNotifier, ChannelViewMode>(
      (ref) => ChannelViewModeNotifier(ref),
    );

class ChannelGridDensityNotifier extends StateNotifier<ChannelGridDensity> {
  ChannelGridDensityNotifier(this._ref) : super(ChannelGridDensity.standard) {
    _load();
  }

  final Ref _ref;

  void setDensity(ChannelGridDensity density) {
    if (density == state) return;
    state = density;
    unawaited(_save(density));
  }

  Future<void> _save(ChannelGridDensity density) async {
    try {
      await _ref
          .read(sharedPreferencesProvider)
          .setString(channelGridDensityStorageKey, density.name);
    } catch (_) {
      // Keep the in-memory choice when local persistence is unavailable.
    }
  }

  void _load() {
    try {
      final stored = _ref
          .read(sharedPreferencesProvider)
          .getString(channelGridDensityStorageKey);
      for (final density in ChannelGridDensity.values) {
        if (density.name == stored) {
          state = density;
          break;
        }
      }
    } catch (_) {
      // Defaults keep the browser usable when preferences are unavailable.
    }
  }
}

final channelGridDensityProvider =
    StateNotifierProvider<ChannelGridDensityNotifier, ChannelGridDensity>(
      (ref) => ChannelGridDensityNotifier(ref),
    );

class ChannelFilterDimensions {
  const ChannelFilterDimensions({
    required this.categories,
    required this.countries,
    required this.languages,
  });

  final Set<String> categories;
  final Set<String> countries;
  final Set<String> languages;
}

class ChannelBrowserSnapshot {
  const ChannelBrowserSnapshot({
    required this.dimensions,
    required this.visibleChannels,
  });

  final ChannelFilterDimensions dimensions;
  final List<IPTVChannel> visibleChannels;
}

/// One-entry cache for the channel browser's expensive derived state.
///
/// The IPTV catalogue is large enough that filtering/sorting thousands of rows
/// on every playback-state rebuild is visible on phones. The shell owns this
/// cache for its widget lifetime and invalidates it only when the channel list,
/// enrichment map, filter state, or sort state actually changes.
class ChannelBrowserSnapshotCache {
  Iterable<IPTVChannel>? _channels;
  Map<String, ChannelBrowseMetadata>? _metadataByChannelId;
  ChannelFilters? _filters;
  ChannelSort? _sort;
  List<String>? _favoriteIds;
  Set<String>? _notForMeIds;
  bool _favoritesOnly = false;
  ChannelBrowserSnapshot? _snapshot;

  ChannelBrowserSnapshot resolve({
    required Iterable<IPTVChannel> channels,
    required Map<String, ChannelBrowseMetadata> metadataByChannelId,
    required ChannelFilters filters,
    required ChannelSort sort,
    required List<String> favoriteIds,
    required Set<String> notForMeIds,
    bool favoritesOnly = false,
  }) {
    final previous = _snapshot;
    if (previous != null &&
        identical(_channels, channels) &&
        identical(_metadataByChannelId, metadataByChannelId) &&
        _filters == filters &&
        _sort == sort &&
        identical(_favoriteIds, favoriteIds) &&
        identical(_notForMeIds, notForMeIds) &&
        _favoritesOnly == favoritesOnly) {
      return previous;
    }

    final dimensions = channelFilterDimensions(
      channels: channels,
      metadataByChannelId: metadataByChannelId,
      country: filters.country,
    );
    final sorted = sortChannels(
      channels: applyChannelFilters(
        channels: channels,
        filters: filters,
        metadataByChannelId: metadataByChannelId,
      ),
      metadataByChannelId: metadataByChannelId,
      sort: sort,
    );
    final favoriteIdSet = favoriteIds.toSet();
    var visibleChannels = _partitionByPreference(
      sorted,
      favoriteIds: favoriteIdSet, // O(1) membership for the partition below
      notForMeIds: notForMeIds,
    );
    if (favoritesOnly) {
      visibleChannels = [
        for (final channel in visibleChannels)
          if (favoriteIdSet.contains(channel.id)) channel,
      ];
    }
    final next = ChannelBrowserSnapshot(
      dimensions: dimensions,
      visibleChannels: visibleChannels,
    );

    _channels = channels;
    _metadataByChannelId = metadataByChannelId;
    _filters = filters;
    _sort = sort;
    _favoriteIds = favoriteIds;
    _notForMeIds = notForMeIds;
    _favoritesOnly = favoritesOnly;
    _snapshot = next;
    return next;
  }

  void clear() {
    _channels = null;
    _metadataByChannelId = null;
    _filters = null;
    _sort = null;
    _favoriteIds = null;
    _notForMeIds = null;
    _favoritesOnly = false;
    _snapshot = null;
  }
}

/// Stable three-way partition: favorites first, normal middle, not-for-me
/// last — internal order within each group is whatever [sorted] already
/// has (the active sort column), untouched.
List<IPTVChannel> _partitionByPreference(
  List<IPTVChannel> sorted, {
  required Set<String> favoriteIds,
  required Set<String> notForMeIds,
}) {
  final favorites = <IPTVChannel>[];
  final normal = <IPTVChannel>[];
  final notForMe = <IPTVChannel>[];
  for (final channel in sorted) {
    if (favoriteIds.contains(channel.id)) {
      favorites.add(channel);
    } else if (notForMeIds.contains(channel.id)) {
      notForMe.add(channel);
    } else {
      normal.add(channel);
    }
  }
  return [...favorites, ...normal, ...notForMe];
}

ChannelFilterDimensions channelFilterDimensions({
  required Iterable<IPTVChannel> channels,
  required Map<String, ChannelBrowseMetadata> metadataByChannelId,
  String? country,
}) {
  final categoriesByKey = <String, String>{};
  final countries = <String>{};
  final languages = <String>{};
  // Few distinct groups, many channels: split each group label once.
  final seenGroups = <String>{};
  for (final channel in channels) {
    if (seenGroups.add(channel.group)) {
      for (final category in channelCategoryLabels(channel.group)) {
        categoriesByKey.putIfAbsent(
          categoryFilterKey(category),
          () => category,
        );
      }
    }
    final metadata = metadataByChannelId[channel.id];
    final channelCountry = effectiveChannelCountry(channel, metadata);
    if (_isPresent(channelCountry)) countries.add(channelCountry!);
    if (country == null || country == channelCountry) {
      languages.addAll(effectiveChannelLanguages(channel, metadata));
    }
  }
  return ChannelFilterDimensions(
    categories: Set.unmodifiable(categoriesByKey.values.toSet()),
    countries: Set.unmodifiable(countries),
    languages: Set.unmodifiable(languages),
  );
}

List<IPTVChannel> applyChannelFilters({
  required Iterable<IPTVChannel> channels,
  required ChannelFilters filters,
  required Map<String, ChannelBrowseMetadata> metadataByChannelId,
}) {
  final query = filters.search.toLowerCase();
  final category = filters.category;
  final categoryKey = category == null ? null : categoryFilterKey(category);
  final groupMatches = <String, bool>{};
  bool matchesCategory(String group) =>
      categoryKey == null ||
      groupMatches.putIfAbsent(
        group,
        () => channelCategoryLabels(
          group,
        ).map(categoryFilterKey).contains(categoryKey),
      );
  return applyChannelScope(
        channels: channels,
        filters: filters,
        metadataByChannelId: metadataByChannelId,
      )
      .where((channel) {
        final matchesQuery =
            query.isEmpty ||
            channel.name.toLowerCase().contains(query) ||
            channel.group.toLowerCase().contains(query);
        return matchesQuery && matchesCategory(channel.group);
      })
      .toList(growable: false);
}

/// Applies the global discovery scope shared by browse and Guide. Search and
/// category are intentionally left to each surface: Guide has its own search
/// field and hidden-group rules, while country/language must remain global.
List<IPTVChannel> applyChannelScope({
  required Iterable<IPTVChannel> channels,
  required ChannelFilters filters,
  required Map<String, ChannelBrowseMetadata> metadataByChannelId,
}) {
  return channels
      .where((channel) {
        final metadata = metadataByChannelId[channel.id];
        return (filters.country == null ||
                effectiveChannelCountry(channel, metadata) ==
                    filters.country) &&
            (filters.language == null ||
                effectiveChannelLanguages(
                  channel,
                  metadata,
                ).contains(filters.language));
      })
      .toList(growable: false);
}

/// Returns verified enrichment when available, then the playlist value. The
/// latter makes user-supplied M3U values useful while enrichment is loading or
/// unavailable offline.
String? effectiveChannelCountry(
  IPTVChannel channel,
  ChannelBrowseMetadata? metadata,
) {
  return _isPresent(metadata?.country) ? metadata!.country : channel.country;
}

/// The enrichment API currently supplies one preferred language. A playlist
/// can supply several; retain all of those when no verified preference exists.
List<String> effectiveChannelLanguages(
  IPTVChannel channel,
  ChannelBrowseMetadata? metadata,
) {
  if (_isPresent(metadata?.language)) return [metadata!.language!];
  return channel.languages.where(_isPresent).toList(growable: false);
}

String countryDisplayLabel(
  String? value, {
  Map<String, String> taxonomyNames = const {},
  Map<String, String> taxonomyFlags = const {},
}) {
  if (!_isPresent(value)) return 'Country';
  final code = value!.trim().toUpperCase();
  final name = taxonomyNames[code] ?? _countryNames[code];
  if (name == null) return value;
  return '${taxonomyFlags[code] ?? _countryFlag(code)} $name';
}

String languageDisplayLabel(
  String? value, {
  Map<String, String> taxonomyNames = const {},
}) {
  if (!_isPresent(value)) return 'Language';
  final code = value!.trim().toLowerCase();
  return taxonomyNames[code] ?? _languageNames[code] ?? value;
}

/// A normalized category key for picker deduplication and category filtering.
/// Keep the playlist's original group intact; this only treats case and runs
/// of whitespace as presentation-equivalent.
String categoryFilterKey(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

String? categoryDisplayLabel(String value) {
  final display = channelCategoryLabels(value).join(', ');
  return display.isEmpty ? null : display;
}

List<String> channelCategoryLabels(String value) {
  final seen = <String>{};
  final labels = <String>[];
  for (final token in value.split(RegExp(r'[;,]'))) {
    final display = token.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (display.isEmpty) continue;
    final key = categoryFilterKey(display);
    if (seen.add(key)) labels.add(display);
  }
  return labels;
}

List<IPTVChannel> sortChannels({
  required Iterable<IPTVChannel> channels,
  required Map<String, ChannelBrowseMetadata> metadataByChannelId,
  required ChannelSort sort,
}) {
  // Build each sort key once rather than on every comparison.
  final keyed = [
    for (final channel in channels)
      (
        channel,
        _sortValue(
          channel,
          metadataByChannelId[channel.id],
          sort.column,
        )?.toLowerCase(),
      ),
  ];
  keyed.sort((left, right) {
    final result = _compareNullable(left.$2, right.$2);
    return sort.ascending ? result : -result;
  });
  return [for (final (channel, _) in keyed) channel];
}

String? _sortValue(
  IPTVChannel channel,
  ChannelBrowseMetadata? metadata,
  ChannelSortColumn column,
) {
  return switch (column) {
    ChannelSortColumn.name => channel.name,
    ChannelSortColumn.category => channel.group,
    ChannelSortColumn.country => effectiveChannelCountry(channel, metadata),
    ChannelSortColumn.language =>
      effectiveChannelLanguages(channel, metadata).isEmpty
          ? null
          : effectiveChannelLanguages(channel, metadata).first,
    ChannelSortColumn.type => channel.isAudioOnly ? 'audio' : 'live',
  };
}

int _compareNullable(String? left, String? right) {
  final leftPresent = _isPresent(left);
  final rightPresent = _isPresent(right);
  if (!leftPresent && !rightPresent) return 0;
  if (!leftPresent) return 1;
  if (!rightPresent) return -1;
  return left!.compareTo(right!);
}

bool _isPresent(String? value) => value != null && value.isNotEmpty;

String _countryFlag(String countryCode) {
  if (countryCode.length != 2) return '';
  final first = countryCode.codeUnitAt(0);
  final second = countryCode.codeUnitAt(1);
  if (first < 65 || first > 90 || second < 65 || second > 90) return '';
  return String.fromCharCodes([first + 127397, second + 127397]);
}

const _countryNames = <String, String>{
  'AD': 'Andorra',
  'AE': 'United Arab Emirates',
  'AF': 'Afghanistan',
  'AG': 'Antigua and Barbuda',
  'AI': 'Anguilla',
  'AL': 'Albania',
  'AM': 'Armenia',
  'AO': 'Angola',
  'AQ': 'Antarctica',
  'AR': 'Argentina',
  'AS': 'American Samoa',
  'AT': 'Austria',
  'AU': 'Australia',
  'AW': 'Aruba',
  'AX': 'Åland Islands',
  'AZ': 'Azerbaijan',
  'BA': 'Bosnia and Herzegovina',
  'BB': 'Barbados',
  'BD': 'Bangladesh',
  'BE': 'Belgium',
  'BF': 'Burkina Faso',
  'BG': 'Bulgaria',
  'BH': 'Bahrain',
  'BI': 'Burundi',
  'BJ': 'Benin',
  'BL': 'Saint Barthélemy',
  'BM': 'Bermuda',
  'BN': 'Brunei',
  'BO': 'Bolivia',
  'BQ': 'Caribbean Netherlands',
  'BR': 'Brazil',
  'BS': 'Bahamas',
  'BT': 'Bhutan',
  'BV': 'Bouvet Island',
  'BW': 'Botswana',
  'BY': 'Belarus',
  'BZ': 'Belize',
  'CA': 'Canada',
  'CC': 'Cocos Islands',
  'CD': 'Democratic Republic of the Congo',
  'CF': 'Central African Republic',
  'CG': 'Republic of the Congo',
  'CH': 'Switzerland',
  'CI': "Côte d'Ivoire",
  'CK': 'Cook Islands',
  'CL': 'Chile',
  'CM': 'Cameroon',
  'CN': 'China',
  'CO': 'Colombia',
  'CR': 'Costa Rica',
  'CU': 'Cuba',
  'CV': 'Cape Verde',
  'CW': 'Curaçao',
  'CX': 'Christmas Island',
  'CY': 'Cyprus',
  'CZ': 'Czechia',
  'DE': 'Germany',
  'DJ': 'Djibouti',
  'DK': 'Denmark',
  'DM': 'Dominica',
  'DO': 'Dominican Republic',
  'DZ': 'Algeria',
  'EC': 'Ecuador',
  'EE': 'Estonia',
  'EG': 'Egypt',
  'EH': 'Western Sahara',
  'ER': 'Eritrea',
  'ES': 'Spain',
  'ET': 'Ethiopia',
  'FI': 'Finland',
  'FJ': 'Fiji',
  'FK': 'Falkland Islands',
  'FM': 'Micronesia',
  'FO': 'Faroe Islands',
  'FR': 'France',
  'GA': 'Gabon',
  'GB': 'United Kingdom',
  'GD': 'Grenada',
  'GE': 'Georgia',
  'GF': 'French Guiana',
  'GG': 'Guernsey',
  'GH': 'Ghana',
  'GI': 'Gibraltar',
  'GL': 'Greenland',
  'GM': 'Gambia',
  'GN': 'Guinea',
  'GR': 'Greece',
  'GP': 'Guadeloupe',
  'GQ': 'Equatorial Guinea',
  'GS': 'South Georgia and the South Sandwich Islands',
  'GT': 'Guatemala',
  'GU': 'Guam',
  'GW': 'Guinea-Bissau',
  'GY': 'Guyana',
  'HK': 'Hong Kong',
  'HM': 'Heard Island and McDonald Islands',
  'HN': 'Honduras',
  'HR': 'Croatia',
  'HT': 'Haiti',
  'HU': 'Hungary',
  'ID': 'Indonesia',
  'IE': 'Ireland',
  'IL': 'Israel',
  'IM': 'Isle of Man',
  'IN': 'India',
  'IO': 'British Indian Ocean Territory',
  'IQ': 'Iraq',
  'IR': 'Iran',
  'IS': 'Iceland',
  'IT': 'Italy',
  'JE': 'Jersey',
  'JM': 'Jamaica',
  'JO': 'Jordan',
  'JP': 'Japan',
  'KE': 'Kenya',
  'KG': 'Kyrgyzstan',
  'KH': 'Cambodia',
  'KI': 'Kiribati',
  'KM': 'Comoros',
  'KN': 'Saint Kitts and Nevis',
  'KP': 'North Korea',
  'KR': 'South Korea',
  'KW': 'Kuwait',
  'KY': 'Cayman Islands',
  'KZ': 'Kazakhstan',
  'LA': 'Laos',
  'LB': 'Lebanon',
  'LC': 'Saint Lucia',
  'LI': 'Liechtenstein',
  'LK': 'Sri Lanka',
  'LR': 'Liberia',
  'LS': 'Lesotho',
  'LT': 'Lithuania',
  'LU': 'Luxembourg',
  'LV': 'Latvia',
  'LY': 'Libya',
  'MA': 'Morocco',
  'MC': 'Monaco',
  'MD': 'Moldova',
  'ME': 'Montenegro',
  'MF': 'Saint Martin',
  'MG': 'Madagascar',
  'MH': 'Marshall Islands',
  'MK': 'North Macedonia',
  'ML': 'Mali',
  'MM': 'Myanmar',
  'MN': 'Mongolia',
  'MO': 'Macao',
  'MP': 'Northern Mariana Islands',
  'MQ': 'Martinique',
  'MR': 'Mauritania',
  'MS': 'Montserrat',
  'MT': 'Malta',
  'MU': 'Mauritius',
  'MV': 'Maldives',
  'MW': 'Malawi',
  'MX': 'Mexico',
  'MY': 'Malaysia',
  'MZ': 'Mozambique',
  'NA': 'Namibia',
  'NC': 'New Caledonia',
  'NE': 'Niger',
  'NF': 'Norfolk Island',
  'NG': 'Nigeria',
  'NI': 'Nicaragua',
  'NL': 'Netherlands',
  'NO': 'Norway',
  'NP': 'Nepal',
  'NR': 'Nauru',
  'NU': 'Niue',
  'NZ': 'New Zealand',
  'OM': 'Oman',
  'PA': 'Panama',
  'PE': 'Peru',
  'PF': 'French Polynesia',
  'PG': 'Papua New Guinea',
  'PH': 'Philippines',
  'PK': 'Pakistan',
  'PL': 'Poland',
  'PM': 'Saint Pierre and Miquelon',
  'PN': 'Pitcairn Islands',
  'PR': 'Puerto Rico',
  'PS': 'Palestine',
  'PT': 'Portugal',
  'PW': 'Palau',
  'PY': 'Paraguay',
  'QA': 'Qatar',
  'RE': 'Réunion',
  'RO': 'Romania',
  'RS': 'Serbia',
  'RU': 'Russia',
  'RW': 'Rwanda',
  'SA': 'Saudi Arabia',
  'SB': 'Solomon Islands',
  'SC': 'Seychelles',
  'SD': 'Sudan',
  'SE': 'Sweden',
  'SG': 'Singapore',
  'SH': 'Saint Helena',
  'SI': 'Slovenia',
  'SJ': 'Svalbard and Jan Mayen',
  'SK': 'Slovakia',
  'SL': 'Sierra Leone',
  'SM': 'San Marino',
  'SN': 'Senegal',
  'SO': 'Somalia',
  'SR': 'Suriname',
  'SS': 'South Sudan',
  'ST': 'São Tomé and Príncipe',
  'SV': 'El Salvador',
  'SX': 'Sint Maarten',
  'SY': 'Syria',
  'SZ': 'Eswatini',
  'TC': 'Turks and Caicos Islands',
  'TD': 'Chad',
  'TF': 'French Southern Territories',
  'TG': 'Togo',
  'TH': 'Thailand',
  'TJ': 'Tajikistan',
  'TK': 'Tokelau',
  'TL': 'Timor-Leste',
  'TM': 'Turkmenistan',
  'TN': 'Tunisia',
  'TO': 'Tonga',
  'TR': 'Turkey',
  'TT': 'Trinidad and Tobago',
  'TV': 'Tuvalu',
  'TW': 'Taiwan',
  'TZ': 'Tanzania',
  'UA': 'Ukraine',
  'UG': 'Uganda',
  'UM': 'United States Minor Outlying Islands',
  'US': 'United States',
  'UY': 'Uruguay',
  'UZ': 'Uzbekistan',
  'VA': 'Vatican City',
  'VC': 'Saint Vincent and the Grenadines',
  'VE': 'Venezuela',
  'VG': 'British Virgin Islands',
  'VI': 'U.S. Virgin Islands',
  'VN': 'Vietnam',
  'VU': 'Vanuatu',
  'WF': 'Wallis and Futuna',
  'WS': 'Samoa',
  'XK': 'Kosovo',
  'YE': 'Yemen',
  'YT': 'Mayotte',
  'ZA': 'South Africa',
  'ZM': 'Zambia',
  'ZW': 'Zimbabwe',
};

const _languageNames = <String, String>{
  'ar': 'Arabic',
  'de': 'German',
  'en': 'English',
  'eng': 'English',
  'es': 'Spanish',
  'fr': 'French',
  'hi': 'Hindi',
  'hin': 'Hindi',
  'id': 'Indonesian',
  'it': 'Italian',
  'ita': 'Italian',
  'ja': 'Japanese',
  'nl': 'Dutch',
  'pl': 'Polish',
  'pt': 'Portuguese',
  'ru': 'Russian',
  'tr': 'Turkish',
  'uk': 'Ukrainian',
  'vi': 'Vietnamese',
};
