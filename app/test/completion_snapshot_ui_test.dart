import 'dart:io';

import 'package:app21/activity_progress.dart';
import 'package:app21/activities.dart';
import 'package:app21/chronicle.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('Снимок выполненного задания не меняется от будущей правки определения',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir =
        Directory.systemTemp.createTempSync('app21-completion-snapshot-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    const originalDay = '2027-01-01', revisedDay = '2027-01-02';
    final id = await db.insert('activities', {
      'title': 'Прочитать главу',
      'habit': 0,
      'start_day': originalDay,
      'interval_days': 1,
      'reward': 4,
      'rank': 'E',
      'traits': 'Память',
      'skills': 'Чтение',
    });
    await setCompletion(db, id, originalDay, true);
    final detail = (await db.query('completion_details')).single;
    expect(detail['created_at'], isA<int>());
    expect(detail['event_minute'], isNull);
    expect(detail['provenance'], 'captured');

    // Simulate a future editor changing a task definition after completion.
    // The production editor remains disabled until schedule revisions exist.
    await db.update(
        'activities',
        {
          'title': 'Новая задача',
          'reward': 10,
          'rank': 'A',
          'traits': 'Сила',
          'skills': 'Бег',
        },
        where: 'id=?',
        whereArgs: [id]);
    final progress = await readProgress(DateTime.parse(originalDay));
    expect(progress.xp, 4);
    expect(progress.pesetas, 1);
    expect(progress.traits, {'Память': 4});
    expect(progress.skills, {'Чтение': 4});
    expect(
        progress.pesetaHistory, [(day: originalDay, title: 'Прочитать главу')]);
    expect(
        (await chronicleWeek(originalDay))
            .where((r) => r['kind'] == 1)
            .single['detail'],
        'Прочитать главу');

    expect(
        await moveCompletion(db, id, originalDay, originalDay,
            changeTime: true, eventMinute: 23 * 60 + 10),
        isTrue);
    expect(
        await moveCompletion(db, id, originalDay, originalDay,
            changeTime: true, eventMinute: 23 * 60 + 10),
        isFalse);
    expect(
        (await chronicleWeek(originalDay))
            .where((r) => r['kind'] == 1)
            .single['detail'],
        'Прочитать главу · 23:10');
    expect(await moveCompletion(db, id, originalDay, revisedDay), isTrue);
    final carried = (await db.query('completion_details')).single;
    expect(carried['day'], revisedDay);
    expect(carried['created_at'], detail['created_at']);
    expect(carried['event_minute'], 23 * 60 + 10);
    expect(carried['title'], detail['title']);
    expect((await readProgress(DateTime.parse(originalDay))).xp, 0);
    expect((await readProgress(DateTime.parse(revisedDay))).xp, 4);

    expect(
        await moveCompletion(db, id, revisedDay, revisedDay,
            changeTime: true, eventMinute: null),
        isTrue);
    expect(
        (await db.query('completion_details')).single['event_minute'], isNull);
    final changes = await db.rawQuery('''
      SELECT c.old_day,c.new_day,d.old_event_minute,d.new_event_minute
      FROM completion_changes c
      LEFT JOIN completion_change_details d ON d.change_id=c.id
      ORDER BY c.id
    ''');
    expect(
        changes.map((r) => (
              r['old_day'],
              r['new_day'],
              r['old_event_minute'],
              r['new_event_minute']
            )),
        [
          (null, originalDay, null, null),
          (originalDay, originalDay, null, 1390),
          (originalDay, revisedDay, 1390, 1390),
          (revisedDay, revisedDay, 1390, null),
        ]);
    await setCompletion(db, id, revisedDay, false);
    expect(await db.query('completion_details'), isEmpty);
    expect((await readProgress(DateTime.parse(revisedDay))).xp, 0);
  });
  testWidgets('История позволяет оставить фактическое время неизвестным',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-completion-ui-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = (await tester.runAsync(openJournal))!;
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    const day = '2027-01-03';
    final id = await db.insert('activities', {
      'title': 'Книга',
      'habit': 0,
      'start_day': day,
      'interval_days': 1,
    });
    await setCompletion(db, id, day, true, eventMinute: 9 * 60 + 15);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: Activities(day: DateTime.parse(day))))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Действия с заданием'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('История'));
    await tester.pumpAndSettle();
    final edit = find.byTooltip('Изменить дату и время выполнения');
    final time =
        const TimeOfDay(hour: 9, minute: 15).format(tester.element(edit));
    expect(find.textContaining('Время выполнения: $time'), findsOneWidget);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('Фактическое время'), findsOneWidget);
    await tester.tap(find.text('Оставить время неизвестным'));
    await tester.pumpAndSettle();
    expect(find.text('Не указано'), findsOneWidget);
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(
        (await db.query('completion_details')).single['event_minute'], isNull);
    expect((await readProgress(DateTime.parse(day))).xp, 1);
    await tester.tap(find.byTooltip('Действия с заданием'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Изменения отметок'));
    await tester.pumpAndSettle();
    expect(find.text('Исправлено время за $day'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
