import 'dart:convert';

/// One JSONL line in a chat transcript. Shape follows Cursor agent
/// transcripts: `role` plus `message.content[]` text parts.
class ChatTranscriptTurn {
  const ChatTranscriptTurn({
    required this.role,
    required this.text,
    required this.createdAt,
    this.runId,
  });

  final String role;
  final String text;
  final DateTime createdAt;
  final String? runId;

  bool get isUser => role == 'user';

  Map<String, Object?> toJson() => {
    'role': role,
    'message': {
      'content': [
        {'type': 'text', 'text': text},
      ],
    },
    'createdAt': createdAt.toUtc().toIso8601String(),
    if (runId != null) 'runId': runId,
  };

  String toJsonl() => jsonEncode(toJson());

  static ChatTranscriptTurn? fromJson(Object? value) {
    if (value is! Map) return null;
    final role = value['role'];
    if (role is! String || (role != 'user' && role != 'assistant')) {
      return null;
    }
    final text = _textOf(value);
    if (text == null) return null;
    final createdAtRaw = value['createdAt'];
    final createdAt = createdAtRaw is String
        ? DateTime.tryParse(createdAtRaw) ?? DateTime.now().toUtc()
        : DateTime.now().toUtc();
    final runId = value['runId'];
    return ChatTranscriptTurn(
      role: role,
      text: text,
      createdAt: createdAt.toLocal(),
      runId: runId is String && runId.isNotEmpty ? runId : null,
    );
  }

  static List<ChatTranscriptTurn> parseLines(String raw) {
    if (raw.trim().isEmpty) return const [];
    final turns = <ChatTranscriptTurn>[];
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      try {
        final decoded = jsonDecode(trimmed);
        final turn = fromJson(decoded);
        if (turn != null) turns.add(turn);
      } on Object {
        // A torn tail line is dropped, same as NotesOperationLog.
      }
    }
    return turns;
  }

  static String? _textOf(Map value) {
    final message = value['message'];
    if (message is Map) {
      final content = message['content'];
      if (content is List) {
        final buffer = StringBuffer();
        for (final part in content) {
          if (part is Map && part['type'] == 'text') {
            final text = part['text'];
            if (text is String && text.isNotEmpty) {
              if (buffer.isNotEmpty) buffer.writeln();
              buffer.write(text);
            }
          }
        }
        final joined = buffer.toString();
        if (joined.isNotEmpty) return joined;
      }
    }
    final legacy = value['text'];
    return legacy is String && legacy.isNotEmpty ? legacy : null;
  }
}

class MindChatFolder {
  const MindChatFolder({
    required this.id,
    required this.name,
    this.pluginIds = const [],
  });

  final String id;
  final String name;

  /// Skill / plugin ids that assist every chat in this folder.
  final List<String> pluginIds;

  MindChatFolder copyWith({String? name, List<String>? pluginIds}) {
    return MindChatFolder(
      id: id,
      name: name ?? this.name,
      pluginIds: pluginIds ?? this.pluginIds,
    );
  }

  factory MindChatFolder.fromJson(Map<String, dynamic> json) => MindChatFolder(
    id: json['id'] as String,
    name: json['name'] as String,
    pluginIds: [
      for (final item in (json['pluginIds'] as List?) ?? const [])
        if (item is String && item.isNotEmpty) item,
    ],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (pluginIds.isNotEmpty) 'pluginIds': pluginIds,
  };
}

/// A plugin the user can attach to a chat folder for assisted replies.
class MindFolderPluginOption {
  const MindFolderPluginOption({
    required this.id,
    required this.name,
    this.description = '',
  });

  final String id;
  final String name;
  final String description;
}

/// User-set facts about a chat, stored beside its transcript.
class MindChatMeta {
  const MindChatMeta({this.folderId, this.title, this.pinned = false});

  static const empty = MindChatMeta();

  final String? folderId;

  /// Name the user chose. Null means the title comes from the first message.
  final String? title;
  final bool pinned;

  bool get isEmpty => folderId == null && title == null && !pinned;

  MindChatMeta withFolder(String? folderId) =>
      MindChatMeta(folderId: folderId, title: title, pinned: pinned);

  MindChatMeta withTitle(String? title) {
    final trimmed = title?.trim() ?? '';
    return MindChatMeta(
      folderId: folderId,
      title: trimmed.isEmpty ? null : trimmed,
      pinned: pinned,
    );
  }

  MindChatMeta withPinned(bool pinned) =>
      MindChatMeta(folderId: folderId, title: title, pinned: pinned);

  static MindChatMeta fromJson(Object? value) {
    if (value is! Map) return empty;
    final folderId = value['folderId'];
    final title = value['title'];
    return MindChatMeta(
      folderId: folderId is String && folderId.isNotEmpty ? folderId : null,
      pinned: value['pinned'] == true,
    ).withTitle(title is String ? title : null);
  }

  Map<String, Object?> toJson() => {
    if (folderId != null) 'folderId': folderId,
    if (title != null) 'title': title,
    if (pinned) 'pinned': true,
  };
}

class MindChatRecord {
  const MindChatRecord({
    required this.id,
    required this.title,
    required this.updatedAt,
    this.preview = '',
    this.folderId,
    this.pinned = false,
  });

  final String id;
  final String title;
  final DateTime updatedAt;
  final String preview;
  final String? folderId;
  final bool pinned;

  MindChatRecord withMeta(MindChatMeta meta) => MindChatRecord(
    id: id,
    title: meta.title ?? title,
    updatedAt: updatedAt,
    preview: preview,
    folderId: meta.folderId,
    pinned: meta.pinned,
  );

  MindChatRecord withPreview(String preview) => MindChatRecord(
    id: id,
    title: title,
    updatedAt: updatedAt,
    preview: preview,
    folderId: folderId,
    pinned: pinned,
  );

  static String titleFromTurns(Iterable<ChatTranscriptTurn> turns) {
    for (final turn in turns) {
      if (!turn.isUser) continue;
      final line = turn.text.trim().split('\n').first.trim();
      if (line.isEmpty) continue;
      return line.length <= 48 ? line : '${line.substring(0, 45).trim()}…';
    }
    return 'New chat';
  }

  /// The text around the first match of [query] in [turns], or null.
  static String? snippetFor(Iterable<ChatTranscriptTurn> turns, String query) {
    final needle = RegExp(RegExp.escape(query), caseSensitive: false);
    for (final turn in turns) {
      final match = needle.firstMatch(turn.text);
      if (match == null) continue;
      final start = match.start > 24 ? match.start - 24 : 0;
      final end = match.end + 60 < turn.text.length
          ? match.end + 60
          : turn.text.length;
      final body = turn.text
          .substring(start, end)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      return '${start > 0 ? '…' : ''}$body';
    }
    return null;
  }
}
