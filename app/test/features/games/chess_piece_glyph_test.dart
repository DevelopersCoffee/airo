import 'package:airo_app/features/games/domain/models/chess_models.dart';
import 'package:airo_app/features/games/presentation/flame/chess_game.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('chessPieceGlyph', () {
    const whiteBase = {
      PieceType.king: 0x2654,
      PieceType.queen: 0x2655,
      PieceType.rook: 0x2656,
      PieceType.bishop: 0x2657,
      PieceType.knight: 0x2658,
      PieceType.pawn: 0x2659,
    };
    const blackBase = {
      PieceType.king: 0x265A,
      PieceType.queen: 0x265B,
      PieceType.rook: 0x265C,
      PieceType.bishop: 0x265D,
      PieceType.knight: 0x265E,
      PieceType.pawn: 0x265F,
    };

    test('appends VS15 and uses white U+2654..2659 / black U+265A..265F', () {
      for (final type in PieceType.values) {
        final white = chessPieceGlyph(type, ChessColor.white);
        final black = chessPieceGlyph(type, ChessColor.black);

        expect(white.endsWith('\uFE0E'), isTrue, reason: 'white $type');
        expect(black.endsWith('\uFE0E'), isTrue, reason: 'black $type');
        expect(white.runes.first, whiteBase[type], reason: 'white $type');
        expect(black.runes.first, blackBase[type], reason: 'black $type');
      }
    });
  });
}
