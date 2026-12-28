import 'dart:io';
import 'package:app21/chronicle.dart';

import 'package:app21/activity_editor.dart';
import 'package:app21/activity_progress.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('Перенос отметки меняет день награды и учитывает расписание', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final directory = await Directory.systemTemp.createTemp('app21-move-');
    await databaseFactory.setDatabasesPath(directory.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await directory.delete(recursive: true);
    });
    const from = '2027-01-02';
    const to = '2026-12-31';
    final id = await db.insert('activities',
        {'title': 'Читать', 'habit': 1, 'start_day': to, 'interval_days': 2});
    await setCompletion(db, id, from, true);
    await setCompletion(db, id, from, true);
    await db.insert('pauses', {'activity_id': id, 'since': '2027-01-04'});
    for (final blocked in ['2027-01-01', '2027-01-04']) {
      expect(await moveCompletion(db, id, from, blocked), isFalse);
    }
    expect((await readProgress(DateTime.parse(to))).activities, 0);
    expect(await moveCompletion(db, id, from, to), isTrue);
    expect(await moveCompletion(db, id, from, to), isFalse);
    final progress = await readProgress(DateTime.parse(from));
    expect(progress.activities, 1);
    expect(progress.pesetaHistory, [(day: to, title: 'Читать')]);
    expect(progress.xpSince(DateTime.parse(from)), 0);
    await db.insert('completions', {'activity_id': id, 'day': from});
    expect(await moveCompletion(db, id, from, to), isFalse);
    expect(await db.query('completions'), hasLength(2));
    await setCompletion(db, id, to, false);
    await setCompletion(db, id, to, false);
    final log = await db.query('completion_changes', orderBy: 'id');
    expect(log.map((r) => (r['old_day'], r['new_day'])),
        [(null, from), (from, to), (to, null)]);
    expect(log.every((r) => r['recorded_at'] is int), isTrue);
  });

  test('Ранги персонажа на границах повышения и после высшего ранга', () {
    final progress = ActivityProgress();
    const expected = ['F', 'E', 'D', 'C', 'B', 'A', 'S', 'SS', 'SSS', 'R'];
    expect(progress.rank, 'F');
    for (var index = 1; index < expected.length; index++) {
      final threshold = index * 105;
      progress.xp = threshold - 1;
      expect(progress.rank, expected[index - 1]);
      expect(progress.nextRank, (name: expected[index], level: 1 + index * 5));
      progress.xp = threshold;
      expect(progress.rank, expected[index]);
    }
    progress.xp += 105;
    expect(progress.rank, 'R');
    expect(progress.nextRank, isNull);
  });
  test('Три разных предложения устойчивы в течение дня', () {
    final day = DateTime(2027, 1, 3);
    expect(offers(day).toSet(), hasLength(3));
    expect(offers(day), offers(DateTime(2027, 1, 3, 23)));
    expect(offers(day), isNot(offers(DateTime(2027, 1, 4))));
  });
  test('Серия учитывает интервал привычки на границе года', () {
    final marks = {'2026-12-30', '2027-01-01'};
    expect(activityStreak(marks, DateTime(2027, 1, 3), 2), 2);
    expect(activityStreak(marks, DateTime(2027, 1, 5), 2), 0);
  });
  test('Миграция и прогресс после перезапуска SQLite', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final directory = await Directory.systemTemp.createTemp('app21-test-');
    await databaseFactory.setDatabasesPath(directory.path);
    addTearDown(() async {
      await (await openJournal()).close();
      await directory.delete(recursive: true);
    });
    const day = '2027-01-03';
    final old =
        await openDatabase('app21.db', version: 2, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE notes(day TEXT PRIMARY KEY, body TEXT NOT NULL)');
      await addActivities(db);
    });
    await old.insert('notes', {'day': day, 'body': 'Запись'});
    final id = await old.insert('activities',
        {'title': 'Читать', 'habit': 1, 'interval_days': 1, 'start_day': day});
    await old.insert('completions', {'activity_id': id, 'day': day});
    await old.close();
    final db = await openJournal();
    expect((await db.query('notes')).single['body'], 'Запись');
    final values = {
      'title': 'Читать',
      'habit': 0,
      'interval_days': 1,
      'start_day': day,
      'offer_day': day,
      'rank': 'F',
      'reward': 4,
      'traits': 'Память',
      'skills': 'Чтение'
    };
    final offered = await db.insert('activities', values);
    await db.insert('activities', values,
        conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.insert('completions', {'activity_id': offered, 'day': day});
    await db.insert('pauses', {'activity_id': id, 'since': '2027-01-04'});
    final tomorrow = await db.rawQuery(activitiesForDay, ['2027-01-04']);
    expect(tomorrow, hasLength(1));
    expect(tomorrow.single['paused'], 1);
    await db.insert('measures',
        {'kind': 'steps', 'amount': 5000, 'goal': 5000, 'day': day});
    await db.insert('focus', {
      'task': 'Читать',
      'started': 1000,
      'ends': 61000,
      'active': 1,
      'day': day
    });
    await db.close();
    final progress = await readProgress(DateTime.parse(day));
    expect(progress.activities, 2);
    expect(progress.goals, 1);
    expect(progress.sessions, 1);
    expect(progress.xp, 5);
    expect(progress.pesetas, 1);
    expect(progress.pesetaHistory, [(day: day, title: 'Читать')]);
    expect(progress.xpSince(DateTime.parse(day)), 5);
    expect(progress.traits, {'Память': 2});
    expect(progress.skills, {'Чтение': 2});
    final reopened = await openJournal();
    await reopened
        .delete('completions', where: 'activity_id=?', whereArgs: [offered]);
    expect((await readProgress(DateTime.parse(day))).xp, 3);
    final previous = await reopened.insert('activities', {
      ...values,
      'offer_day': null,
      'start_day': '2026-12-31',
      'reward': 18,
    });
    await reopened
        .insert('completions', {'activity_id': previous, 'day': '2026-12-31'});
    final december = await readProgress(DateTime(2026, 12, 31));
    expect((december.level, december.levelXp), (1, 18));
    final january = await readProgress(DateTime.parse(day));
    expect((january.level, january.levelXp), (2, 0));
    expect(december.pesetas, 1);
    expect(january.pesetas, 2);
    expect(january.xpSince(DateTime(2027)), 3);
    expect(january.xpSince(DateTime(2026, 12, 28)), 21);
    await reopened
        .delete('completions', where: 'activity_id=?', whereArgs: [id]);
    final undone = await readProgress(DateTime.parse(day));
    expect((undone.level, undone.levelXp), (1, 20));
    final events = await chronicleWeek(day);
    expect(events.where((r) => r['kind'] == 0).single['detail'], 'Запись');
    expect(events.where((r) => r['kind'] == 1), hasLength(1));
    expect(events.where((r) => r['kind'] == 3), hasLength(1));
    expect(await chronicleWeek('2027-01-10'), isEmpty);
    for (final date in ['2026-12-20', '2026-12-21', '2027-01-04']) {
      await reopened.insert('measures',
          {'kind': 'water', 'day': date, 'amount': 0, 'goal': 1500});
    }
    expect(
        (await goalFortnight(day)).map((r) => r['day']), [day, '2026-12-21']);
    expect(undone.pesetaHistory, [(day: '2026-12-31', title: 'Читать')]);
  });
}
