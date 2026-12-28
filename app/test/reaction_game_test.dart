import 'dart:math';

import 'package:app21/reaction_engine.dart';
import 'package:app21/reaction_game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Random wait stays inside inclusive bounds', () {
    final low = ReactionEngine(nowMicros: () => 0, nextInt: (_) => 0);
    final high = ReactionEngine(nowMicros: () => 0, nextInt: (n) => n - 1);
    expect(low.startRound().inMilliseconds, ReactionEngine.minWaitMs);
    expect(high.startRound().inMilliseconds, ReactionEngine.maxWaitMs);
    final engine =
        ReactionEngine(nowMicros: () => 0, nextInt: Random(17).nextInt);
    for (var i = 0; i < 100; i++) {
      expect(engine.startRound().inMilliseconds,
          inInclusiveRange(ReactionEngine.minWaitMs, ReactionEngine.maxWaitMs));
      expect(engine.interrupt(), isTrue);
    }
    expect(engine.phase, ReactionPhase.interrupted);
    expect(engine.resultMs, isNull);
  });

  test('Premature input and a stale frame cannot create a score', () {
    var now = 0;
    final engine = ReactionEngine(nowMicros: () => now, nextInt: (_) => 0);
    engine.startRound();
    expect(engine.tap(), isTrue);
    expect(engine.phase, ReactionPhase.falseStart);
    expect(engine.resultMs, isNull);
    expect(engine.prepareCue(), isFalse);
    engine.startRound();
    expect(engine.prepareCue(), isTrue);
    now = 100000;
    expect(engine.tap(), isTrue);
    expect(engine.markCueVisible(), isFalse);
    expect(engine.phase, ReactionPhase.falseStart);
    expect(engine.resultMs, isNull);
  });

  test('Reaction only measures from the visible cue and stops once', () {
    var now = 0;
    final engine = ReactionEngine(nowMicros: () => now, nextInt: (_) => 0);
    engine.startRound();
    now = 1500000;
    expect(engine.prepareCue(), isTrue);
    now = 1600000; // the animation/render was delayed.
    expect(engine.markCueVisible(), isTrue);
    now = 1834567;
    expect(engine.tap(), isTrue);
    expect(engine.phase, ReactionPhase.result);
    expect(engine.resultMs, 234);
    now += 900000;
    expect(engine.tap(), isFalse);
    expect(engine.resultMs, 234);
    engine.startRound();
    expect(engine.resultMs, isNull);
    engine.prepareCue();
    engine.markCueVisible();
    expect(engine.interrupt(), isTrue);
    expect(engine.tap(), isFalse);
    expect(engine.resultMs, isNull);
  });

  testWidgets(
      'False start cancels delay; repeat displays measured milliseconds',
      (tester) async {
    var now = 0;
    await tester.pumpWidget(MaterialApp(
        home: ReactionGamePage(nowMicros: () => now, nextInt: (_) => 0)));
    final pad = find.byKey(const ValueKey('reaction-pad'));
    await tester.tap(pad);
    await tester.pump();
    expect(find.text('Жди сигнала'), findsOneWidget);
    await tester
        .pump(const Duration(milliseconds: ReactionEngine.minWaitMs - 1));
    expect(find.text('ЖМИ!'), findsNothing);
    await tester.tap(pad);
    await tester.pump();
    expect(find.text('Слишком рано! Это ложный старт.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('ЖМИ!'), findsNothing);

    await tester.tap(pad);
    await tester.pump();
    now = 1000000;
    await tester.pump(const Duration(milliseconds: ReactionEngine.minWaitMs));
    await tester.pump();
    expect(find.text('ЖМИ!'), findsOneWidget);
    now += 235000;
    await tester.tap(pad);
    await tester.pump();
    expect(find.text('Реакция: 235 мс'), findsOneWidget);
    expect(find.text('Ещё раз'), findsOneWidget);
  });

  testWidgets(
      'Background interrupts active rounds, dispose cancels pending timer',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ReactionGamePage(nowMicros: () => 0, nextInt: (_) => 0)));
    final pad = find.byKey(const ValueKey('reaction-pad'));
    await tester.tap(pad);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('Раунд прерван. Начни заново.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('ЖМИ!'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.tap(pad);
    await tester.pump();
    expect(find.text('Жди сигнала'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });
}
