import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/models/chat_entity_graph.dart';
import '../../domain/models/chat_transcript_turn.dart';
import '../../../provenance/domain/models/extracted_entity.dart';
import 'chat_markdown.dart';

/// Cursor-shaped sidebar: a knowledge directory (entity tree) above a
/// list of chats grouped into folders that share that folder's KV.
///
/// [compact] is the phone version, opened over the chat: it leaves the
/// directory out and moves chats by long press, so a swipe still scrolls.
class MindDirectoryChatsPane extends StatefulWidget {
  const MindDirectoryChatsPane({
    super.key,
    required this.directory,
    required this.chats,
    this.folders = const [],
    this.compact = false,
    this.activeChatId,
    this.activeFolderId,
    this.onOpenChat,
    this.onNewChat,
    this.onTemporaryChat,
    this.onSearch,
    this.onOpenMemory,
    this.onCreateFolder,
    this.onRenameFolder,
    this.onDeleteFolder,
    this.onMoveChat,
    this.onRenameChat,
    this.onPinChat,
    this.onRemoveChat,
    this.onNewChatInFolder,
    this.onSetFolderPlugins,
    this.onBrowseAddOns,
    this.pluginOptions = const [],
  });

  final ChatEntityGraph directory;
  final List<MindChatRecord> chats;
  final List<MindChatFolder> folders;
  final bool compact;
  final String? activeChatId;
  final String? activeFolderId;
  final ValueChanged<String>? onOpenChat;
  final VoidCallback? onNewChat;
  final VoidCallback? onTemporaryChat;
  final Future<List<MindChatRecord>> Function(String query)? onSearch;
  final VoidCallback? onOpenMemory;
  final ValueChanged<String>? onCreateFolder;
  final void Function(String folderId, String name)? onRenameFolder;
  final ValueChanged<String>? onDeleteFolder;
  final void Function(String chatId, String? folderId)? onMoveChat;
  final void Function(String chatId, String title)? onRenameChat;
  final void Function(String chatId, bool pinned)? onPinChat;
  final ValueChanged<String>? onRemoveChat;
  final ValueChanged<String>? onNewChatInFolder;
  final void Function(String folderId, List<String> pluginIds)?
  onSetFolderPlugins;
  final VoidCallback? onBrowseAddOns;
  final List<MindFolderPluginOption> pluginOptions;

  @override
  State<MindDirectoryChatsPane> createState() => _MindDirectoryChatsPaneState();
}

