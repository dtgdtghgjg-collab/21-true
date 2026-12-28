import 'dart:math';

import 'package:app21/logic_puzzle_page.dart';
import 'package:app21/slide_puzzle.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

bool _hasEvenParity(List<int> tiles) {
  final values = tiles.where((tile) => tile != 0).toList();
  var inversions = 0;
  for (var i = 0; i < values.length; i++) {
    for (var j = i + 1; j < values.length; j++) {
      if (values[i] > values[j]) inversions++;
    }
  }
  return inversions.isEven;
}

void main() {
  test('legal shuffles are permutations, reachable and never already solved',
      () {
    for (var seed = 0; seed < 100; seed++) {
      final puzzle = SlidePuzzle.shuffled(random: Random(seed));
      expect(puzzle.tiles.toSet(), {0, 1, 2, 3, 4, 5, 6, 7, 8});
      expect(puzzle.emptyIndex, inInclusiveRange(0, 8));
      expect(_hasEvenParity(puzzle.tiles), isTrue);
      expect(puzzle.isSolved, isFalse);
      expect(puzzle.moves, 0);
      expect(SlidePuzzle.fromTiles(puzzle.tiles).tiles, puzzle.tiles);
    }
    expect(SlidePuzzle.shuffled(random: Random(0), steps: 1).isSolved, isFalse);
    expect(() => SlidePuzzle.shuffled(steps: 0), throwsArgumentError);
  });

  test('illegal, row-wrap and post-win moves leave session untouched', () {
    final p = SlidePuzzle.fromTiles([1, 2, 0, 4, 5, 3, 7, 8, 6]);
    expect(p.canMove(3), isFalse); // end of row cannot wrap to next row
    expect(p.canMove(-1), isFalse);
    expect(p.canMove(9), isFalse);
    expect(p.move(3), same(p));
    expect(p.move(2), same(p));
    final next = p.move(5);
    expect(next.tiles, [1, 2, 3, 4, 5, 0, 7, 8, 6]);
    expect(next.moves, 1);
    expect(p.moves, 0);
    final won = next.move(8);
    expect(won.isSolved, isTrue);
    expect(won.moves, 2);
    expect(won.move(7), same(won));
  });

  test('invalid and unsolvable inputs rejected; tile snapshots immutable', () {
    expect(() => SlidePuzzle.fromTiles([1, 1, 0]), throwsArgumentError);
    expect(() => SlidePuzzle.fromTiles([2, 1, 3, 4, 5, 6, 7, 8, 0]),
        throwsArgumentError);
    final source = [1, 2, 3, 4, 5, 6, 7, 0, 8];
    final puzzle = SlidePuzzle.fromTiles(source);
    source[0] = 8;
    expect(puzzle.tiles.first, 1);
    expect(() => puzzle.tiles[0] = 8, throwsUnsupportedError);
  });

  testWidgets(
      '375px logic page wins in one legal move and replays without data',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(MaterialApp(
        home: LogicPuzzlePage(
          newPuzzle: () => SlidePuzzle.fromTiles([1, 2, 3, 4, 5, 6, 7, 0, 8]),
        ),
      ));
      expect(find.text('Ходы: 0'), findsOneWidget);
      expect(find.bySemanticsLabel('Пустая клетка'), findsOneWidget);
      final illegal = tester
          .widget<FilledButton>(find.byKey(const ValueKey('logic-tile-1')));
      expect(illegal.onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('logic-tile-8')));
      await tester.pumpAndSettle();
      expect(find.text('Ходы: 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('logic-won')), findsOneWidget);
      expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('logic-tile-8')))
              .onPressed,
          isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('logic-replay')));
      await tester.tap(find.byKey(const ValueKey('logic-replay')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('logic-won')), findsNothing);
      expect(find.text('Ходы: 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
