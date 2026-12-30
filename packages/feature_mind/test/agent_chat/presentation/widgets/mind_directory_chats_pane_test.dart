import 'package:feature_mind/src/agent_chat/domain/models/chat_entity_graph.dart';
import 'package:feature_mind/src/agent_chat/domain/models/chat_transcript_turn.dart';
import 'package:feature_mind/src/agent_chat/presentation/widgets/mind_directory_chats_pane.dart';
import 'package:feature_mind/src/provenance/domain/models/extracted_entity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('groups entities as a directory and lists chats', (tester) async {
    const graph = ChatEntityGraph(
      nodes: [
        ChatGraphNode(
          id: 'organization:niva-bupa',
          type: EntityType.organization,
          name: 'Niva Bupa',
        ),
        ChatGraphNode(
          id: 'identifier:9001001',
          type: EntityType.identifier,
          name: 'Claim 9001001',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MindDirectoryChatsPane(
            directory: graph,
            chats: [
              MindChatRecord(
                id: 'chat-1',
                title: 'Niva Bupa Claim ID 9001001',
                updatedAt: DateTime.utc(2026, 8, 21),
                preview: 'All documents received',
              ),
            ],
            activeChatId: 'chat-1',
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('mind.directory.chats.pane')), findsOneWidget);
    expect(find.text('DIRECTORY'), findsOneWidget);
    expect(find.text('organizations'), findsOneWidget);
    expect(find.text('Niva Bupa'), findsOneWidget);
    expect(find.text('CHATS'), findsOneWidget);
    expect(find.text('Niva Bupa Claim ID 9001001'), findsOneWidget);
  });

  testWidgets('groups chats under a named folder', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MindDirectoryChatsPane(
            directory: ChatEntityGraph.empty,
            folders: const [MindChatFolder(id: 'study', name: 'Study')],
            chats: [
              MindChatRecord(
                id: 'chat-1',
                title: 'Morning routine',
                updatedAt: DateTime.utc(2026, 8, 22),
                folderId: 'study',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('mind.chats.folder.study')), findsOneWidget);
    expect(find.text('Study'), findsOneWidget);
    expect(find.text('Shared knowledge'), findsOneWidget);
    expect(find.text('Morning routine'), findsOneWidget);
  });

  testWidgets('new chat under a folder calls onNewChatInFolder', (
    tester,
  ) async {
    String? createdIn;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MindDirectoryChatsPane(
            directory: ChatEntityGraph.empty,
            folders: const [MindChatFolder(id: 'study', name: 'Study')],
            chats: const [],
            onNewChatInFolder: (id) => createdIn = id,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('mind.chats.folder.study.new')));
    await tester.pumpAndSettle();
    expect(createdIn, 'study');
  });

  testWidgets('dropping a chat on a folder moves it', (tester) async {
    String? movedChat;
    String? movedFolder;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 800,
            child: MindDirectoryChatsPane(
              directory: ChatEntityGraph.empty,
              folders: const [MindChatFolder(id: 'study', name: 'Study')],
              chats: [
                MindChatRecord(
                  id: 'chat-1',
                  title: 'Unfiled chat',
                  updatedAt: DateTime.utc(2026, 8, 22),
                ),
              ],
              onMoveChat: (chatId, folderId) {
                movedChat = chatId;
                movedFolder = folderId;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final chat = tester.getCenter(
      find.byKey(const Key('mind.chats.row.chat-1')),
    );
    final folder = tester.getCenter(
      find.byKey(const Key('mind.chats.folder.study.drop')),
    );
    final gesture = await tester.startGesture(chat);
    await tester.pump();
    await gesture.moveTo(folder);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(movedChat, 'chat-1');
    expect(movedFolder, 'study');
  });

  testWidgets('folder plugin dialog saves attached plugins', (tester) async {
    List<String>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MindDirectoryChatsPane(
            directory: ChatEntityGraph.empty,
            folders: const [MindChatFolder(id: 'study', name: 'Study')],
            chats: const [],
            pluginOptions: const [
              MindFolderPluginOption(
                id: 'draft-diet-plan',
                name: 'Draft diet plan',
                description: 'Meal plans on device',
              ),
            ],
            onSetFolderPlugins: (folderId, pluginIds) => saved = pluginIds,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('mind.chats.folder.study.plugins')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('mind.chats.folder.study.plugin.draft-diet-plan')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('mind.chats.folder.study.plugins.save')),
    );
    await tester.pumpAndSettle();
    expect(saved, ['draft-diet-plan']);
  });

  testWidgets('empty add-ons dialog redirects to browse', (tester) async {
    var browsed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MindDirectoryChatsPane(
            directory: ChatEntityGraph.empty,
            folders: const [MindChatFolder(id: 'study', name: 'Study')],
            chats: const [],
            onSetFolderPlugins: (_, _) {},
            onBrowseAddOns: () => browsed = true,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('mind.chats.folder.study.plugins')));
    await tester.pumpAndSettle();
    expect(find.text('Add-ons for Study'), findsOneWidget);
    expect(find.text('No add-ons installed yet.'), findsOneWidget);
    expect(find.text('Save'), findsNothing);

    await tester.tap(
      find.byKey(const Key('mind.chats.folder.study.addons.browse')),
    );
    await tester.pumpAndSettle();
    expect(browsed, isTrue);
    expect(find.text('Add-ons for Study'), findsNothing);
  });

  testWidgets('remove chat asks before deleting', (tester) async {
    final removed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MindDirectoryChatsPane(
            directory: ChatEntityGraph.empty,
            chats: [
              MindChatRecord(
                id: 'chat-1',
                title: 'hi',
                updatedAt: DateTime.utc(2026, 8, 22),
              ),
            ],
            onRemoveChat: removed.add,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('mind.chats.row.menu.chat-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete chat'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this chat?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mind.chats.remove.cancel')));
    await tester.pumpAndSettle();
    expect(removed, isEmpty);

    await tester.tap(find.byKey(const Key('mind.chats.row.menu.chat-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mind.chats.remove.confirm')));
    await tester.pumpAndSettle();
    expect(removed, ['chat-1']);
  });

  testWidgets('phone list pins, renames, searches and manages folders', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 900);
    addTearDown(tester.view.reset);
    final calls = <String>[];
    final now = DateTime.now();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MindDirectoryChatsPane(
            compact: true,
            directory: ChatEntityGraph.empty,
            folders: const [MindChatFolder(id: 'study', name: 'Study')],
            chats: [
              MindChatRecord(id: 'a', title: 'Newest', updatedAt: now),
              MindChatRecord(
                id: 'b',
                title: 'Favourite',
                updatedAt: now.subtract(const Duration(days: 400)),
                pinned: true,
              ),
              MindChatRecord(
                id: 'c',
                title: 'Ancient',
                updatedAt: now.subtract(const Duration(days: 400)),
              ),
            ],
            onSearch: (query) async => [
              MindChatRecord(id: 'c', title: 'Ancient', updatedAt: now),
            ],
            onTemporaryChat: () => calls.add('temporary'),
            onNewChatInFolder: (id) => calls.add('new in $id'),
            onMoveChat: (id, folder) => calls.add('move $id $folder'),
            onPinChat: (id, pinned) => calls.add('pin $id $pinned'),
            onRenameChat: (id, title) => calls.add('rename $id $title'),
            onRenameFolder: (id, name) => calls.add('folder $id $name'),
            onDeleteFolder: (id) => calls.add('delete $id'),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('DIRECTORY'), findsNothing);
    expect(find.text('Favourite'), findsOneWidget);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Pinned'), lessThan(top('Study')));
    expect(top('Study'), lessThan(top('Today')));
    expect(top('Today'), lessThan(top('Older')));

    Future<void> choose(String menu, String action) async {
      await tester.tap(find.byKey(Key(menu)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    await choose('mind.chats.row.menu.b', 'Unpin');
    await choose('mind.chats.row.menu.a', 'Move to Study');
    await choose('mind.chats.row.menu.a', 'Rename');
    await tester.enterText(
      find.byKey(const Key('mind.chats.rename.name')),
      'X',
    );
    await tester.tap(find.byKey(const Key('mind.chats.rename.create')));
    await tester.pumpAndSettle();
    await choose('mind.chats.folder.study.menu', 'Rename folder');
    await tester.enterText(
      find.byKey(const Key('mind.chats.rename_folder.name')),
      '  ',
    );
    await tester.tap(find.byKey(const Key('mind.chats.rename_folder.create')));
    await tester.pumpAndSettle();
    await choose('mind.chats.folder.study.menu', 'Delete folder');
    await tester.tap(find.byKey(const Key('mind.chats.delete_folder.confirm')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mind.chats.temporary')));
    expect(calls, [
      'pin b false',
      'move a study',
      'rename a X',
      'delete study',
      'temporary',
    ]);

    await tester.enterText(find.byKey(const Key('mind.chats.search')), 'anc');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(find.text('Ancient'), findsOneWidget);
    expect(find.text('Newest'), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byKey(const Key('mind.chats.row.menu.c')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(find.text('Newest'), findsOneWidget);
  });

  test('chat age headings follow calendar days', () {
    final now = DateTime(2026, 12, 29, 0, 30);
    expect(chatAgeLabel(DateTime(2026, 12, 29, 0, 5), now), 'Today');
    expect(chatAgeLabel(DateTime(2026, 12, 28, 23, 55), now), 'Yesterday');
    expect(chatAgeLabel(DateTime(2026, 12, 22), now), 'Previous 7 days');
    expect(chatAgeLabel(DateTime(2026, 12, 21), now), 'Previous 30 days');
    expect(chatAgeLabel(DateTime(2026, 11, 1), now), 'Older');
  });
}