class _MindDirectoryChatsPaneState extends State<MindDirectoryChatsPane> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDelay;

  /// Null while there is no search.
  List<MindChatRecord>? _results;

  @override
  void didUpdateWidget(MindDirectoryChatsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A result may have been renamed, moved or deleted.
    if (_results != null && !identical(oldWidget.chats, widget.chats)) {
      unawaited(_search());
    }
  }

  @override
  void dispose() {
    _searchDelay?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    _searchDelay?.cancel();
    if (_searchController.text.trim().isEmpty) {
      setState(() => _results = null);
      return;
    }
    _searchDelay = Timer(
      const Duration(milliseconds: 200),
      () => unawaited(_search()),
    );
  }

  Future<void> _search() async {
    final query = _searchController.text;
    final results = await widget.onSearch!(query);
    // Typing continued while this ran.
    if (!mounted || query != _searchController.text) return;
    setState(() => _results = results);
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Material(
      key: const Key('mind.directory.chats.pane'),
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.72),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          if (!widget.compact) ..._buildDirectory(context),
          _buildHeader(context),
          if (widget.onTemporaryChat != null)
            ListTile(
              key: const Key('mind.chats.temporary'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.timer_outlined, size: 18),
              title: const Text('Temporary chat'),
              subtitle: const Text('Not saved'),
              onTap: widget.onTemporaryChat,
            ),
          if (widget.onSearch != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TextField(
                key: const Key('mind.chats.search'),
                controller: _searchController,
                onChanged: _onSearchChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search chats',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        ),
                ),
              ),
            ),
          if (results != null)
            ..._buildResults(context, results)
          else
            ..._buildChats(context),
          if (widget.onOpenMemory != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('mind.memory.open'),
                onPressed: widget.onOpenMemory,
                child: const Text('Open Memory graph'),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildDirectory(BuildContext context) {
    final theme = Theme.of(context);
    final grouped = _group(widget.directory);
    final folderId = widget.activeFolderId;
    return [
      Text(
        folderId == null ? 'DIRECTORY' : 'DIRECTORY · ${_folderName(folderId)}',
        style: theme.textTheme.labelSmall,
      ),
      const SizedBox(height: 16),
      if (grouped.isEmpty)
        Text(
          folderId == null
              ? 'Entities extracted from chat land here, like a file tree.'
              : 'Chats in this folder share this knowledge.',
          style: theme.textTheme.bodySmall,
        )
      else
        for (final entry in grouped.entries) ...[
          Text(entry.key, style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          for (final node in entry.value)
            Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 4),
              child: Text(
                node.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ),
          const SizedBox(height: 8),
        ],
      const SizedBox(height: 8),
    ];
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final density = widget.compact ? null : VisualDensity.compact;
    final iconSize = widget.compact ? 22.0 : 18.0;
    return Row(
      children: [
        Expanded(
          child: widget.compact
              ? Text('Chats', style: theme.textTheme.titleLarge)
              : Text('CHATS', style: theme.textTheme.labelSmall),
        ),
        if (widget.onCreateFolder != null)
          IconButton(
            key: const Key('mind.chats.new_folder'),
            tooltip: 'New folder',
            icon: Icon(Icons.create_new_folder_outlined, size: iconSize),
            onPressed: () => unawaited(_promptNewFolder(context)),
            visualDensity: density,
          ),
        if (widget.onNewChat != null)
          IconButton(
            key: const Key('mind.chats.new'),
            tooltip: 'New chat',
            icon: Icon(Icons.add, size: iconSize),
            onPressed: widget.onNewChat,
            visualDensity: density,
          ),
      ],
    );
  }

  List<Widget> _buildResults(
    BuildContext context,
    List<MindChatRecord> results,
  ) => [
    if (results.isEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'No chats match your search.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      )
    else
      for (final chat in results) _tile(chat),
  ];

  List<Widget> _buildChats(BuildContext context) {
    final theme = Theme.of(context);
    final chats = widget.chats;
    if (chats.isEmpty && widget.folders.isEmpty) {
      return [
        Text('Your chats will show up here.', style: theme.textTheme.bodySmall),
      ];
    }
    final folderIds = {for (final folder in widget.folders) folder.id};
    final pinned = chats.where((chat) => chat.pinned);
    final unfiled = chats.where(
      (chat) => !chat.pinned && !folderIds.contains(chat.folderId),
    );
    final groups = <String, List<MindChatRecord>>{
      if (pinned.isNotEmpty) 'Pinned': pinned.toList(),
    };
    final now = DateTime.now();
    final recent = <String, List<MindChatRecord>>{};
    for (final chat in unfiled) {
      recent.putIfAbsent(chatAgeLabel(chat.updatedAt, now), () => []).add(chat);
    }
    List<Widget> section(String label, List<MindChatRecord> chats) => [
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(label, style: theme.textTheme.labelMedium),
      ),
      for (final chat in chats) _tile(chat),
    ];
    return [
      for (final group in groups.entries) ...section(group.key, group.value),
      for (final folder in widget.folders)
        _FolderBlock(
          folder: folder,
          compact: widget.compact,
          chats: [
            for (final chat in chats)
              if (!chat.pinned && chat.folderId == folder.id)
                _tile(chat, indent: true),
          ],
          pluginOptions: widget.pluginOptions,
          onMoveChat: widget.onMoveChat,
          onRename: widget.onRenameFolder,
          onDelete: widget.onDeleteFolder,
          onNewChatInFolder: widget.onNewChatInFolder,
          onSetFolderPlugins: widget.onSetFolderPlugins,
          onBrowseAddOns: widget.onBrowseAddOns,
        ),
      for (final group in recent.entries) ...section(group.key, group.value),
    ];
  }

  Widget _tile(MindChatRecord chat, {bool indent = false}) => _ChatTile(
    chat: chat,
    selected: chat.id == widget.activeChatId,
    folders: widget.folders,
    compact: widget.compact,
    indent: indent,
    onOpenChat: widget.onOpenChat,
    onMoveChat: widget.onMoveChat,
    onRenameChat: widget.onRenameChat,
    onPinChat: widget.onPinChat,
    onRemoveChat: widget.onRemoveChat,
  );

  String _folderName(String? id) {
    for (final folder in widget.folders) {
      if (folder.id == id) return folder.name;
    }
    return 'folder';
  }

  Future<void> _promptNewFolder(BuildContext context) async {
    final name = await _askForName(
      context,
      title: 'New folder',
      hint: 'Folder name',
      action: 'Create',
      keyPrefix: 'mind.chats.new_folder',
    );
    if (name != null) widget.onCreateFolder!(name);
  }

  Map<String, List<ChatGraphNode>> _group(ChatEntityGraph graph) {
    final grouped = <String, List<ChatGraphNode>>{};
    for (final node in graph.nodes) {
      grouped.putIfAbsent(_entityFolderName(node.type), () => []).add(node);
    }
    return grouped;
  }

  String _entityFolderName(EntityType type) => switch (type) {
    EntityType.organization => 'organizations',
    EntityType.identifier => 'identifiers',
    EntityType.document => 'documents',
    EntityType.person => 'people',
    EntityType.date => 'dates',
    EntityType.term => 'terms',
    EntityType.location => 'locations',
    EntityType.money => 'amounts',
    EntityType.product => 'products',
    EntityType.event => 'events',
    EntityType.title => 'titles',
  };
}

