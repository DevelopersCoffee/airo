import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/channel_filters_provider.dart'
    show countryDisplayLabel;
import '../../application/providers/epg_catalog_provider.dart';
import '../../application/providers/guide_providers.dart';
import '../../application/providers/iptv_providers.dart';
import '../../application/xmltv_source_store.dart';
import 'adaptive_iptv_sheet.dart';

/// Lets the user pick a guide from the published catalog, or (under
/// "Advanced") add/edit/refresh/remove raw XMLTV URLs directly with optional
/// per-provider mapping and background refresh scheduling (#1618).
class XmltvSourceSheet extends ConsumerStatefulWidget {
  const XmltvSourceSheet({super.key});

  @override
  ConsumerState<XmltvSourceSheet> createState() => _XmltvSourceSheetState();
}

class _XmltvSourceSheetState extends ConsumerState<XmltvSourceSheet> {
  final _urlController = TextEditingController();
  final _labelController = TextEditingController();
  final _catalogSearchController = TextEditingController();
  String? _selectedProviderId;
  bool _isRefreshing = false;
  String? _refreshFeedback;
  String? _applyingCountryCode;
  String? _catalogFeedback;

  @override
  void dispose() {
    _urlController.dispose();
    _labelController.dispose();
    _catalogSearchController.dispose();
    super.dispose();
  }

  Future<void> _saveAndRefresh([String? specificUrl]) async {
    final url = (specificUrl ?? _urlController.text).trim();
    if (url.isEmpty) return;

    setState(() {
      _isRefreshing = true;
      _refreshFeedback = null;
    });

    try {
      final label = _labelController.text.trim();
      final id = 'xmltv-user-${url.hashCode.abs()}';

      if (specificUrl == null && (label.isNotEmpty || _selectedProviderId != null)) {
        await ref.read(xmltvSourceStoreProvider).save(
          XmltvSourceConfig(
            url: url,
            id: id,
            label: label.isNotEmpty ? label : null,
            providerId: _selectedProviderId,
          ),
        );
      }

      await ref.read(xmltvSourceRefreshServiceProvider).refresh(url, id: id);
      if (!mounted) return;
      setState(() {
        _refreshFeedback = 'Guide refreshed.';
        _urlController.clear();
        _labelController.clear();
        _selectedProviderId = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _refreshFeedback = 'Refresh failed: $e');
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
        ref.invalidate(xmltvSourceConfigProvider);
        ref.invalidate(xmltvSourceConfigsProvider);
        ref.invalidate(guidePagedWindowProvider);
      }
    }
  }

  Future<void> _refreshSpecificSource(XmltvSourceConfig source) async {
    setState(() {
      _isRefreshing = true;
      _refreshFeedback = null;
    });

    try {
      await ref.read(xmltvSourceRefreshServiceProvider).refresh(
        source.url,
        id: source.id,
        kind: source.kind,
        expectedSha256: source.expectedSha256,
      );
      if (!mounted) return;
      setState(() => _refreshFeedback = 'Guide "${source.label ?? source.url}" refreshed.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _refreshFeedback = 'Refresh failed: $e');
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
        ref.invalidate(xmltvSourceConfigProvider);
        ref.invalidate(xmltvSourceConfigsProvider);
        ref.invalidate(guidePagedWindowProvider);
      }
    }
  }

  Future<void> _removeSource() async {
    await ref.read(xmltvSourceStoreProvider).clear();
    if (!mounted) return;
    ref.invalidate(xmltvSourceConfigProvider);
    ref.invalidate(xmltvSourceConfigsProvider);
    ref.invalidate(guidePagedWindowProvider);
  }

  Future<void> _removeSpecificSource(String idOrUrl) async {
    await ref.read(xmltvSourceStoreProvider).removeSource(idOrUrl);
    if (!mounted) return;
    ref.invalidate(xmltvSourceConfigProvider);
    ref.invalidate(xmltvSourceConfigsProvider);
    ref.invalidate(guidePagedWindowProvider);
  }

