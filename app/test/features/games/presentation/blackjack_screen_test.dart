import 'package:airo_app/features/games/application/blackjack_notifier.dart';
import 'package:airo_app/features/games/application/card_asset_manager.dart';
import 'package:airo_app/features/games/domain/models/blackjack_model.dart';
import 'package:airo_app/features/games/domain/models/card_model.dart';
import 'package:airo_app/features/games/domain/services/deck_of_cards_service.dart';
import 'package:airo_app/features/games/presentation/screens/blackjack_screen.dart';
import 'package:airo_app/features/games/presentation/widgets/game_controls.dart';
import 'package:airo_app/features/games/presentation/widgets/playing_card_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The Pixel 9, with and without the app's bottom bar, and a short phone.
  for (final size in const [Size(412, 923), Size(412, 843), Size(360, 640)]) {
    testWidgets('both hands stay above the controls at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            blackjackGameProvider.overrideWith((ref) => _DealtGame()),
            cardAssetManagerProvider.overrideWithValue(_BlankCards()),
          ],
          child: const MaterialApp(home: BlackjackScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final controls = tester.getRect(find.byType(GameControls));
      final cards = find.byType(PlayingCardWidget);
      expect(cards, findsNWidgets(4));
      for (var i = 0; i < 4; i++) {
        expect(tester.getRect(cards.at(i)).bottom, lessThan(controls.top));
      }
      expect(tester.getRect(find.text('YOU')).bottom, lessThan(controls.top));
    });
  }
}

CardModel _card(String value) => CardModel(
  code: value,
  image: '',
  images: const CardImages(svg: '', png: ''),
  value: value,
  suit: 'SPADES',
);

class _DealtGame extends BlackjackNotifier {
  _DealtGame() : super(DeckOfCardsService(), const BlackjackSettings());

  @override
  Future<void> startNewGame() async {
    state = BlackjackGame(
      deckId: 'deck',
      playerHand: [_card('10'), _card('6')],
      dealerHand: [_card('KING'), _card('9')],
      playerBalance: 900,
      currentBet: 100,
      status: BlackjackGameStatus.playing,
      remainingCards: 48,
      dealerCardHidden: true,
      canHit: true,
      canStand: true,
      message: 'Your turn',
    );
  }
}

class _BlankCards extends CardAssetManager {
  @override
  Widget buildCardImage({
    required String imageUrl,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
  }) => SizedBox(width: width, height: height);
}