/// Heading for a chat last used at [updatedAt], in calendar days.
@visibleForTesting
String chatAgeLabel(DateTime updatedAt, DateTime now) {
  final local = updatedAt.toLocal();
  // UTC days are always 24 hours, so a clock change cannot shift a group.
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days <= 7) return 'Previous 7 days';
  if (days <= 30) return 'Previous 30 days';
  return 'Older';
}

/// Otherwise the search box takes the keyboard back when the menu closes.
void _closeKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

/// Asks for a name. Returns null when cancelled or left blank.
Future<String?> _askForName(
  BuildContext context, {
  required String title,
  required String hint,
  required String action,
  required String keyPrefix,
  String initial = '',
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(
      title: title,
      hint: hint,
      action: action,
      keyPrefix: keyPrefix,
      initial: initial,
    ),
  );
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.hint,
    required this.action,
    required this.keyPrefix,
    required this.initial,
  });

  final String title;
  final String hint;
  final String action;
  final String keyPrefix;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller =
      TextEditingController.fromValue(
        TextEditingValue(
          text: widget.initial,
          selection: TextSelection(
            baseOffset: 0,
            extentOffset: widget.initial.length,
          ),
        ),
      );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: Key('${widget.keyPrefix}.name'),
      controller: _controller,
      autofocus: true,
      maxLength: 80,
      decoration: InputDecoration(hintText: widget.hint, counterText: ''),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: Key('${widget.keyPrefix}.create'),
        onPressed: _submit,
        child: Text(widget.action),
      ),
    ],
  );
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  required String keyPrefix,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          key: Key('$keyPrefix.cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: Key('$keyPrefix.confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

class _FolderBlock extends StatelessWidget {
  const _FolderBlock({
    required this.folder,
    required this.compact,
    required this.chats,
    required this.pluginOptions,
    this.onMoveChat,
    this.onRename,
    this.onDelete,
    this.onNewChatInFolder,
    this.onSetFolderPlugins,
    this.onBrowseAddOns,
  });

  final MindChatFolder folder;
  final bool compact;
  final List<Widget> chats;
  final List<MindFolderPluginOption> pluginOptions;
  final void Function(String chatId, String? folderId)? onMoveChat;
  final void Function(String folderId, String name)? onRename;
  final ValueChanged<String>? onDelete;
  final ValueChanged<String>? onNewChatInFolder;
  final void Function(String folderId, List<String> pluginIds)?
  onSetFolderPlugins;
  final VoidCallback? onBrowseAddOns;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pluginNames = [
      for (final id in folder.pluginIds)
        for (final option in pluginOptions)
          if (option.id == id) option.name,
    ];
    final subtitle = pluginNames.isEmpty
        ? 'Shared knowledge'
        : 'Assisted by ${pluginNames.join(', ')}';

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          onMoveChat != null && details.data != folder.id,
      onAcceptWithDetails: (details) {
        if (details.data.isEmpty) return;
        onMoveChat?.call(details.data, folder.id);
      },
      builder: (context, candidate, rejected) {
        final hovering = candidate.isNotEmpty;
        return Material(
          color: hovering
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.4)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: hovering ? theme.colorScheme.primary : Colors.transparent,
            ),
          ),
          child: Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: Key('mind.chats.folder.${folder.id}'),
              initiallyExpanded: true,
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder_outlined, size: 18),
              title: Text(
                folder.name,
                key: Key('mind.chats.folder.${folder.id}.drop'),
              ),
              subtitle: Text(subtitle),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onNewChatInFolder != null)
                    IconButton(
                      key: Key('mind.chats.folder.${folder.id}.new'),
                      tooltip: 'New chat in ${folder.name}',
                      icon: const Icon(Icons.add, size: 20),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () => onNewChatInFolder!(folder.id),
                    ),
                  if (onSetFolderPlugins != null && !compact)
                    IconButton(
                      key: Key('mind.chats.folder.${folder.id}.plugins'),
                      tooltip: 'Folder add-ons',
                      icon: const Icon(Icons.extension_outlined, size: 20),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () => unawaited(_editAddOns(context)),
                    ),
                  if (onRename != null || onDelete != null) _buildMenu(context),
                ],
              ),
              children: chats,
            ),
          ),
        );
      },
    );
  }

  Widget _buildMenu(BuildContext context) => PopupMenuButton<VoidCallback>(
    onOpened: _closeKeyboard,
    key: Key('mind.chats.folder.${folder.id}.menu'),
    tooltip: 'Folder actions',
    icon: const Icon(Icons.more_vert, size: 20),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      if (onRename != null)
        PopupMenuItem(
          value: () => unawaited(_rename(context)),
          child: const Text('Rename folder'),
        ),
      if (compact && onSetFolderPlugins != null)
        PopupMenuItem(
          value: () => unawaited(_editAddOns(context)),
          child: const Text('Folder add-ons'),
        ),
      if (onDelete != null)
        PopupMenuItem(
          value: () => unawaited(_delete(context)),
          child: const Text('Delete folder'),
        ),
    ],
  );

  Future<void> _rename(BuildContext context) async {
    final name = await _askForName(
      context,
      title: 'Rename folder',
      hint: 'Folder name',
      action: 'Rename',
      keyPrefix: 'mind.chats.rename_folder',
      initial: folder.name,
    );
    if (name != null) onRename!(folder.id, name);
  }

  Future<void> _delete(BuildContext context) async {
    final confirmed = await _confirm(
      context,
      title: 'Delete "${folder.name}"?',
      message: 'Its chats are kept and move out of the folder.',
      action: 'Delete',
      keyPrefix: 'mind.chats.delete_folder',
    );
    if (confirmed) onDelete!(folder.id);
  }

  Future<void> _editAddOns(BuildContext context) async {
    final selected = {...folder.pluginIds};
    final result = await showDialog<List<String>>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            final empty = pluginOptions.isEmpty;
            return AlertDialog(
              title: Text('Add-ons for ${folder.name}'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: empty
                    ? const _AddOnsEmptyState()
                    : SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Attach installed skills to every chat in this folder.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 12),
                            for (final plugin in pluginOptions)
                              CheckboxListTile(
                                key: Key(
                                  'mind.chats.folder.${folder.id}.plugin.${plugin.id}',
                                ),
                                value: selected.contains(plugin.id),
                                contentPadding: EdgeInsets.zero,
                                title: Text(plugin.name),
                                subtitle: plugin.description.isEmpty
                                    ? null
                                    : Text(
                                        plugin.description,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                onChanged: (value) {
                                  setLocal(() {
                                    if (value == true) {
                                      selected.add(plugin.id);
                                    } else {
                                      selected.remove(plugin.id);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                if (onBrowseAddOns != null && empty)
                  FilledButton(
                    key: Key('mind.chats.folder.${folder.id}.addons.browse'),
                    onPressed: () {
                      Navigator.of(context).pop();
                      onBrowseAddOns!();
                    },
                    child: const Text('Browse add-ons'),
                  ),
                if (onBrowseAddOns != null && !empty)
                  TextButton(
                    key: Key('mind.chats.folder.${folder.id}.addons.browse'),
                    onPressed: () {
                      Navigator.of(context).pop();
                      onBrowseAddOns!();
                    },
                    child: const Text('Browse more'),
                  ),
                if (!empty)
                  FilledButton(
                    key: Key('mind.chats.folder.${folder.id}.plugins.save'),
                    onPressed: () =>
                        Navigator.of(context).pop(selected.toList()),
                    child: const Text('Save'),
                  ),
              ],
            );
          },
        );
      },
    );
    if (result != null) onSetFolderPlugins!(folder.id, result);
  }
}

