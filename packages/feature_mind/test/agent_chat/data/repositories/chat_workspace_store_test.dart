import 'dart:io';

import 'package:feature_mind/src/agent_chat/data/repositories/chat_workspace_store.dart';
import 'package:feature_mind/src/agent_chat/data/repositories/chat_workspace_store_io.dart';
import 'package:feature_mind/src/agent_chat/domain/models/chat_entity_graph.dart';
import 'package:feature_mind/src/agent_chat/domain/models/chat_transcript_turn.dart';
import 'package:feature_mind/src/agent_chat/domain/models/chat_workspace_layout.dart';
import 'package:feature_mind/src/provenance/domain/models/extracted_entity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('memory workspace lists chats newest first', () async {
    final store = MemoryChatWorkspaceStore();
    final first = await store.createChat();
    await store.replaceTranscript(first, [
      ChatTranscriptTurn(
        role: 'user',
        text: 'Older claim',
        createdAt: DateTime.utc(2026, 8, 1),
      ),
    ]);
    final second = await store.createChat();
    await store.replaceTranscript(second, [
      ChatTranscriptTurn(
        role: 'user',
        text: 'Newer claim',
        createdAt: DateTime.utc(2026, 8, 21),
      ),
    ]);

    final chats = await store.listChats();
    expect(chats.map((chat) => chat.title).toList(), [
      'Newer claim',
      'Older claim',
    ]);
  });

  test(
    'IO workspace uses Cursor chats/<id>/<id>.jsonl plus directory/',
    () async {
      final root = await Directory.systemTemp.createTemp('airo_mind_chats_');
      addTearDown(() => root.delete(recursive: true));
      final store = IoChatWorkspaceStore(root);
      final id = await store.createChat();

      expect(
        File(
          '${root.path}/${ChatWorkspaceLayout.transcriptPath(id)}',
        ).existsSync(),
        isTrue,
      );

      await store.replaceTranscript(id, [
        ChatTranscriptTurn(
          role: 'user',
          text: 'Niva Bupa Claim ID 9001001',
          createdAt: DateTime.utc(2026, 8, 21),
        ),
      ]);
      await store.saveDirectory(
        const ChatEntityGraph(
          nodes: [
            ChatGraphNode(
              id: 'organization:niva-bupa',
              type: EntityType.organization,
              name: 'Niva Bupa',
            ),
          ],
        ),
      );

      expect(
        File('${root.path}/${ChatWorkspaceLayout.directoryPath}').existsSync(),
        isTrue,
      );
      final chats = await store.listChats();
      expect(chats, hasLength(1));
      expect(chats.single.title, contains('9001001'));
      final directory = await store.loadDirectory();
      expect(directory.nodes.single.name, 'Niva Bupa');
    },
  );

  test('chats in a folder share that folder knowledge graph', () async {
    final store = MemoryChatWorkspaceStore();
    final folder = await store.createFolder('Study');
    final first = await store.createChat(folderId: folder.id);
    await store.saveChatGraph(
      first,
      const ChatEntityGraph(
        nodes: [
          ChatGraphNode(id: 'term:queue', type: EntityType.term, name: 'queue'),
        ],
      ),
    );
    await store.moveChatToFolder(first, folder.id);
    final second = await store.createChat(folderId: folder.id);

    final shared = await store.loadSharedGraph(folder.id);
    expect(shared.nodes.single.name, 'queue');
    expect((await store.listChats()).map((chat) => chat.folderId).toSet(), {
      folder.id,
    });
    expect(second, isNotEmpty);
  });

  test(
    'deleteChat removes the transcript and leaves folder knowledge',
    () async {
      final store = MemoryChatWorkspaceStore();
      final folder = await store.createFolder('Study');
      final id = await store.createChat(folderId: folder.id);
      await store.replaceTranscript(id, [
        ChatTranscriptTurn(
          role: 'user',
          text: 'hi',
          createdAt: DateTime.utc(2026, 8, 22),
        ),
      ]);
      await store.saveSharedGraph(
        folder.id,
        const ChatEntityGraph(
          nodes: [
            ChatGraphNode(
              id: 'term:queue',
              type: EntityType.term,
              name: 'queue',
            ),
          ],
        ),
      );

      await store.deleteChat(id);

      expect(await store.listChats(), isEmpty);
      expect(
        (await store.loadSharedGraph(folder.id)).nodes.single.name,
        'queue',
      );
    },
  );

  test('IO workspace persists folder membership and shared KV', () async {
    final root = await Directory.systemTemp.createTemp('airo_mind_folders_');
    addTearDown(() => root.delete(recursive: true));
    final store = IoChatWorkspaceStore(root);
    final folder = await store.createFolder('Study');
    final id = await store.createChat(folderId: folder.id);
    await store.saveSharedGraph(
      folder.id,
      const ChatEntityGraph(
        nodes: [
          ChatGraphNode(id: 'term:queue', type: EntityType.term, name: 'queue'),
        ],
      ),
    );

    expect(
      File(
        '${root.path}/${ChatWorkspaceLayout.folderGraphPath(folder.id)}',
      ).existsSync(),
      isTrue,
    );
    final chats = await store.listChats();
    expect(chats.single.folderId, folder.id);
    expect((await store.loadSharedGraph(folder.id)).nodes.single.name, 'queue');

    await store.deleteChat(id);
    expect(await store.listChats(), isEmpty);
    expect(
      Directory(
        '${root.path}/${ChatWorkspaceLayout.chatFolder(id)}',
      ).existsSync(),
      isFalse,
    );
  });

  test('folder plugins persist and survive a chat delete', () async {
    final store = MemoryChatWorkspaceStore();
    final folder = await store.createFolder('Study');
    await store.updateFolder(
      folder.copyWith(pluginIds: const ['draft-diet-plan']),
    );
    final id = await store.createChat(folderId: folder.id);
    await store.deleteChat(id);

    final folders = await store.listFolders();
    expect(folders.single.pluginIds, ['draft-diet-plan']);
  });

  test('IO workspace persists folder plugin ids', () async {
    final root = await Directory.systemTemp.createTemp('airo_mind_plugins_');
    addTearDown(() => root.delete(recursive: true));
    final store = IoChatWorkspaceStore(root);
    final folder = await store.createFolder('Study');
    await store.updateFolder(
      folder.copyWith(pluginIds: const ['lesson-planning-assistant']),
    );

    final reloaded = IoChatWorkspaceStore(root);
    final folders = await reloaded.listFolders();
    expect(folders.single.pluginIds, ['lesson-planning-assistant']);
  });

  for (final kind in ['memory', 'io']) {
    Future<ChatWorkspaceStore> open() async {
      if (kind == 'memory') return MemoryChatWorkspaceStore();
      final root = await Directory.systemTemp.createTemp('airo_mind_meta_');
      addTearDown(() => root.delete(recursive: true));
      return IoChatWorkspaceStore(root);
    }

    ChatTranscriptTurn turn(String text, {String role = 'user', int day = 1}) =>
        ChatTranscriptTurn(
          role: role,
          text: text,
          createdAt: DateTime.utc(2026, 8, day),
        );

    test('$kind: rename, pin and folder do not undo each other', () async {
      final store = await open();
      final folder = await store.createFolder('Trips');
      final id = await store.createChat(folderId: folder.id);
      await store.replaceTranscript(id, [turn('Plan a trip')]);

      await store.renameChat(id, '  Goa  ');
      await store.setChatPinned(id, pinned: true);
      var chat = (await store.listChats()).single;
      expect(chat.title, 'Goa');
      expect(chat.pinned, isTrue);
      expect(chat.folderId, folder.id);

      await store.moveChatToFolder(id, null);
      await store.setChatPinned(id, pinned: false);
      chat = (await store.listChats()).single;
      expect(chat.title, 'Goa');
      expect(chat.pinned, isFalse);
      expect(chat.folderId, isNull);

      await store.renameChat(id, ' ');
      expect((await store.listChats()).single.title, 'Plan a trip');
    });

    test('$kind: deleting a folder keeps its chats', () async {
      final store = await open();
      final gone = await store.createFolder('Old');
      final kept = await store.createFolder('Kept');
      final first = await store.createChat(folderId: gone.id);
      final second = await store.createChat(folderId: kept.id);

      await store.deleteFolder(gone.id);

      expect((await store.listFolders()).map((f) => f.name), ['Kept']);
      final folders = {
        for (final chat in await store.listChats()) chat.id: chat.folderId,
      };
      expect(folders, {first: null, second: kept.id});
    });

    test('$kind: search matches titles and message text', () async {
      final store = await open();
      final byTitle = await store.createChat();
      await store.replaceTranscript(byTitle, [turn('Mango recipes', day: 2)]);
      final byText = await store.createChat();
      await store.replaceTranscript(byText, [
        turn('Fruit ideas'),
        turn('Try a ripe MANGO with lime.', role: 'assistant'),
      ]);
      final other = await store.createChat();
      await store.replaceTranscript(other, [turn('Car service')]);

      final hits = await store.searchChats(' mango ');
      expect(hits.map((chat) => chat.id), [byTitle, byText]);
      expect(hits.last.preview, contains('MANGO with lime'));
      expect(await store.searchChats('  '), isEmpty);
      expect(await store.searchChats('(['), isEmpty);
    });
  }

  test('IO listing shows a rewrite made right after a listing', () async {
    final root = await Directory.systemTemp.createTemp('airo_mind_cache_');
    addTearDown(() => root.delete(recursive: true));
    final store = IoChatWorkspaceStore(root);
    final id = await store.createChat();
    ChatTranscriptTurn turn(String text) => ChatTranscriptTurn(
      role: 'user',
      text: text,
      createdAt: DateTime.utc(2026, 8, 21),
    );
    await store.replaceTranscript(id, [turn('aaaa')]);
    expect((await store.listChats()).single.title, 'aaaa');
    await store.replaceTranscript(id, [turn('bbbb')]);
    expect((await store.listChats()).single.title, 'bbbb');
  });

  test('IO listing survives a damaged chat settings file', () async {
    final root = await Directory.systemTemp.createTemp('airo_mind_torn_');
    addTearDown(() => root.delete(recursive: true));
    final store = IoChatWorkspaceStore(root);
    final id = await store.createChat();
    await File(
      '${root.path}/${ChatWorkspaceLayout.chatMetaPath(id)}',
    ).writeAsString('{"folderId": "x');
    expect((await store.listChats()).single.folderId, isNull);
  });
}
