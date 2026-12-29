import 'package:feature_mind/src/agent_chat/presentation/widgets/chat_message_body.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget body(
    String text, {
    bool streaming = true,
    bool reduceMotion = false,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(
        body: ChatMessageBody(
          text: text,
          color: Colors.black,
          onCopyCode: _ignore,
          streaming: streaming,
        ),
      ),
    ),
  );

  String shown(WidgetTester tester) => tester
      .widgetList<RichText>(find.byType(RichText))
      .map((widget) => widget.text.toPlainText())
      .join();

  testWidgets('new text flows in instead of jumping', (tester) async {
    final text = 'word ' * 40;
    await tester.pumpWidget(body(text));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    final early = shown(tester).length;
    await tester.pump(const Duration(milliseconds: 100));
    final later = shown(tester).length;
    expect(early, lessThan(text.length));
    expect(later, greaterThan(early));
    await tester.pumpAndSettle();
    expect(shown(tester), text);
  });

  testWidgets('shows everything at once when motion is reduced', (
    tester,
  ) async {
    await tester.pumpWidget(body('All of it', reduceMotion: true));
    expect(shown(tester), 'All of it');
  });

  testWidgets('a finished paragraph is not built again', (tester) async {
    await tester.pumpWidget(body('First.\n\nSecond', reduceMotion: true));
    final first = tester.widget(find.byType(Text).first);
    await tester.pumpWidget(body('First.\n\nSecond grows', reduceMotion: true));
    expect(tester.widget(find.byType(Text).first), same(first));
    expect(shown(tester), 'First.\nSecond grows');
  });

  testWidgets('a replaced reply shows straight away', (tester) async {
    await tester.pumpWidget(body('Something long being written'));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(body('Blocked.'));
    expect(shown(tester), 'Blocked.');
  });

  testWidgets('code and bold look right before they are closed', (
    tester,
  ) async {
    await tester.pumpWidget(
      body('**Head\n\n```dart\nfinal a = 1;', reduceMotion: true),
    );
    expect(find.text('dart'), findsOneWidget);
    expect(shown(tester), isNot(contains('```')));
    await tester.pumpWidget(body('Say **Hea', reduceMotion: true));
    expect(shown(tester), 'Say Hea');
  });

  testWidgets('a finished reply is one selectable text', (tester) async {
    await tester.pumpWidget(body('One.\n\nTwo.', streaming: false));
    expect(find.byType(SelectableText), findsOneWidget);
  });

  testWidgets('finishing does not change the height', (tester) async {
    const text = 'One.\n\nTwo **bold**.\n\n\nThree.';
    await tester.pumpWidget(body(text, reduceMotion: true));
    final writing = tester.getSize(find.byType(ChatMessageBody)).height;
    await tester.pumpWidget(body(text, streaming: false));
    expect(tester.getSize(find.byType(ChatMessageBody)).height, writing);
  });
}

void _ignore(String _) {}
