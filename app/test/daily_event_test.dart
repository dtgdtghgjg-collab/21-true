import 'dart:io';

import 'package:app21/daily_event_card.dart';
import 'package:app21/daily_event_service.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory folder;
  late Database db;
  final today = DateTime(2027, 3, 10, 9);
  final day = dayKey(today);

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-daily-event-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });

  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  int neverDraw(int _) => throw StateError('This day must not reroll.');

  test('Concurrent first openings draw once, definition persists after restart',
      () async {
    final values = [0, 2], bounds = <int>[];
    int draw(int upper) {
      bounds.add(upper);
      return values.removeAt(0);
    }

    final states = await Future.wait([
      ensureDailyEvent(db, at: today, nextInt: draw),
      ensureDailyEvent(db, at: today, nextInt: draw),
    ]);
    expect(bounds, [10, 4]);
    expect(states.every((state) => state.enabled), isTrue);
    expect(states.map((state) => state.roll!.eventKey).toSet(),
        {'small_discovery'});
    expect(states.first.roll!.definition!.title, 'Маленькое открытие');
    expect(states.first.roll!.status, DailyEventStatus.offered);
    expect(await db.query('daily_event_rolls'), hasLength(1));
    expect(await db.query('daily_event_open_guard'), hasLength(1));

    final firstStamp = states.first.roll!.rolledAt;
    await db.close();
    db = await openJournal();
    final restarted = await ensureDailyEvent(db,
        at: today.add(const Duration(hours: 3)), nextInt: neverDraw);
    expect(restarted.roll!.eventKey, 'small_discovery');
    expect(restarted.roll!.rolledAt, firstStamp);
  });

  test('Exactly one of ten RNG chance outcomes offers; missed days not filled',
      () async {
    var offered = 0;
    for (var index = 0; index < 10; index++) {
      final date = DateTime(2027, 1, index + 1, 8);
      final result = await ensureDailyEvent(db,
          at: date, nextInt: (upper) => upper == 10 ? index : 0);
      if (result.roll!.status == DailyEventStatus.offered) {
        offered++;
      } else {
        expect(result.roll!.status, DailyEventStatus.notOffered);
        expect(result.roll!.eventKey, isNull);
      }
    }
    expect(offered, 1);
    // Opening later in the month must not draw for any missed dates.
    await ensureDailyEvent(db, at: DateTime(2027, 1, 20, 8), nextInt: (_) => 9);
    final days =
        (await db.query('daily_event_rolls', columns: ['day'], orderBy: 'day'))
            .map((row) => row['day'])
            .toList();
    expect(days, hasLength(11));
    expect(days, isNot(contains('2027-01-11')));
    expect(days.last, '2027-01-20');
    expect(await db.query('daily_event_open_guard'), hasLength(11));
  });

  test('Opt-out and toggles cannot create a fresh chance on the same day',
      () async {
    await setDailyEventsEnabled(db, false, at: today);
    expect(await readDailyEventsEnabled(db), isFalse);
    var state = await ensureDailyEvent(db, at: today, nextInt: neverDraw);
    expect(state.enabled, isFalse);
    expect(state.roll!.status, DailyEventStatus.disabled);
    expect(state.roll!.eventKey, isNull);
    await setDailyEventsEnabled(db, true, at: today);
    state = await ensureDailyEvent(db, at: today, nextInt: neverDraw);
    expect(state.enabled, isTrue);
    expect(state.roll!.status, DailyEventStatus.disabled);

    final tomorrow = DateTime(2027, 3, 11, 9);
    state = await ensureDailyEvent(db, at: tomorrow, nextInt: (_) => 0);
    expect(state.roll!.eventKey, 'quiet_pause');
    await setDailyEventsEnabled(db, false, at: tomorrow);
    state = await ensureDailyEvent(db, at: tomorrow, nextInt: neverDraw);
    expect(state.enabled, isFalse);
    expect(state.roll!.eventKey, 'quiet_pause');
    expect(
        await decideDailyEvent(
            db, state.day, 'quiet_pause', DailyEventDecision.accept,
            at: tomorrow),
        isFalse);
    await setDailyEventsEnabled(db, true, at: tomorrow);
    state = await ensureDailyEvent(db, at: tomorrow, nextInt: neverDraw);
    expect(state.enabled, isTrue);
    expect(state.roll!.status, DailyEventStatus.offered);
    expect(state.roll!.eventKey, 'quiet_pause');
    expect(await db.query('daily_event_rolls'), hasLength(2));
  });

  test('Accept and skip are terminal; stale cards cannot alter another day',
      () async {
    final cycles = await db.query('character_cycles');
    final first = await ensureDailyEvent(db, at: today, nextInt: (_) => 0);
    final key = first.roll!.eventKey!;
    expect(
        await decideDailyEvent(db, day, key, DailyEventDecision.accept,
            at: today.add(const Duration(minutes: 5))),
        isTrue);
    expect(
        await decideDailyEvent(db, day, key, DailyEventDecision.skip,
            at: today.add(const Duration(minutes: 10))),
        isFalse);
    final accepted = await ensureDailyEvent(db, at: today, nextInt: neverDraw);
    expect(accepted.roll!.status, DailyEventStatus.accepted);
    expect(accepted.roll!.decidedAt,
        today.add(const Duration(minutes: 5)).millisecondsSinceEpoch);

    final tomorrow = DateTime(2027, 3, 11, 9);
    final second = await ensureDailyEvent(db, at: tomorrow, nextInt: (_) => 0);
    expect(
        await decideDailyEvent(db, day, key, DailyEventDecision.skip,
            at: tomorrow),
        isFalse);
    expect(
        await decideDailyEvent(
            db, second.day, second.roll!.eventKey!, DailyEventDecision.skip,
            at: tomorrow),
        isTrue);
    final skipped =
        await ensureDailyEvent(db, at: tomorrow, nextInt: neverDraw);
    expect(skipped.roll!.status, DailyEventStatus.skipped);
    expect(
        await decideDailyEvent(
            db, skipped.day, skipped.roll!.eventKey!, DailyEventDecision.accept,
            at: tomorrow),
        isFalse);
    expect(await db.query('character_cycles'), cycles);
    for (final table in [
      'notes',
      'completions',
      'measures',
      'focus',
      'reward_ledger'
    ]) {
      expect(await db.query(table), isEmpty,
          reason: 'No event may write $table');
    }
  });

  test(
      'Preserved local guard prevents reroll after older restore drops the row',
      () async {
    await ensureDailyEvent(db, at: today, nextInt: (_) => 0);
    final saved = (await db.query('daily_event_rolls')).single;
    // Simulate the event-table part of an older restore. The backup/migration
    // tests verify actual replacement preserves this local-only guard.
    await db.delete('daily_event_rolls');
    var state = await ensureDailyEvent(db, at: today, nextInt: neverDraw);
    expect(state.roll, isNull);
    expect(await db.query('daily_event_rolls'), isEmpty);
    await setDailyEventsEnabled(db, false, at: today);
    await setDailyEventsEnabled(db, true, at: today);
    state = await ensureDailyEvent(db, at: today, nextInt: neverDraw);
    expect(state.roll, isNull);
    expect(await db.query('daily_event_rolls'), isEmpty);
    expect(await db.query('daily_event_open_guard'), hasLength(1));
    // A real restored row remains authoritative, not a new random choice.
    await db.insert('daily_event_rolls', saved);
    state = await ensureDailyEvent(db, at: today, nextInt: neverDraw);
    expect(state.roll!.eventKey, 'quiet_pause');
    expect(state.roll!.rolledAt, saved['rolled_at']);
  });

  testWidgets('Hub event card skip and opt-out are explicit, no reroll',
      (tester) async {
    var draws = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [
      DailyEventCard(
          clock: () => today,
          nextInt: (_) {
            draws++;
            return 0;
          })
    ]))));
    await tester.pumpAndSettle();
    expect(find.text('Тихая пауза'), findsOneWidget);
    expect(find.text('10 минут отдыха без экрана.'), findsOneWidget);
    expect(find.text('Принять'), findsOneWidget);
    expect(draws, 2);
    await tester.tap(find.text('Пропустить'));
    await tester.pumpAndSettle();
    expect(find.text('Событие пропущено. Ничего не теряется.'), findsOneWidget);
    expect(find.text('Принять'), findsNothing);
    await tester.tap(find.text('Случайные события'));
    await tester.pumpAndSettle();
    expect(find.text('Событие пропущено. Ничего не теряется.'), findsNothing);
    await tester.tap(find.text('Случайные события'));
    await tester.pumpAndSettle();
    expect(find.text('Событие пропущено. Ничего не теряется.'), findsOneWidget);
    expect(draws, 2);
    final state = (await tester
        .runAsync(() => ensureDailyEvent(db, at: today, nextInt: neverDraw)))!;
    expect(state.roll!.status, DailyEventStatus.skipped);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
