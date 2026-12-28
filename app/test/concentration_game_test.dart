import 'dart:math';

import 'package:app21/concentration_game.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Every distinct word/ink pair occurs exactly once', () {
    final session = ConcentrationSession(Random(21));
    expect(session.total, 12);
    expect(session.prompts.every((p) => p.word != p.ink), isTrue);
    expect(session.prompts.map((p) => (p.word, p.ink)).toSet(), hasLength(12));
    expect(session.prompts.map((p) => p.ink).toSet(),
        ConcentrationColor.values.toSet());
    expect(session.next(), isFalse);
    expect(session.answered, 0);
  });

  test('Session locks answers, advances explicitly, computes accuracy', () {
    final session = ConcentrationSession(Random(7));
    for (var i = 0; i < session.total; i++) {
      final prompt = session.prompt;
      final choice = i.isEven ? prompt.ink : prompt.word;
      expect(session.answer(choice), isTrue);
      expect(session.answer(prompt.ink), isFalse);
      expect(session.answered, i + 1);
      expect(session.round, i + 1);
      expect(session.next(), i < session.total - 1);
    }
    expect(session.finished, isTrue);
    expect(session.correct, 6);
    expect(session.accuracyPercent, 50);
    expect(session.answer(session.prompt.ink), isFalse);
    expect(session.next(), isFalse);
    session.markAssisted();
    expect(session.assisted, isTrue);
  });

  testWidgets('Labeled choice and explicit next, hint, result, restart',
      (tester) async {
    const seed = 21;
    final reference = ConcentrationSession(Random(seed));
    await tester
        .pumpWidget(const MaterialApp(home: ConcentrationGamePage(seed: seed)));
    final hint = find.text('Текстовая подсказка цвета');
    expect(hint, findsOneWidget);
    await tester.tap(hint);
    await tester.pump();
    expect(
        find.byKey(const ValueKey('concentration-color-hint')), findsOneWidget);
    for (var i = 0; i < reference.total; i++) {
      final answer = find
          .byKey(ValueKey('concentration-answer-${reference.prompt.ink.name}'));
      await tester.scrollUntilVisible(answer, 150);
      await tester.tap(answer);
      await tester.pump();
      reference.answer(reference.prompt.ink);
      if (!reference.finished) {
        expect(tester.widget<OutlinedButton>(answer).onPressed, isNull);
        final next = find.byKey(const ValueKey('concentration-next'));
        await tester.scrollUntilVisible(next, 150);
        await tester.tap(next);
        await tester.pump();
        reference.next();
      }
    }
    await tester.scrollUntilVisible(find.text('Сессия завершена'), 150);
    expect(find.text('Сессия завершена'), findsOneWidget);
    expect(find.text('Верные ответы: 12/12'), findsOneWidget);
    expect(find.text('Точность: 100%'), findsOneWidget);
    expect(find.text('Тренировочный результат с текстовой подсказкой.'),
        findsOneWidget);
    final restart = find.byKey(const ValueKey('concentration-restart'));
    await tester.scrollUntilVisible(restart, 150);
    await tester.tap(restart);
    await tester.pump();
    expect(find.text('Ответов: 0/12 · Верно: 0'), findsOneWidget);
    expect(find.text('Сессия завершена'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
