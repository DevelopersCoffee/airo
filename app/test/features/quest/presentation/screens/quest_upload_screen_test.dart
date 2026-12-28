import 'package:airo_app/features/quest/presentation/screens/quest_upload_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap({required bool forImage}) => ProviderScope(
    child: MaterialApp(home: QuestUploadScreen(forImage: forImage)),
  );

  testWidgets('Ask Image asks only for a picture', (tester) async {
    await tester.pumpWidget(wrap(forImage: true));

    expect(find.text('Ask Image'), findsOneWidget);
    expect(find.text('Choose picture'), findsOneWidget);
    expect(find.text('New Quest'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    final ask = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Ask about it'),
    );
    expect(ask.onPressed, isNull, reason: 'No picture has been chosen yet.');
  });

  testWidgets('a new quest keeps the full form', (tester) async {
    await tester.pumpWidget(wrap(forImage: false));

    expect(find.text('New Quest'), findsOneWidget);
    expect(find.text('Select Files'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });
}
