import 'package:airo_app/features/coins/presentation/widgets/ask_coins_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildSubject({
    bool isPro = true,
    void Function(String)? onSearch,
    VoidCallback? onUpgradeTapped,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: AskCoinsCard(
            isPro: isPro,
            onSearch: onSearch,
            onUpgradeTapped: onUpgradeTapped,
          ),
        ),
      ),
    );
  }

  testWidgets('renders Ask Coins card with trust badge and split placeholder', (tester) async {
    await tester.pumpWidget(buildSubject());

    expect(find.text('Ask Coins'), findsOneWidget);
    expect(find.text('On-device AI'), findsOneWidget);
    expect(find.text('Pizza 420 split with Alex'), findsOneWidget);
    expect(find.text('Split a bill'), findsOneWidget);
    expect(find.text('Add an expense'), findsOneWidget);
    expect(find.text('Search transactions'), findsOneWidget);
  });

  testWidgets('shows Pro badge when isPro is false and invokes upgrade callback', (tester) async {
    var upgradeTapped = false;
    await tester.pumpWidget(
      buildSubject(
        isPro: false,
        onUpgradeTapped: () => upgradeTapped = true,
      ),
    );

    expect(find.text('PRO'), findsOneWidget);
    await tester.tap(find.text('PRO'));
    expect(upgradeTapped, isTrue);
  });

  testWidgets('routes expense and split utterances to draft callback', (tester) async {
    var draftProduced = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AskCoinsCard(
            onDraftExpense: (draft) {
              draftProduced = true;
              expect(draft.description, 'Pizza');
              expect(draft.amountCents, 42000);
            },
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('coins_quick_add_field')),
      'Pizza 420 split with Alex',
    );
    await tester.tap(find.byKey(const ValueKey('ask_coins_submit_button')));
    await tester.pump();
    expect(draftProduced, isTrue);
  });

  testWidgets('routes search utterances to onSearch callback with honest loading', (tester) async {
    String? searchedQuery;
    await tester.pumpWidget(
      buildSubject(
        onSearch: (q) => searchedQuery = q,
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('coins_quick_add_field')),
      'How much did I spend on groceries',
    );
    await tester.tap(find.byKey(const ValueKey('ask_coins_submit_button')));
    await tester.pump(); // Start loading
    expect(find.text('Reading locally... a few seconds'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 350));
    expect(searchedQuery, 'How much did I spend on groceries');

    expect(searchedQuery, 'How much did I spend on groceries');
  });

  testWidgets('unrecognized utterance displays helpful guidance with suggestion chips', (tester) async {
    await tester.pumpWidget(buildSubject());

    await tester.enterText(
      find.byKey(const ValueKey('coins_quick_add_field')),
      'Hello world foo bar',
    );
    await tester.tap(find.byKey(const ValueKey('ask_coins_submit_button')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.text("Coins couldn't parse that amount. Try an example:"), findsOneWidget);
  });

  testWidgets('tapping suggestion chip populates and submits utterance', (tester) async {
    String? searched;
    await tester.pumpWidget(
      buildSubject(onSearch: (q) => searched = q),
    );

    await tester.tap(find.byKey(const ValueKey('ask_coins_chip_Search transactions')));
    await tester.pump(const Duration(milliseconds: 350));

    expect(searched, contains('How much did I spend on groceries'));
  });
}
