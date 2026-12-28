import 'package:app21/chess_game.dart';
import 'package:app21/chess_game_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void play(LocalChessGame game, List<String> moves) {
  for (final move in moves) {
    expect(game.move(move.substring(0, 2), move.substring(2, 4)), isTrue,
        reason: move);
  }
}

void main() {
  test('Legal starting moves, turn and pin: an illegal move changes nothing',
      () {
    final game = LocalChessGame();
    expect(game.legal.length, 20);
    final before = game.fen;
    expect(game.move('a7', 'a6'), isFalse);
    expect(game.move('e2', 'e5'), isFalse);
    expect(game.fen, before);
    expect(game.ply, 0);
    play(game, ['e2e4']);
    expect(game.whiteTurn, isFalse);
    expect(game.pieceAt('e4'), (name: 'p', white: true));
    expect(game.pieceAt('e2'), isNull);
    final pinned = LocalChessGame.fromFen('4r1k1/8/8/8/8/8/4R3/4K3 w - - 0 1');
    expect(pinned.move('e2', 'd2'), isFalse);
    expect(pinned.movesFrom('e2').map((m) => m.to), contains('e8'));
  });

  test('Check and Fool’s mate, terminal board cannot move', () {
    final checked = LocalChessGame.fromFen('4r1k1/8/8/8/8/8/8/4K3 w - - 0 1');
    expect(checked.checked, isTrue);
    expect(checked.finished, isFalse);
    final game = LocalChessGame();
    play(game, ['f2f3', 'e7e5', 'g2g4', 'd8h4']);
    expect(game.checked, isTrue);
    expect(game.result, ChessResult.checkmate);
    expect(game.whiteWinner, isFalse);
    expect(game.legal, isEmpty);
    final before = game.fen;
    expect(game.move('e2', 'e3'), isFalse);
    expect(game.fen, before);
  });

  test('Stalemate and insufficient material are distinct draws', () {
    final stalemate = LocalChessGame.fromFen('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1');
    expect(stalemate.result, ChessResult.stalemate);
    expect(stalemate.whiteWinner, isNull);
    final material = LocalChessGame.fromFen('7k/8/8/8/8/8/K7/8 w - - 0 1');
    expect(material.result, ChessResult.material);
    expect(material.legal, isEmpty);
  });

  test('Both castling sides move both pieces; attacked transit is illegal', () {
    final game = LocalChessGame.fromFen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
    play(game, ['e1g1', 'e8c8']);
    expect(game.pieceAt('g1'), (name: 'k', white: true));
    expect(game.pieceAt('f1'), (name: 'r', white: true));
    expect(game.pieceAt('c8'), (name: 'k', white: false));
    expect(game.pieceAt('d8'), (name: 'r', white: false));
    expect(game.pieceAt('e1'), isNull);
    expect(game.pieceAt('a8'), isNull);
    final attacked = LocalChessGame.fromFen('4kr2/8/8/8/8/8/8/4K2R w K - 0 1');
    expect(attacked.move('e1', 'g1'), isFalse);
  });

  test('En passant removes the actual pawn; expires and must not expose king',
      () {
    final game = LocalChessGame();
    play(game, ['e2e4', 'a7a6', 'e4e5', 'd7d5', 'e5d6']);
    expect(game.pieceAt('d6'), (name: 'p', white: true));
    expect(game.pieceAt('d5'), isNull);
    final late = LocalChessGame();
    play(late, ['e2e4', 'a7a6', 'e4e5', 'd7d5', 'h2h3', 'a6a5']);
    expect(late.move('e5', 'd6'), isFalse);
    final pinned = LocalChessGame.fromFen('k3r3/8/8/3pP3/8/8/8/4K3 w - d6 0 2');
    expect(pinned.move('e5', 'd6'), isFalse);
  });

  test('Four promotions; no silent queen and underpromotion is real', () {
    final game = LocalChessGame.fromFen('7k/P7/8/8/8/8/8/7K w - - 0 1');
    expect(game.movesFrom('a7').map((m) => m.promotion),
        unorderedEquals(['q', 'r', 'b', 'n']));
    expect(game.move('a7', 'a8'), isFalse);
    expect(game.move('a7', 'a8', promotion: 'k'), isFalse);
    expect(game.move('a7', 'a8', promotion: 'n'), isTrue);
    expect(game.pieceAt('a8'), (name: 'n', white: true));
    expect(game.result, ChessResult.material);
  });

  test('Threefold repetition considers only legal en passant rights', () {
    final start = LocalChessGame();
    final round = ['g1f3', 'g8f6', 'f3g1', 'f6g8'];
    play(start, [...round, ...round]);
    expect(start.result, ChessResult.repetition);
    final unavailable = LocalChessGame();
    play(unavailable, [
      'e2e4',
      'g8f6',
      'g1f3',
      'f6g8',
      'f3g1',
      'g8f6',
      'g1f3',
      'f6g8',
      'f3g1'
    ]);
    expect(unavailable.result, ChessResult.repetition);
    final available =
        LocalChessGame.fromFen('4k1n1/8/8/3pP3/8/8/8/4K1N1 w - d6 0 2');
    play(available, [...round, ...round]);
    expect(available.result, ChessResult.playing);
  });

  test('50-move limit; checkmate takes precedence', () {
    final game = LocalChessGame.fromFen('7k/8/8/8/8/8/8/KR6 w - - 99 50');
    play(game, ['b1b2']);
    expect(game.result, ChessResult.fiftyMoves);
    final mate = LocalChessGame.fromFen('7k/8/5KQ1/8/8/8/8/8 w - - 99 50');
    play(mate, ['g6g7']);
    expect(mate.result, ChessResult.checkmate);
    expect(mate.whiteWinner, isTrue);
  });

  testWidgets('375px: legal moves, turn, board flip and confirmed restart',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ChessGamePage()));
    Finder sq(String name) => find.byKey(ValueKey('chess-$name'));
    expect(find.text('Ход белых'), findsOneWidget);
    final old = tester.getCenter(sq('a1'));
    await tester.tap(sq('e2'));
    await tester.pump();
    await tester.tap(sq('e5')); // illegal
    await tester.pump();
    expect(find.text('Ход белых'), findsOneWidget);
    await tester.tap(sq('e2'));
    await tester.pump();
    await tester.tap(sq('e4'));
    await tester.pump();
    expect(find.text('Ход чёрных'), findsOneWidget);
    final flip = find.byKey(const ValueKey('chess-flip'));
    await tester.ensureVisible(flip);
    await tester.tap(flip);
    await tester.pumpAndSettle();
    expect(tester.getCenter(sq('a1')).dy, lessThan(old.dy));
    final restart = find.byKey(const ValueKey('chess-new'));
    await tester.ensureVisible(restart);
    await tester.tap(restart);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Продолжить игру'));
    await tester.pumpAndSettle();
    final status = find.byKey(const ValueKey('chess-status'));
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(status, -200, scrollable: scroll);
    await tester.pumpAndSettle();
    expect(find.text('Ход чёрных').hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(restart, 200, scrollable: scroll);
    await tester.pumpAndSettle();
    expect(restart.hitTestable(), findsOneWidget);
    await tester.tap(restart);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать заново'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(status, -200, scrollable: scroll);
    await tester.pumpAndSettle();
    expect(find.text('Ход белых').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Promotion sheet: cancel preserves turn, knight finishes draw',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: ChessGamePage(
      initialFen: '7k/P7/8/8/8/8/8/7K w - - 0 1',
    )));
    Finder sq(String name) => find.byKey(ValueKey('chess-$name'));
    await tester.tap(sq('a7'));
    await tester.pump();
    await tester.tap(sq('a8'));
    await tester.pumpAndSettle();
    expect(find.text('Превращение пешки'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(find.text('Ход белых'), findsOneWidget);
    await tester.tap(sq('a8'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chess-promote-n')));
    await tester.pumpAndSettle();
    expect(find.text('Ничья · Недостаточно фигур для мата'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
