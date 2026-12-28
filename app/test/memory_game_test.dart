import 'dart:math';

import 'package:app21/memory_game.dart';
import 'package:app21/memory_game_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Колода 4×4 содержит ровно по два каждого символа', () {
    final deck = shuffledMemoryDeck(Random(19));
    expect(deck, hasLength(16));
    expect(deck.toSet(), MemorySymbol.values.toSet());
    for (final symbol in MemorySymbol.values) {
      expect(deck.where((card) => card == symbol), hasLength(2));
    }
    expect(shuffledMemoryDeck(Random(19)), deck);
    expect(() => MemoryRound(deck.take(15)), throwsArgumentError);
    expect(() => MemoryRound(List.filled(16, MemorySymbol.circle)),
        throwsArgumentError);
    final round = MemoryRound(deck);
    expect(() => round.deck[0] = MemorySymbol.circle, throwsUnsupportedError);
  });

  test('Неверная пара блокирует третий выбор и считает один ход', () {
    final deck = [...MemorySymbol.values, ...MemorySymbol.values];
    final round = MemoryRound(deck);
    expect(round.flip(-1), MemoryFlip.ignored);
    expect(round.flip(16), MemoryFlip.ignored);
    expect(round.flip(0), MemoryFlip.first);
    expect(round.flip(0), MemoryFlip.ignored);
    expect(round.moves, 0);
    expect(round.flip(1), MemoryFlip.mismatch);
    expect(round.moves, 1);
    expect(round.faceUp(0), isTrue);
    expect(round.faceUp(1), isTrue);
    expect(round.flip(2), MemoryFlip.ignored);
    expect(round.waitingOnMismatch, isTrue);
    round.concealMismatch();
    expect(round.faceUp(0), isFalse);
    expect(round.faceUp(1), isFalse);
    expect(round.pairs, 0);
    expect(round.flip(0), MemoryFlip.first);
    expect(round.flip(8), MemoryFlip.pair);
    expect(round.pairs, 1);
    expect(round.moves, 2);
    round.concealMismatch();
    expect(round.isMatched(0), isTrue);
    expect(round.faceUp(8), isTrue);
    expect(round.flip(8), MemoryFlip.ignored);
  });

  test('Все восемь пар остаются открыты; завершение не меняет счёт', () {
    final round = MemoryRound([...MemorySymbol.values, ...MemorySymbol.values]);
    for (var i = 0; i < 8; i++) {
      expect(round.flip(i), MemoryFlip.first);
      expect(round.flip(i + 8), MemoryFlip.pair);
    }
    expect(round.complete, isTrue);
    expect(round.pairs, 8);
    expect(round.moves, 8);
    expect(round.flip(0), MemoryFlip.ignored);
    expect(round.moves, 8);
  });

  Finder card(int index) => find.byKey(ValueKey('memory-card-$index'));
  Finder closed(int index) =>
      find.descendant(of: card(index), matching: find.text('?'));

  Future<void> start(WidgetTester tester, int seed) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester
        .pumpWidget(MaterialApp(home: MemoryGamePage(random: Random(seed))));
    await tester.pump();
  }

  Future<void> tapCard(WidgetTester tester, int index) async {
    await tester.ensureVisible(card(index));
    await tester.pump();
    await tester.tap(card(index), warnIfMissed: false);
    await tester.pump();
  }

  testWidgets('375 px: закрытые карточки, блокировка, скрытие и рестарт',
      (tester) async {
    const seed = 41;
    final deck = shuffledMemoryDeck(Random(seed));
    final other = deck.indexWhere((symbol) => symbol != deck.first);
    final third =
        List.generate(16, (i) => i).firstWhere((i) => i != 0 && i != other);
    await start(tester, seed);
    final semantics = tester.ensureSemantics();
    try {
      expect(find.text('Найдено пар: 0/8'), findsOneWidget);
      expect(find.text('Ходы: 0'), findsOneWidget);
      expect(find.bySemanticsLabel('Карточка 1, закрыта'), findsOneWidget);
      expect(find.text('?'), findsNWidgets(16));
      await tapCard(tester, 0);
      expect(closed(0), findsNothing);
      expect(find.bySemanticsLabel('Карточка 1, ${deck.first.label}, открыта'),
          findsOneWidget);
      await tapCard(tester, other);
      expect(find.text('Ходы: 1'), findsOneWidget);
      expect(closed(other), findsNothing);
      await tapCard(tester, third);
      expect(closed(third), findsOneWidget);
      await tester.pump(memoryMismatchDelay);
      expect(closed(0), findsOneWidget);
      expect(closed(other), findsOneWidget);
      expect(find.text('Ходы: 1'), findsOneWidget);

      await tapCard(tester, 0);
      await tapCard(tester, other);
      expect(find.text('Ходы: 2'), findsOneWidget);
      final restart = find.text('Новая игра');
      await tester.ensureVisible(restart);
      await tester.pump();
      await tester.tap(restart);
      await tester.pump();
      expect(find.text('Ходы: 0'), findsOneWidget);
      await tester.pump(memoryMismatchDelay);
      expect(find.text('?'), findsNWidgets(16));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Смена жизненного цикла и закрытие экрана отменяют ожидание',
      (tester) async {
    const seed = 9;
    final deck = shuffledMemoryDeck(Random(seed));
    final second = deck.indexWhere((symbol) => symbol != deck.first);
    await start(tester, seed);
    await tapCard(tester, 0);
    await tapCard(tester, second);
    expect(closed(0), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(closed(0), findsOneWidget);
    expect(closed(second), findsOneWidget);
    expect(find.text('Ходы: 1'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tapCard(tester, 0);
    await tapCard(tester, second);
    expect(closed(0), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(memoryMismatchDelay);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Победа показана на экране без начислений', (tester) async {
    const seed = 20;
    final deck = shuffledMemoryDeck(Random(seed));
    await start(tester, seed);
    for (final symbol in MemorySymbol.values) {
      final indices =
          List.generate(16, (i) => i).where((i) => deck[i] == symbol).toList();
      await tapCard(tester, indices.first);
      await tapCard(tester, indices.last);
    }
    expect(find.text('Найдено пар: 8/8'), findsOneWidget);
    expect(find.text('Ходы: 8'), findsOneWidget);
    expect(find.text('Все пары найдены! Ходов: 8.'), findsOneWidget);
    expect(find.text('Результат не влияет на XP и валюту персонажа.'),
        findsOneWidget);
    expect(find.text('?'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
