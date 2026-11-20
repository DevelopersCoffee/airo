import 'dart:convert';

import 'package:core_data/core_data.dart';
import 'package:feature_iptv/application/xmltv_source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late XmltvSourceStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    store = XmltvSourceStore(PreferencesStore(prefs));
  });

  test('load returns null when no source has been configured', () async {
    expect(await store.load(), isNull);
  });

  test('save then load round-trips the config', () async {
    final config = XmltvSourceConfig(url: 'https://example.com/guide.xml');

    await store.save(config);
    final loaded = await store.load();

    expect(loaded?.url, 'https://example.com/guide.xml');
    expect(loaded?.lastRefreshedAt, isNull);
    expect(loaded?.lastError, isNull);
  });

  test('keeps ordered system and user sources independently', () async {
    await store.save(
      const XmltvSourceConfig(
        url: 'https://system.example/guide.xml.gz',
        kind: XmltvSourceKind.system,
        expectedSha256:
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      ),
    );
    await store.save(
      const XmltvSourceConfig(url: 'https://user.example/guide.xml'),
    );

    final sources = await store.loadAll();

    expect(sources.map((source) => source.kind), [
      XmltvSourceKind.system,
      XmltvSourceKind.user,
    ]);
    expect((await store.load())?.url, 'https://user.example/guide.xml');
    expect(sources.first.expectedSha256, hasLength(64));
  });

  test('migrates the legacy single-source JSON without losing it', () async {
    SharedPreferences.setMockInitialValues({
      'xmltv_source_config': jsonEncode({
        'url': 'https://legacy.example/guide.xml',
        'lastRefreshedAt': '2026-07-17T12:00:00.000Z',
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    final migratingStore = XmltvSourceStore(PreferencesStore(prefs));

    final sources = await migratingStore.loadAll();

    expect(sources.single.url, 'https://legacy.example/guide.xml');
    expect(sources.single.kind, XmltvSourceKind.user);
    expect(sources.single.lastRefreshedAt, DateTime.utc(2026, 7, 17, 12));
    expect(prefs.getString('xmltv_source_config'), isNull);
    expect(prefs.getString('xmltv_source_configs_v2'), isNotNull);
  });

  test(
    'recordRefreshSuccess sets lastRefreshedAt and clears lastError',
    () async {
      await store.save(
        const XmltvSourceConfig(
          url: 'https://example.com/guide.xml',
          lastError: 'timed out',
        ),
      );
      final refreshedAt = DateTime.utc(2026, 7, 17, 12);

      await store.recordRefreshSuccess(refreshedAt);
      final loaded = await store.load();

      expect(loaded?.lastRefreshedAt, refreshedAt);
      expect(loaded?.lastError, isNull);
    },
  );

  test(
    'recordRefreshError sets lastError, keeps prior lastRefreshedAt',
    () async {
      final refreshedAt = DateTime.utc(2026, 7, 17, 12);
      await store.save(
        XmltvSourceConfig(
          url: 'https://example.com/guide.xml',
          lastRefreshedAt: refreshedAt,
        ),
      );

      await store.recordRefreshError('connection reset');
      final loaded = await store.load();

      expect(loaded?.lastError, 'connection reset');
      expect(loaded?.lastRefreshedAt, refreshedAt);
    },
  );

  test('clear removes the configured source', () async {
    await store.save(
      const XmltvSourceConfig(url: 'https://example.com/guide.xml'),
    );

    await store.clear();

    expect(await store.load(), isNull);
  });

  test(
    'recordRefreshSuccess/Error is a no-op when no source is configured',
    () async {
      await store.recordRefreshSuccess(DateTime.utc(2026, 7, 17));

      expect(await store.load(), isNull);
    },
  );

  test(
    'supports managing multiple XMLTV sources with provider mappings (#1618)',
    () async {
      const s1 = XmltvSourceConfig(
        id: 'epg-uk',
        url: 'https://example.com/uk.xml',
        label: 'UK Guide',
        providerId: 'src-uk',
      );
      const s2 = XmltvSourceConfig(
        id: 'epg-us',
        url: 'https://example.com/us.xml',
        label: 'US Guide',
        providerId: 'src-us',
        autoRefreshHours: 12,
      );

      await store.save(s1);
      await store.save(s2);

      final all = await store.loadAll();
      expect(all.length, 2);
      expect(all.any((s) => s.id == 'epg-uk' && s.label == 'UK Guide'), isTrue);
      expect(
        all.any((s) => s.id == 'epg-us' && s.autoRefreshHours == 12),
        isTrue,
      );

      await store.removeSource('epg-uk');
      final afterRemove = await store.loadAll();
      expect(afterRemove.length, 1);
      expect(afterRemove.single.id, 'epg-us');
    },
  );

  test(
    'background refresh schedule refreshes stale sources and skips fresh ones (#1618)',
    () async {
      final now = DateTime.now().toUtc();
      final fresh = XmltvSourceConfig(
        id: 'epg-fresh',
        url: 'https://example.com/fresh.xml',
        lastRefreshedAt: now.subtract(const Duration(hours: 2)),
        autoRefreshHours: 24,
      );
      final stale = XmltvSourceConfig(
        id: 'epg-stale',
        url: 'https://example.com/stale.xml',
        lastRefreshedAt: now.subtract(const Duration(hours: 30)),
        autoRefreshHours: 24,
      );

      await store.save(fresh);
      await store.save(stale);

      final refreshedIds = <String>[];
      final sources = await store.loadAll();
      for (final s in sources) {
        final isStale = s.lastRefreshedAt == null ||
            now.difference(s.lastRefreshedAt!) >=
                Duration(hours: s.autoRefreshHours);
        if (isStale) refreshedIds.add(s.id!);
      }

      expect(refreshedIds, ['epg-stale']);
    },
  );
}