  Future<void> _refreshAllSources() async {
    setState(() {
      _isRefreshing = true;
      _refreshFeedback = null;
    });

    try {
      final results = await ref
          .read(xmltvSourceRefreshServiceProvider)
          .refreshAllConfiguredSources();
      if (!mounted) return;
      final successful = results.values.where((r) => r).length;
      setState(
        () => _refreshFeedback =
            'Refreshed $successful of ${results.length} XMLTV sources.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _refreshFeedback = 'Refresh all failed: $e');
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
        ref.invalidate(xmltvSourceConfigProvider);
        ref.invalidate(xmltvSourceConfigsProvider);
        ref.invalidate(guidePagedWindowProvider);
      }
    }
  }

  Future<void> _useCatalogEntry(EpgCatalogEntry entry) async {
    setState(() {
      _applyingCountryCode = entry.countryCode;
      _catalogFeedback = null;
    });
    try {
      final manifestUrl = ref.read(epgCatalogManifestUrlProvider);
      await ref
          .read(xmltvSourceRefreshServiceProvider)
          .refreshSystemGuidesForCountries(
            manifestUrl: manifestUrl,
            countries: {entry.countryCode},
          );
      if (!mounted) return;
      setState(
        () => _catalogFeedback = 'Guide applied for ${entry.countryCode}.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _catalogFeedback = 'Could not apply guide: $e');
    } finally {
      if (mounted) {
        setState(() => _applyingCountryCode = null);
        ref.invalidate(xmltvSourceConfigProvider);
        ref.invalidate(xmltvSourceConfigsProvider);
        ref.invalidate(guidePagedWindowProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final configAsync = ref.watch(xmltvSourceConfigProvider);
    final configsAsync = ref.watch(xmltvSourceConfigsProvider);
    final catalogAsync = ref.watch(epgCatalogProvider);
    final configuredSourcesAsync = ref.watch(configuredContentSourcesProvider);
    final query = _catalogSearchController.text.trim().toLowerCase();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final providerOptions = configuredSourcesAsync.value ?? const [];

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'XMLTV Guide Source',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Text('Browse guides', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(
            controller: _catalogSearchController,
            decoration: const InputDecoration(
              labelText: 'Search by country',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          catalogAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => const Text('Could not load the guide catalog.'),
            data: (entries) {
              if (entries.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No published guides available yet — use Advanced '
                    'below to add one manually.',
                  ),
                );
              }
              final filtered = query.isEmpty
                  ? entries
                  : entries
                        .where(
                          (entry) => countryDisplayLabel(
                            entry.countryCode,
                          ).toLowerCase().contains(query),
                        )
                        .toList(growable: false);
              if (filtered.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('No guides match your search.'),
                );
              }
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final entry = filtered[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(countryDisplayLabel(entry.countryCode)),
                      subtitle: Text(
                        '${entry.channelCount} channels · '
                        '${entry.programmeCount} programmes',
                      ),
                      trailing: TvFocusable(
                        onSelect: _applyingCountryCode == null
                            ? () => _useCatalogEntry(entry)
                            : null,
                        semanticLabel: 'Use guide for ${entry.countryCode}',
                        semanticButton: true,
                        child: FilledButton(
                          onPressed: _applyingCountryCode == null
                              ? () => _useCatalogEntry(entry)
                              : null,
                          child: _applyingCountryCode == entry.countryCode
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Use'),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
          if (_catalogFeedback != null) ...[
            const SizedBox(height: 8),
            Text(_catalogFeedback!),
          ],
          const SizedBox(height: 16),
          ExpansionTile(
            title: const Text('Advanced: custom URL'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            children: [
              configAsync.when(
                loading: () => const CircularProgressIndicator(),
                error: (error, _) =>
                    Text('Could not load source config: $error'),
                data: (config) {
                  if (config == null) {
                    return const Text('No XMLTV source configured yet.');
                  }

                  final allConfigs = configsAsync.value ?? [config];
                  final userConfigs = allConfigs
                      .where((c) => c.kind == XmltvSourceKind.user)
                      .toList(growable: false);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Current source: ${config.url}'),
                      const SizedBox(height: 4),
                      Text(
                        config.lastRefreshedAt != null
                            ? 'Last refreshed: ${config.lastRefreshedAt}'
                            : 'Never refreshed successfully.',
                      ),
                      if (config.lastError != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          config.lastError!,
                          style: TextStyle(
                            color: colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          TvFocusable(
                            onSelect: _removeSource,
                            semanticLabel: 'Remove source',
                            semanticButton: true,
                            child: TextButton(
                              onPressed: _removeSource,
                              child: const Text('Remove source'),
                            ),
                          ),
                          if (userConfigs.length > 1)
                            TvFocusable(
                              onSelect: _isRefreshing ? null : _refreshAllSources,
                              semanticLabel: 'Refresh all XMLTV sources',
                              semanticButton: true,
                              child: TextButton.icon(
                                onPressed: _isRefreshing ? null : _refreshAllSources,
                                icon: const Icon(Icons.sync, size: 16),
                                label: const Text('Refresh All Sources'),
                              ),
                            ),
                        ],
                      ),
                      if (userConfigs.length > 1) ...[
                        const SizedBox(height: 12),
                        Text(
                          'CONFIGURED XMLTV SOURCES (${userConfigs.length})',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.outline,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final src in userConfigs)
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        src.label ?? src.url,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                      if (src.label != null)
                                        Text(
                                          src.url,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      if (src.providerId != null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Assigned provider: ${src.providerId}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colorScheme.primary,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                      if (src.lastError != null)
                                        Text(
                                          src.lastError!,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colorScheme.error,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                TvFocusable(
                                  key: ValueKey('xmltv-refresh-button-${src.effectiveId}'),
                                  onSelect: _isRefreshing ? null : () => _refreshSpecificSource(src),
                                  semanticLabel: 'Refresh source ${src.label ?? src.url}',
                                  semanticButton: true,
                                  child: IconButton(
                                    icon: const Icon(Icons.refresh, size: 18),
                                    onPressed: _isRefreshing ? null : () => _refreshSpecificSource(src),
                                  ),
                                ),
                                TvFocusable(
                                  key: ValueKey('xmltv-remove-button-${src.effectiveId}'),
                                  onSelect: () => _removeSpecificSource(src.effectiveId),
                                  semanticLabel: 'Remove source ${src.label ?? src.url}',
                                  semanticButton: true,
                                  child: IconButton(
                                    icon: const Icon(Icons.delete_outline, size: 18),
                                    onPressed: () => _removeSpecificSource(src.effectiveId),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _urlController,
                decoration: const InputDecoration(
                  labelText: 'XMLTV URL',
                  hintText: 'https://example.com/guide.xml.gz',
                  helperText:
                      'Paste an XMLTV URL or .xml.gz. HTML schedule pages will fail.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _labelController,
                decoration: const InputDecoration(
                  labelText: 'Source Label (optional)',
                  hintText: 'e.g. Sports EPG, US Local Guide',
                  border: OutlineInputBorder(),
                ),
              ),
              if (providerOptions.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  initialValue: _selectedProviderId,
                  decoration: const InputDecoration(
                    labelText: 'Target Provider Mapping (optional)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Providers (Global EPG)'),
                    ),
                    for (final provider in providerOptions)
                      DropdownMenuItem<String?>(
                        value: provider.id,
                        child: Text(provider.label),
                      ),
                  ],
                  onChanged: (val) => setState(() => _selectedProviderId = val),
                ),
              ],
              const SizedBox(height: 8),
              TvFocusable(
                onSelect: _isRefreshing ? null : _saveAndRefresh,
                semanticLabel: 'Save & Refresh',
                semanticButton: true,
                child: FilledButton(
                  onPressed: _isRefreshing ? null : _saveAndRefresh,
                  child: _isRefreshing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save & Refresh'),
                ),
              ),
              if (_refreshFeedback != null) ...[
                const SizedBox(height: 8),
                Text(_refreshFeedback!),
              ],
            ],
          ),
        ],
      ),
    ),
  );
  }
}

/// Presents [XmltvSourceSheet] as an adaptive sheet — the phone Settings
/// hub entry point ("EPG Guide Source") uses this; the TV variant embeds
/// the sheet widget directly.
Future<void> showXmltvSourceSheet(BuildContext context) async {
  await showAdaptiveIptvSheet<void>(
    context: context,
    maxWidth: 640,
    builder: (_) => const XmltvSourceSheet(),
  );
}