class _AddOnsEmptyState extends StatelessWidget {
  const _AddOnsEmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.extension_outlined,
          size: 32,
          color: theme.colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text('No add-ons installed yet.', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Install a skill or plugin, then attach it here so every chat in this folder uses it.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({
    required this.chat,
    required this.selected,
    required this.folders,
    this.compact = false,
    this.indent = false,
    this.onOpenChat,
    this.onMoveChat,
    this.onRenameChat,
    this.onPinChat,
    this.onRemoveChat,
  });

  final MindChatRecord chat;
  final bool selected;
  final bool compact;
  final bool indent;
  final List<MindChatFolder> folders;
  final ValueChanged<String>? onOpenChat;
  final void Function(String chatId, String? folderId)? onMoveChat;
  final void Function(String chatId, String title)? onRenameChat;
  final void Function(String chatId, bool pinned)? onPinChat;
  final ValueChanged<String>? onRemoveChat;

  /// One line of plain text; the stored preview is the whole message.
  String get _preview {
    final start = chat.preview.characters.take(160).toString();
    return chatMarkdownPlainText(start).replaceAll(RegExp(r'\s+'), ' ');
  }

  bool get _hasActions =>
      onMoveChat != null ||
      onRenameChat != null ||
      onPinChat != null ||
      onRemoveChat != null;

  @override
  Widget build(BuildContext context) {
    Widget tile() => ListTile(
      dense: true,
      contentPadding: EdgeInsets.only(left: indent ? 12 : 0, right: 0),
      selected: selected,
      title: Text(chat.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: chat.preview.isEmpty
          ? null
          : Text(_preview, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onOpenChat == null ? null : () => onOpenChat!(chat.id),
      trailing: _hasActions ? _buildMenu(context) : null,
    );

    return KeyedSubtree(
      key: Key('mind.chats.row.${chat.id}'),
      child: onMoveChat == null ? tile() : _draggable(tile),
    );
  }

  Widget _draggable(Widget Function() tile) {
    final feedback = Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(chat.title),
      ),
    );
    final whileDragging = Opacity(opacity: 0.35, child: tile());
    if (compact) {
      return LongPressDraggable<String>(
        data: chat.id,
        maxSimultaneousDrags: 1,
        feedback: feedback,
        childWhenDragging: whileDragging,
        child: tile(),
      );
    }
    return Draggable<String>(
      data: chat.id,
      maxSimultaneousDrags: 1,
      feedback: feedback,
      childWhenDragging: whileDragging,
      child: tile(),
    );
  }

  Widget _buildMenu(BuildContext context) => PopupMenuButton<VoidCallback>(
    onOpened: _closeKeyboard,
    key: Key('mind.chats.row.menu.${chat.id}'),
    tooltip: 'Chat actions',
    icon: const Icon(Icons.more_vert, size: 20),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      if (onPinChat != null)
        PopupMenuItem(
          value: () => onPinChat!(chat.id, !chat.pinned),
          child: Text(chat.pinned ? 'Unpin' : 'Pin'),
        ),
      if (onRenameChat != null)
        PopupMenuItem(
          value: () => unawaited(_rename(context)),
          child: const Text('Rename'),
        ),
      if (onMoveChat != null) ...[
        for (final folder in folders)
          if (folder.id != chat.folderId)
            PopupMenuItem(
              value: () => onMoveChat!(chat.id, folder.id),
              child: Text('Move to ${folder.name}'),
            ),
        if (chat.folderId != null)
          PopupMenuItem(
            value: () => onMoveChat!(chat.id, null),
            child: const Text('Remove from folder'),
          ),
      ],
      if (onRemoveChat != null)
        PopupMenuItem(
          value: () => unawaited(_confirmRemove(context)),
          child: const Text('Delete chat'),
        ),
    ],
  );

  Future<void> _rename(BuildContext context) async {
    final title = await _askForName(
      context,
      title: 'Rename chat',
      hint: 'Chat name',
      action: 'Rename',
      keyPrefix: 'mind.chats.rename',
      initial: chat.title,
    );
    if (title != null) onRenameChat!(chat.id, title);
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final confirmed = await _confirm(
      context,
      title: 'Delete this chat?',
      message:
          'This deletes the transcript from this device. Folder knowledge stays.',
      action: 'Delete',
      keyPrefix: 'mind.chats.remove',
    );
    if (confirmed) onRemoveChat!(chat.id);
  }
}
