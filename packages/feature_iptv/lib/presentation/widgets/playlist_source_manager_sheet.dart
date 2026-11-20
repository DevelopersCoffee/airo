import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_playlist/platform_playlist.dart';

import '../../application/content_source_store.dart';
import '../../application/providers/content_source_management_providers.dart';
import '../../application/providers/iptv_providers.dart';

/// Touch-first playlist manager for phone and tablet surfaces.
///
/// The source list is deliberately M3U-only: Xtream, Stalker, Jellyfin, and
/// XMLTV remain in their existing settings flows. Source URLs are shown
/// without query strings so credential-like tokens are not exposed on screen.
class PlaylistSourceManagerSheet extends ConsumerStatefulWidget {
  const PlaylistSourceManagerSheet({super.key, this.initialUrl});

  final String? initialUrl;

  @override
  ConsumerState<PlaylistSourceManagerSheet> createState() =>
      _PlaylistSourceManagerSheetState();
}

class _PlaylistSourceManagerSheetState
    extends ConsumerState<PlaylistSourceManagerSheet> {
  late final FocusScopeNode _sheetScopeNode;
  final _labelController = TextEditingController();
  final _urlController = TextEditingController();
  final _closeFocusNode = FocusNode(debugLabel: 'playlist source close');
  final _addSourceFocusNode = FocusNode(debugLabel: 'playlist source add');
  final _labelFocusNode = FocusNode(debugLabel: 'playlist source label');
  final _urlFocusNode = FocusNode(debugLabel: 'playlist source URL');
  final _cancelFocusNode = FocusNode(debugLabel: 'playlist source cancel');
  final _saveFocusNode = FocusNode(debugLabel: 'playlist source save');
  final _sourceFocusNodes = <String, FocusNode>{};
  bool _showAddForm = false;
  bool _isSaving = false;
  bool _initialTvFocusScheduled = false;
  final Set<String> _removedSourceIds = {};
  String? _labelError;
  String? _urlError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _sheetScopeNode = FocusScopeNode(debugLabel: 'playlist-source-sheet-scope');
    _labelFocusNode.addListener(_handleTextFieldFocusChanged);
    _urlFocusNode.addListener(_handleTextFieldFocusChanged);
    final initialUrl = widget.initialUrl?.trim();
    if (initialUrl != null && initialUrl.isNotEmpty) {
      _showAddForm = true;
      _urlController.text = initialUrl;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialTvFocusScheduled || !_isTenFootMode) return;
    _initialTvFocusScheduled = true;
    _requestTvFocus(_showAddForm ? _labelFocusNode : _addSourceFocusNode);
  }

  @override
  void dispose() {
    _labelFocusNode.removeListener(_handleTextFieldFocusChanged);
    _urlFocusNode.removeListener(_handleTextFieldFocusChanged);
    _labelController.dispose();
    _urlController.dispose();
    _closeFocusNode.dispose();
    _addSourceFocusNode.dispose();
    _labelFocusNode.dispose();
    _urlFocusNode.dispose();
    _cancelFocusNode.dispose();
    _saveFocusNode.dispose();
    for (final node in _sourceFocusNodes.values) {
      node.dispose();
    }
    _sheetScopeNode.dispose();
    super.dispose();
  }

  void _openAddForm() {
    setState(() {
      _showAddForm = true;
      _labelError = null;
      _urlError = null;
      _submitError = null;
    });
    _requestTvFocus(_labelFocusNode);
  }

  void _closeAddForm() {
    setState(() {
      _showAddForm = false;
      _labelController.clear();
      _urlController.clear();
      _labelError = null;
      _urlError = null;
      _submitError = null;
    });
    _requestTvFocus(_addSourceFocusNode);
  }

  bool get _isTenFootMode => MediaQuery.sizeOf(context).width >= 720;

  /// True once the viewer has deliberately moved focus into one of the text
  /// fields. Re-asserting a control's focus over a field being typed into
  /// tears down its input connection and silently discards the text.
  bool get _textFieldOwnsFocus =>
      _labelFocusNode.hasFocus || _urlFocusNode.hasFocus;

  void _handleTextFieldFocusChanged() {
    if (mounted) setState(() {});
  }

  void _requestTvFocus(
    FocusNode focusNode, {
    bool preserveTextFieldFocus = true,
  }) {
    if (!_isTenFootMode) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !focusNode.canRequestFocus) return;
      if (preserveTextFieldFocus && _textFieldOwnsFocus) return;
      focusNode.requestFocus();
      // Fire TV restores the launching control after the modal's first frame.
      // Reassert the sheet's first target once that restoration has completed.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !focusNode.canRequestFocus) return;
        if (preserveTextFieldFocus && _textFieldOwnsFocus) return;
        focusNode.requestFocus();
      });
    });
  }

  Widget _adaptiveAction({
    required bool tenFootMode,
    required VoidCallback? onSelect,
    required Widget child,
    FocusNode? focusNode,
    bool autofocus = false,
    String? semanticLabel,
  }) {
    if (!tenFootMode) return child;
    return TvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      enabled: onSelect != null,
      onSelect: onSelect,
      semanticLabel: semanticLabel,
      semanticButton: true,
      child: ExcludeFocus(child: child),
    );
  }

  String? _validateUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      return 'Enter a valid http:// or https:// playlist URL.';
    }
    return null;
  }

  Future<void> _addSource() async {
    final label = _labelController.text.trim();
    final url = _urlController.text.trim();
    final labelError = label.isEmpty ? 'Enter a name for this playlist.' : null;
    final urlError = _validateUrl(url);
    if (labelError != null || urlError != null) {
      setState(() {
        _labelError = labelError;
        _urlError = urlError;
        _submitError = null;
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _labelError = null;
      _urlError = null;
      _submitError = null;
    });
    try {
      await ref.read(
        addM3uContentSourceProvider((label: label, url: url)).future,
      );
      if (!mounted) return;
      _closeAddForm();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$label added. Channels are refreshing.')),
      );
    } on DuplicatePlaylistSourceException {
      if (!mounted) return;
      setState(() => _submitError = 'This playlist is already in your list.');
    } on ArgumentError catch (error) {
      if (!mounted) return;
      setState(() => _submitError = error.message.toString());
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitError = 'Could not add this playlist. Try again.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _removeSource(ContentSourceConfig source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove "${source.label}"?'),
        content: const Text(
          'Other playlist sources and their channels will stay available.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _removedSourceIds.add(source.id));
    try {
      await ref.read(removeContentSourceProvider(source.id).future);
    } catch (_) {
      if (!mounted) return;
      setState(() => _removedSourceIds.remove(source.id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not remove the playlist.')),
      );
    }
  }

  String _safeLocation(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.host.isEmpty) return 'M3U playlist';
    final path = uri.path.isEmpty ? '/' : uri.path;
    return '${uri.host}$path';
  }

  void _handleBack() {
    if (_textFieldOwnsFocus) {
      _labelFocusNode.unfocus();
      _urlFocusNode.unfocus();
      return;
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sourcesAsync = ref.watch(configuredContentSourcesProvider);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final colorScheme = Theme.of(context).colorScheme;
    final tenFootMode = _isTenFootMode;
    final body = _buildPanelBody(
      context,
      sourcesAsync: sourcesAsync,
      colorScheme: colorScheme,
      tenFootMode: tenFootMode,
    );

    final panelContent = tenFootMode
        ? Scaffold(
            backgroundColor: colorScheme.surface,
            resizeToAvoidBottomInset: false,
            body: SafeArea(
              child: Padding(
                padding: EdgeInsets.only(bottom: viewInsets.bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                        child: body,
                      ),
                    ),
                    Material(
                      color: colorScheme.surface,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                        child: _buildPinnedActions(tenFootMode: true),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + viewInsets.bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  body,
                  const SizedBox(height: 12),
                  _buildPinnedActions(tenFootMode: false),
                ],
              ),
            ),
          );

    return FocusScope(
      node: _sheetScopeNode,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _handleBack,
          const SingleActivator(LogicalKeyboardKey.goBack): _handleBack,
          const SingleActivator(LogicalKeyboardKey.browserBack): _handleBack,
        },
        child: TvInputHandler(
          onInput: (key) {
            if (key == TvInputKey.back) {
              _handleBack();
              return TvInputResult.handled;
            }
            return TvInputResult.notHandled;
          },
          child: PopScope<void>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              _handleBack();
            },
            child: panelContent,
          ),
        ),
      ),
    );
  }

  Widget _buildPanelBody(
    BuildContext context, {
    required AsyncValue<List<ContentSourceConfig>> sourcesAsync,
    required ColorScheme colorScheme,
    required bool tenFootMode,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Playlist sources',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Focus(
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  if (_showAddForm) {
                    _labelFocusNode.requestFocus();
                  } else if (_sourceFocusNodes.isNotEmpty) {
                    _sourceFocusNodes.values.first.requestFocus();
                  } else {
                    _addSourceFocusNode.requestFocus();
                  }
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
                    event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                    event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: _adaptiveAction(
                tenFootMode: tenFootMode,
                focusNode: _closeFocusNode,
                onSelect: () => Navigator.of(context).pop(),
                semanticLabel: 'Close playlist sources',
                child: IconButton(
                  tooltip: 'Close playlist sources',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Combine multiple authorized M3U playlists. Duplicate '
          'channels are merged automatically.',
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        sourcesAsync.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (_, _) => const Text(
            'Could not load playlist sources. Try reopening this panel.',
          ),
          data: (allSources) {
            final sources = allSources
                .where(
                  (source) =>
                      source.kind == ContentSourceKind.m3u &&
                      !_removedSourceIds.contains(source.id),
                )
                .toList(growable: false);
            if (sources.isEmpty) {
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No playlists yet. Add a URL to start watching.'),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${sources.length} playlist '
                  'source${sources.length == 1 ? '' : 's'}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                for (final source in sources)
                  _buildSourceRow(source, tenFootMode),
              ],
            );
          },
        ),
        if (_showAddForm) ...[
          const SizedBox(height: 12),
          _buildAddForm(
            context,
            tenFootMode: tenFootMode,
            includeActions: !tenFootMode,
          ),
        ],
      ],
    );
  }

  Widget _buildSourceRow(ContentSourceConfig source, bool tenFootMode) {
    final removeButton = SizedBox.square(
      dimension: 48,
      child: IconButton(
        tooltip: 'Remove ${source.label}',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: () => _removeSource(source),
        icon: const Icon(Icons.delete_outline),
      ),
    );
    final card = Card(
      key: ValueKey('playlist-source-row-${source.label}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        minTileHeight: 64,
        leading: const Icon(Icons.playlist_play),
        title: Text(source.label),
        subtitle: Text(
          _safeLocation(source.url),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: tenFootMode
            ? removeButton
            : _adaptiveAction(
                tenFootMode: false,
                onSelect: () => _removeSource(source),
                semanticLabel: 'Remove ${source.label}',
                child: removeButton,
              ),
      ),
    );
    if (!tenFootMode) return card;
    final focusNode = _sourceFocusNodes.putIfAbsent(
      source.id,
      () => FocusNode(debugLabel: 'playlist source ${source.label}'),
    );
    final focusable = TvFocusable(
      focusNode: focusNode,
      semanticLabel: source.label,
      onSelect: () => _removeSource(source),
      onSecondaryAction: () => _removeSource(source),
      child: card,
    );
    return Focus(
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final keys = _sourceFocusNodes.values.toList();
        final idx = keys.indexOf(focusNode);
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          if (idx >= 0 && idx < keys.length - 1) {
            keys[idx + 1].requestFocus();
          } else {
            _addSourceFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          if (idx > 0) {
            keys[idx - 1].requestFocus();
          } else {
            _closeFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: focusable,
    );
  }

  Widget _buildPinnedActions({required bool tenFootMode}) {
    if (_showAddForm) {
      if (tenFootMode) return _buildAddFormActions(tenFootMode: true);
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: 48,
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
            if (_sourceFocusNodes.isNotEmpty) {
              _sourceFocusNodes.values.last.requestFocus();
            } else {
              _closeFocusNode.requestFocus();
            }
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
              event.logicalKey == LogicalKeyboardKey.arrowLeft ||
              event.logicalKey == LogicalKeyboardKey.arrowRight) {
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: _adaptiveAction(
          tenFootMode: tenFootMode,
          focusNode: _addSourceFocusNode,
          autofocus: tenFootMode,
          onSelect: _openAddForm,
          semanticLabel: 'Add playlist source',
          child: FilledButton.icon(
            key: const ValueKey('playlist-source-add-button'),
            onPressed: _openAddForm,
            icon: const Icon(Icons.add),
            label: const Text('Add playlist source'),
          ),
        ),
      ),
    );
  }

  Widget _buildAddForm(
    BuildContext context, {
    required bool tenFootMode,
    bool includeActions = true,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add playlist',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Paste an M3U or M3U8 URL for playlists you own or are '
              'authorized to use. Aika Stream does not provide channels, '
              'playlists, or streams.',
            ),
            const SizedBox(height: 12),
            Focus(
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  _urlFocusNode.requestFocus();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  _closeFocusNode.requestFocus();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                key: const ValueKey('playlist-source-label-field'),
                controller: _labelController,
                focusNode: _labelFocusNode,
                autofocus: tenFootMode,
                enabled: !_isSaving,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _urlFocusNode.requestFocus(),
                decoration: InputDecoration(
                  labelText: 'Playlist name',
                  hintText: 'India news',
                  errorText: _labelError,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Focus(
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  _saveFocusNode.requestFocus();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  _labelFocusNode.requestFocus();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                key: const ValueKey('playlist-source-url-field'),
                controller: _urlController,
                focusNode: _urlFocusNode,
                enabled: !_isSaving,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _isSaving ? null : _addSource(),
                decoration: InputDecoration(
                  labelText: 'M3U playlist URL',
                  hintText: 'https://example.com/playlist.m3u',
                  errorText: _urlError,
                  prefixIcon: const Icon(Icons.link),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            if (_submitError != null) ...[
              const SizedBox(height: 8),
              Text(_submitError!, style: TextStyle(color: colorScheme.error)),
            ],
            const SizedBox(height: 12),
            if (_isSaving) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
            ],
            if (includeActions) _buildAddFormActions(tenFootMode: tenFootMode),
          ],
        ),
      ),
    );
  }

  Widget _buildAddFormActions({required bool tenFootMode}) {
    return OverflowBar(
      alignment: MainAxisAlignment.end,
      spacing: 8,
      overflowSpacing: 8,
      children: [
        Focus(
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                event.logicalKey == LogicalKeyboardKey.arrowDown) {
              _saveFocusNode.requestFocus();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
              _urlFocusNode.requestFocus();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: SizedBox(
            height: 48,
            child: _adaptiveAction(
              tenFootMode: tenFootMode,
              focusNode: _cancelFocusNode,
              onSelect: _isSaving ? null : _closeAddForm,
              semanticLabel: 'Cancel adding playlist source',
              child: TextButton(
                onPressed: _isSaving ? null : _closeAddForm,
                child: const Text('Cancel'),
              ),
            ),
          ),
        ),
        Focus(
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              _cancelFocusNode.requestFocus();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
              _urlFocusNode.requestFocus();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                event.logicalKey == LogicalKeyboardKey.arrowRight) {
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: SizedBox(
            height: 48,
            child: _adaptiveAction(
              tenFootMode: tenFootMode,
              focusNode: _saveFocusNode,
              onSelect: _isSaving ? null : _addSource,
              semanticLabel: 'Add source',
              child: FilledButton.icon(
                key: const ValueKey('playlist-source-save-button'),
                onPressed: _isSaving ? null : _addSource,
                icon: const Icon(Icons.add),
                label: Text(_isSaving ? 'Adding…' : 'Add source'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
