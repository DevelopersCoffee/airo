import 'dart:convert';

import 'package:core_data/core_data.dart';
import 'package:equatable/equatable.dart';

enum XmltvSourceKind { system, user }

/// A user-configured XMLTV guide source: the URL, optional label, target provider mapping,
/// when it was last successfully refreshed, and the last error (if any) — drives the
/// stale/unavailable UI state per CV-015 slice 2 and #1618.
class XmltvSourceConfig extends Equatable {
  const XmltvSourceConfig({
    required this.url,
    this.id,
    this.label,
    this.providerId,
    this.autoRefreshHours = 24,
    this.kind = XmltvSourceKind.user,
    this.expectedSha256,
    this.lastRefreshedAt,
    this.lastError,
  });

  final String url;
  final String? id;
  final String? label;
  final String? providerId;
  final int autoRefreshHours;
  final XmltvSourceKind kind;
  final String? expectedSha256;
  final DateTime? lastRefreshedAt;
  final String? lastError;

  String get effectiveId => id ?? url;

  XmltvSourceConfig copyWith({
    String? url,
    String? id,
    String? label,
    String? providerId,
    int? autoRefreshHours,
    XmltvSourceKind? kind,
    String? Function()? expectedSha256,
    DateTime? Function()? lastRefreshedAt,
    String? Function()? lastError,
  }) {
    return XmltvSourceConfig(
      url: url ?? this.url,
      id: id ?? this.id,
      label: label ?? this.label,
      providerId: providerId ?? this.providerId,
      autoRefreshHours: autoRefreshHours ?? this.autoRefreshHours,
      kind: kind ?? this.kind,
      expectedSha256: expectedSha256 != null
          ? expectedSha256()
          : this.expectedSha256,
      lastRefreshedAt: lastRefreshedAt != null
          ? lastRefreshedAt()
          : this.lastRefreshedAt,
      lastError: lastError != null ? lastError() : this.lastError,
    );
  }

  factory XmltvSourceConfig.fromJson(Map<String, dynamic> json) {
    return XmltvSourceConfig(
      url: json['url'] as String,
      id: json['id'] as String?,
      label: json['label'] as String?,
      providerId: json['providerId'] as String?,
      autoRefreshHours: (json['autoRefreshHours'] as num?)?.toInt() ?? 24,
      kind: XmltvSourceKind.values.firstWhere(
        (candidate) => candidate.name == json['kind'],
        orElse: () => XmltvSourceKind.user,
      ),
      expectedSha256: json['expectedSha256'] as String?,
      lastRefreshedAt: json['lastRefreshedAt'] != null
          ? DateTime.parse(json['lastRefreshedAt'] as String)
          : null,
      lastError: json['lastError'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    if (id != null) 'id': id,
    if (label != null) 'label': label,
    if (providerId != null) 'providerId': providerId,
    'autoRefreshHours': autoRefreshHours,
    'kind': kind.name,
    if (expectedSha256 != null) 'expectedSha256': expectedSha256,
    if (lastRefreshedAt != null)
      'lastRefreshedAt': lastRefreshedAt!.toIso8601String(),
    if (lastError != null) 'lastError': lastError,
  };

  @override
  List<Object?> get props => [
    url,
    id,
    label,
    providerId,
    autoRefreshHours,
    kind,
    expectedSha256,
    lastRefreshedAt,
    lastError,
  ];
}

/// Persists ordered system/user XMLTV sources and migrates the legacy
/// single-source payload on first read (#1618).
class XmltvSourceStore {
  XmltvSourceStore(this._store);

  static const String _storageKey = 'xmltv_source_config';
  static const String _sourcesStorageKey = 'xmltv_source_configs_v2';

  final KeyValueStore _store;

  Future<void> save(XmltvSourceConfig config) async {
    final sources = await loadAll();
    final targetId = config.effectiveId;
    final retained = [
      for (final source in sources)
        if (source.effectiveId != targetId &&
            !(source.kind == config.kind && source.url == config.url && config.id == null))
          source,
    ];
    await saveAll([...retained, config]);
  }

  Future<void> removeSource(String idOrUrl) async {
    final sources = await loadAll();
    final retained = [
      for (final source in sources)
        if (source.id != idOrUrl && source.url != idOrUrl) source,
    ];
    await saveAll(retained);
  }

  Future<XmltvSourceConfig?> load() async {
    final sources = await loadAll();
    return sources
            .where((source) => source.kind == XmltvSourceKind.user)
            .firstOrNull ??
        sources.firstOrNull;
  }

  Future<List<XmltvSourceConfig>> loadAll() async {
    final encodedSources = await _store.getString(_sourcesStorageKey);
    if (encodedSources != null) {
      final rows = jsonDecode(encodedSources) as List<dynamic>;
      return List.unmodifiable(
        rows.map(
          (row) => XmltvSourceConfig.fromJson(row as Map<String, dynamic>),
        ),
      );
    }
    final json = await _store.getString(_storageKey);
    if (json == null) return const [];
    final migrated = XmltvSourceConfig.fromJson(
      jsonDecode(json) as Map<String, dynamic>,
    );
    await saveAll([migrated]);
    await _store.remove(_storageKey);
    return [migrated];
  }

  Future<void> saveAll(Iterable<XmltvSourceConfig> configs) async {
    final ordered = configs.toList()
      ..sort((left, right) {
        final kind = left.kind.index.compareTo(right.kind.index);
        if (kind != 0) return kind;
        return left.url.compareTo(right.url);
      });
    await _store.setString(
      _sourcesStorageKey,
      jsonEncode([for (final config in ordered) config.toJson()]),
    );
  }

  Future<void> clear() async {
    final retained = [
      for (final source in await loadAll())
        if (source.kind != XmltvSourceKind.user) source,
    ];
    await _store.remove(_storageKey);
    if (retained.isEmpty) {
      await _store.remove(_sourcesStorageKey);
    } else {
      await saveAll(retained);
    }
  }

  Future<void> recordRefreshSuccess(
    DateTime refreshedAt, {
    String? idOrUrl,
    XmltvSourceKind kind = XmltvSourceKind.user,
  }) async {
    final sources = await loadAll();
    final current = idOrUrl != null
        ? (sources.where((s) => s.id == idOrUrl || s.url == idOrUrl).firstOrNull ??
            sources.where((s) => s.kind == kind).firstOrNull)
        : sources.where((s) => s.kind == kind).firstOrNull;
    if (current == null) return;
    await save(
      current.copyWith(
        lastRefreshedAt: () => refreshedAt,
        lastError: () => null,
      ),
    );
  }

  Future<void> recordRefreshError(
    String error, {
    String? idOrUrl,
    XmltvSourceKind kind = XmltvSourceKind.user,
  }) async {
    final sources = await loadAll();
    final current = idOrUrl != null
        ? (sources.where((s) => s.id == idOrUrl || s.url == idOrUrl).firstOrNull ??
            sources.where((s) => s.kind == kind).firstOrNull)
        : sources.where((s) => s.kind == kind).firstOrNull;
    if (current == null) return;
    await save(current.copyWith(lastError: () => error));
  }
}
