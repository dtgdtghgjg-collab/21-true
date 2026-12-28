import 'dart:io';

import 'package:app21/calendar_data.dart';
import 'package:app21/calendar_mood_page.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> _tempJournal() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final dir = Directory.systemTemp.createTempSync('app21-calendar-data-');
  await databaseFactory.setDatabasesPath(dir.path);
  final db = await openJournal();
  addTearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });
  return db;
}

void main() {
  final today = DateTime(2028, 2, 29);
  final now = DateTime(2028, 2, 29, 12);
  final corrected = now.add(const Duration(hours: 1));

  test('Mood optional level, multiple emotions, edit/no-op and explicit clear',
      () async {
    final db = await _tempJournal();
    expect(await readCalendarMood(db, today), isNull);
    expect(
        await saveCalendarMood(
            db, today, null, ['calm', 'joy', 'joy'], ' своё ',
            at: now),
        isTrue);
    var entry = (await readCalendarMood(db, today))!;
    expect(entry.level, isNull);
    expect(entry.emotions, ['calm', 'joy']);
    expect(entry.customText, 'своё');
    expect(entry.createdAt, now.millisecondsSinceEpoch);
    expect(entry.updatedAt, now.millisecondsSinceEpoch);
    expect(
        await saveCalendarMood(db, today, null, ['joy', 'calm'], 'своё',
            at: corrected),
        isFalse);
    expect((await readCalendarMood(db, today))!.updatedAt,
        now.millisecondsSinceEpoch);
    expect(await saveCalendarMood(db, today, 0, ['sadness'], '', at: corrected),
        isTrue);
    entry = (await readCalendarMood(db, today))!;
    expect(entry.level, 0);
    expect(entry.emotions, ['sadness']);
    expect(entry.createdAt, now.millisecondsSinceEpoch);
    expect(entry.updatedAt, corrected.millisecondsSinceEpoch);
    final history = await readMoodHistory(db);
    expect(history.single.day, '2028-02-29');
    await expectLater(
        saveCalendarMood(db, DateTime(2028, 3, 1), 5, [], '', at: now),
        throwsArgumentError);
    await expectLater(
        saveCalendarMood(db, today, 11, [], '', at: now), throwsArgumentError);
    await expectLater(
        saveCalendarMood(db, today, null, ['unknown'], '', at: now),
        throwsArgumentError);
    expect(await clearCalendarMood(db, today), isTrue);
    expect(await db.query('calendar_moods'), isEmpty);
    expect(await db.query('calendar_mood_emotions'), isEmpty);
    expect(await db.query('reward_ledger'), isEmpty);
  });

  test(
      'Manual future events CRUD, nullable midnight/time, stable id and markers',
      () async {
    final db = await _tempJournal();
    await saveCalendarMood(db, today, 7, [], '', at: now);
    final future = DateTime(2028, 3, 1);
    final birthday = await saveCalendarEvent(db,
        day: future,
        kind: 'birthday',
        title: ' День рождения ',
        minute: 0,
        details: ' Подарок ',
        at: now);
    final personal = await saveCalendarEvent(db,
        day: future, kind: 'personal', title: 'Памятная дата', at: now);
    final events = await readCalendarEvents(db, future);
    expect(events, hasLength(2));
    expect(events.where((e) => e.id == birthday).single.minute, 0);
    expect(events.where((e) => e.id == personal).single.minute, isNull);
    final markers = await readCalendarMarkers(db, '2028-02-01', '2028-03-31');
    expect(markers.moodDays, {'2028-02-29'});
    expect(markers.eventCounts, {'2028-03-01': 2});
    final moved = DateTime(2028, 3, 2);
    expect(
        await saveCalendarEvent(db,
            id: birthday,
            day: moved,
            kind: 'birthday',
            title: 'День рождения',
            details: 'Подарок',
            at: corrected),
        birthday);
    final after = (await readCalendarEvents(db, moved)).single;
    expect(after.minute, isNull);
    expect(after.createdAt, now.millisecondsSinceEpoch);
    expect(after.updatedAt, corrected.millisecondsSinceEpoch);
    expect((await readCalendarEvents(db, future)).single.id, personal);
    expect(await deleteCalendarEvent(db, personal), isTrue);
    expect(await readCalendarEvents(db, future), isEmpty);
    await expectLater(
        saveCalendarEvent(db,
            day: future, kind: 'holiday', title: ' ', at: now),
        throwsArgumentError);
    expect(await db.query('reward_ledger'), isEmpty);
  });

  testWidgets('Mood has no prefilled score and future input is disabled',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(750, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = (await tester.runAsync(_tempJournal))!;
    await tester.pumpWidget(MaterialApp(
        home:
            MoodPage(today, clock: () => now, key: const ValueKey('actual'))));
    await tester.pumpAndSettle();
    final numeric = find.widgetWithText(ChoiceChip, '5');
    expect(tester.widget<ChoiceChip>(numeric).selected, isFalse);
    await tester.tap(find.widgetWithText(FilterChip, 'Радость'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Сохранить'));
    await tester.tap(find.widgetWithText(FilledButton, 'Сохранить'));
    await tester.pumpAndSettle();
    final row = (await db.query('calendar_moods')).single;
    expect(row['level'], isNull);
    expect((await db.query('calendar_mood_emotions')).single['emotion'], 'joy');
    await tester.pumpWidget(MaterialApp(
        home: MoodPage(DateTime(2028, 3, 1),
            clock: () => now, key: const ValueKey('future'))));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '5'))
            .onSelected,
        isNull);
    expect(await db.query('calendar_moods'), hasLength(1));
  });
}
