import 'dart:async';

import 'package:feature_mind/src/agent_chat/application/assistant_model_preferences.dart';
import 'package:feature_mind/src/agent_chat/data/repositories/chat_workspace_store.dart';
import 'package:feature_mind/src/agent_chat/data/services/assistant_runtime_service.dart';
import 'package:feature_mind/src/agent_chat/data/services/chat_history_store.dart';
import 'package:feature_mind/src/agent_chat/data/services/chat_turn_trace_store.dart';
import 'package:feature_mind/src/agent_chat/domain/models/assistant_runtime_ids.dart';
import 'package:feature_mind/src/agent_chat/domain/models/chat_transcript_turn.dart';
import 'package:feature_mind/src/agent_chat/presentation/screens/chat_screen.dart';
import 'package:feature_mind/src/agent_chat/presentation/screens/model_library_screen.dart';
import 'package:feature_mind/src/agent_chat/presentation/widgets/chat_message_body.dart';
import 'package:feature_mind/src/host/assistant_host_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/fake_assistant_host_adapter.dart';
import '../../../support/gemini_nano_channel.dart';

void main() {
  late MemoryChatWorkspaceStore store;
  late StreamController<String> reply;
  late int modelCalls;

  setUp(() {
    store = MemoryChatWorkspaceStore();
    reply = StreamController<String>();
    modelCalls = 0;
  });

  Future<void> pumpChat(WidgetTester tester, {bool android = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    stubGeminiNanoChannel();
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          assistantHostAdapterProvider.overrideWithValue(
            FakeAssistantHostAdapter(isAndroidHost: android),
          ),
          assistantModelLibraryProvider.overrideWith((ref) async => _library),
          selectedAssistantModelIdProvider.overrideWith((ref) => _Selected()),
        ],
        child: MaterialApp(
          home: ChatScreen(
            workspace: store,
            assistantRuntimeService: AssistantRuntimeService(
              isGeminiNanoSupported: () async => true,
              initializeGeminiNano: () async => true,
              generateGeminiNanoText: (_) async {
                modelCalls++;
                return '{"skill_id":null}';
              },
              generateGeminiNanoStream: (_) => reply.stream,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('agent_chat_input')), text);
    await tester.tap(find.byKey(const Key('agent_chat_send_button')));
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester, String text) async {
    reply.add(text);
    await tester.pump();
    unawaited(reply.close());
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    reply = StreamController<String>();
  }

  Future<void> menu(WidgetTester tester, String key) async {
    await tester.tap(find.byTooltip('More chat options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('sending shows Thinking at once, with no extra model call', (
    tester,
  ) async {
    await pumpChat(tester);
    await send(tester, 'Tell me a joke about cats');
    expect(find.text('Thinking…'), findsOneWidget);
    await finish(tester, 'A purr-fect day.');
    expect(find.text('Thinking…'), findsNothing);
    expect(find.text('A purr-fect day.'), findsOneWidget);
    expect(modelCalls, 0);
  });

  testWidgets('nothing covers the message box when the chat opens', (
    tester,
  ) async {
    await pumpChat(tester, android: true);
    expect(find.byType(SnackBar), findsNothing);
    final input = find.byKey(const Key('agent_chat_input'));
    expect(input.hitTestable(), findsOneWidget);
  });

  testWidgets('a long draft scrolls inside the box above the keyboard', (
    tester,
  ) async {
    await pumpChat(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await tester.enterText(
      find.byKey(const Key('agent_chat_input')),
      List.generate(40, (i) => 'Line $i').join('\n'),
    );
    await tester.pumpAndSettle();

    final input = tester.getRect(find.byKey(const Key('agent_chat_input')));
    final send = find.byKey(const Key('agent_chat_send_button'));
    expect(tester.takeException(), isNull);
    expect(input.height, lessThan(220));
    expect(input.bottom, lessThanOrEqualTo(915 - 340));
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(915 - 340));
    expect(send.hitTestable(), findsOneWidget);
  });

  testWidgets('a reply keeps its width when it finishes', (tester) async {
    final text = 'A long enough sentence to fill the bubble. ' * 6;
    double width() => tester.getSize(find.byType(ChatMessageBody).last).width;
    await pumpChat(tester);
    await send(tester, 'Tell me a joke about cats');
    reply.add(text);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final streaming = width();
    // The details button belongs to a finished reply.
    expect(find.byKey(const Key('agent_chat_metadata_button')), findsNothing);
    await finish(tester, text);

    expect(find.byKey(const Key('agent_chat_metadata_button')), findsOneWidget);
    expect(width(), streaming);
  });

  testWidgets('a copied "Airo:" label never shows', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Which planet is red?');
    for (final partial in ['Ai', 'Airo', 'Airo:']) {
      reply.add(partial);
      await tester.pump();
      expect(find.text('Thinking…'), findsOneWidget);
    }
    await finish(tester, 'Airo: Mars.');
    expect(find.text('Mars.'), findsOneWidget);
    final saved = await store.listChats();
    final turns = await store.loadTranscript(saved.single.id);
    expect(turns.last.text, 'Mars.');
  });

  testWidgets('a reply that is only the word Airo still shows', (tester) async {
    await pumpChat(tester);
    await send(tester, 'What is your name?');
    await finish(tester, 'Airo');
    expect(find.text('Airo'), findsOneWidget);
  });

  testWidgets('a phone can open the chat list and switch chats', (
    tester,
  ) async {
    final id = await store.createChat();
    await store.replaceTranscript(id, [
      ChatTranscriptTurn(
        role: 'user',
        text: 'Older question',
        createdAt: DateTime(2026),
      ),
    ]);
    await pumpChat(tester);
    await send(tester, 'Tell me a joke about cats');
    await finish(tester, 'A purr-fect day.');

    await tester.tap(find.byKey(const Key('agent_chat_chats_button')));
    await tester.pumpAndSettle();
    expect(find.text('Tell me a joke about cats'), findsNWidgets(2));
    await tester.tap(find.byKey(Key('mind.chats.row.$id')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('mind.directory.chats.pane')), findsNothing);
    expect(find.text('Older question'), findsOneWidget);
    expect(find.text('A purr-fect day.'), findsNothing);
    expect(await store.listChats(), hasLength(2));
  });

  testWidgets('new chats are only stored once they are used', (tester) async {
    await pumpChat(tester);
    await tester.tap(find.byTooltip('New chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New chat'));
    await tester.pumpAndSettle();
    expect(await store.listChats(), isEmpty);
  });

  testWidgets('a temporary chat leaves nothing on the device', (tester) async {
    await pumpChat(tester);
    await menu(tester, 'agent_chat_temporary_button');
    expect(find.byKey(const Key('agent_chat_temporary_bar')), findsOneWidget);

    await send(tester, 'Tell me a secret joke');
    await finish(tester, 'Nobody will know.');
    await tester.tap(find.byKey(const Key('agent_chat_temporary_exit')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));

    expect(find.byKey(const Key('agent_chat_temporary_bar')), findsNothing);
    expect(find.text('Nobody will know.'), findsNothing);
    expect(await store.listChats(), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ChatTurnTraceStore.storageKey), isNull);
    expect(
      prefs.getString(ChatHistoryStore.storageKey) ?? '',
      isNot(contains('secret joke')),
    );
  });

  testWidgets('a chat deleted from a temporary chat does not come back', (
    tester,
  ) async {
    await pumpChat(tester);
    await send(tester, 'Tell me a joke about cats');
    await finish(tester, 'A purr-fect day.');
    final id = (await store.listChats()).single.id;
    await menu(tester, 'agent_chat_temporary_button');

    await tester.tap(find.byKey(const Key('agent_chat_chats_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('mind.chats.row.menu.$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mind.chats.remove.confirm')));
    await tester.pumpAndSettle();

    expect(await store.listChats(), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ChatHistoryStore.storageKey), isNull);
  });

  testWidgets('deleting the open chat does not save it again', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Tell me a joke about cats');
    await finish(tester, 'A purr-fect day.');
    final id = (await store.listChats()).single.id;
    await tester.tap(find.byKey(const Key('agent_chat_chats_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('mind.chats.row.menu.$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mind.chats.remove.confirm')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(await store.listChats(), isEmpty);
    expect(find.text('A purr-fect day.'), findsNothing);
  });

  testWidgets('leaving waits until the reply is finished', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Tell me a joke about cats');
    reply.add('Half a');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('New chat'));
    await tester.pump();
    expect(find.text('Wait for this reply to finish first.'), findsOneWidget);
    await finish(tester, 'Half a joke.');
    expect(find.text('Half a joke.'), findsOneWidget);
  });

  testWidgets('a growing reply follows the end until you scroll up', (
    tester,
  ) async {
    await pumpChat(tester);
    await send(tester, 'Tell me a joke about cats');
    final lines = [for (var i = 0; i < 80; i++) 'Line $i of the story.'];
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const Key('agent_chat_message_list')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    for (var i = 5; i <= 60; i += 5) {
      reply.add(lines.take(i).join('\n\n'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(position().extentAfter, lessThan(1));
    }

    await tester.drag(
      find.byKey(const Key('agent_chat_message_list')),
      const Offset(0, 300),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final reading = position().pixels;
    reply.add(lines.join('\n\n'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(position().pixels, reading);
    expect(position().extentAfter, greaterThan(300));

    await tester.tap(find.byKey(const Key('agent_chat_jump_to_latest')));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(position().extentAfter, lessThan(1));
    await finish(tester, lines.join('\n\n'));
  });
}

class _Selected extends SelectedAssistantModelNotifier {
  _Selected() {
    state = geminiNanoAssistantModelId;
  }
}

const _candidate = AssistantModelCandidate(
  id: geminiNanoAssistantModelId,
  name: 'Gemini Nano',
  runtime: 'AICore on-device',
  description: 'System runtime',
  bestFor: [AssistantTask.chat],
  tags: ['Local'],
  privacyLabel: 'Prompt stays on device',
  sizeLabel: 'System managed',
  available: true,
  actionLabel: 'Start',
  local: false,
);

const _library = AssistantModelLibraryState(
  task: AssistantTask.chat,
  deviceLabel: 'Google Pixel 9',
  platformLabel: 'ANDROID',
  candidates: [_candidate],
  recommended: _candidate,
  defaultPackages: {},
);
