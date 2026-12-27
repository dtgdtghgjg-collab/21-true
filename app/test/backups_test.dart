import 'dart:io';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:app21/projects.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('Интервал, ротация двух копий и атомарное восстановление', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('app21-backup-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final day = DateTime.utc(2027, 1, 1);
    await backupIfDue(at: day);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(() async {
      await archive.close();
      await db.close();
      await dir.delete(recursive: true);
    });
    expect((await backupSettings()).copies, isEmpty);
    await db.insert('notes', {'day': dayKey(day), 'body': 'Первая'});
    final id = await db.insert('activities', {
      'title': 'Читать',
      'habit': 1,
      'start_day': dayKey(day),
      'interval_days': 1
    });
    await db.insert('completions', {'activity_id': id, 'day': dayKey(day)});
    await setBackupInterval(3);
    final boss = await createProject(db, 'Экзамен', day, ['Тема 1', 'Тема 2'],
        story: 'Подготовка', emblem: '📘', challenge: 'Пробный экзамен');
    await db.update('project_boss', {'done': 1},
        where: 'project_id=?', whereArgs: [boss]);
    expect(await finishProject(db, boss, day, ''), isFalse);
    await db.update('project_steps', {'done': 1},
        where: 'project_id=?', whereArgs: [boss]);
    expect(await finishProject(db, boss, day.add(const Duration(days: 1)), ''),
        isFalse);
    expect(await finishProject(db, boss, day, 'Сдал'), isTrue);
    expect(await finishProject(db, boss, day, ''), isFalse);
    await db.insert('profile_entries', {
      'kind': 'trait',
      'name': 'Память',
      'group_name': 'Интеллект',
      'baseline': 10
    });
    await backupIfDue(at: day);
    await db.update('notes', {'body': 'Вторая'});
    await backupIfDue(at: day.add(const Duration(days: 2)));
    expect((await backupSettings()).copies, hasLength(1));
    final second = day.add(const Duration(days: 3));
    await db.insert('workout_entries', {
      'day': dayKey(day),
      'exercise': 'Жим',
      'sets': 3,
      'reps': 8,
      'weight_kg': 2.5
    });
    await backupIfDue(at: second);
    await db.delete('workout_entries');
    await db.delete('project_steps');
    await db.delete('project_boss');
    await db.delete('projects');
    await db.delete('profile_entries');
    await db.update('notes', {'body': 'Третья'});
    await db.delete('completions');
    final third = day.add(const Duration(days: 6));
    await backupIfDue(at: third);
    final settings = await backupSettings();
    expect(settings.days, 3);
    expect(settings.copies.map((t) => t.toUtc()), [third, second]);
    await expectLater(restoreBackup(day), throwsStateError);
    await restoreBackup(second);
    expect((await db.query('workout_entries')).single['weight_kg'], 2.5);
    expect((await db.query('projects')).single['memory'], 'Сдал');
    expect((await db.query('project_boss')).single['done'], 1);
    expect(await db.query('project_steps'), hasLength(2));
    expect((await db.query('profile_entries')).single['baseline'], 10);
    expect((await db.query('notes')).single['body'], 'Вторая');
    expect((await db.query('completions')).single['activity_id'], id);
    await archive.update('copies', {'version': 6}, where: 'slot=1');
    await archive.execute('DROP TABLE main.project_boss_1');
    await restoreBackup(second);
    expect(await db.query('project_boss'), isEmpty);
    expect(await db.query('workout_entries'), hasLength(1));
    await archive.update('copies', {'version': 5}, where: 'slot=1');
    await archive.execute('DROP TABLE main.workout_entries_1');
    await restoreBackup(second);
    expect(await db.query('workout_entries'), isEmpty);
    expect(await db.query('projects'), hasLength(1));
    await archive.update('copies', {'version': 4}, where: 'slot=1');
    await archive.execute('DROP TABLE main.project_steps_1');
    await archive.execute('DROP TABLE main.projects_1');
    await restoreBackup(second);
    expect(await db.query('projects'), isEmpty);
    expect(await db.query('profile_entries'), hasLength(1));
    await archive.update('copies', {'version': 3}, where: 'slot=1');
    await archive.execute('DROP TABLE main.profile_entries_1');
    await restoreBackup(second);
    expect(await db.query('profile_entries'), isEmpty);
    expect((await db.query('notes')).single['body'], 'Вторая');
    await archive.execute('DROP TABLE main.focus_0');
    await expectLater(restoreBackup(third), throwsA(isA<DatabaseException>()));
    expect((await db.query('notes')).single['body'], 'Вторая');
    expect((await db.query('completions')).single['activity_id'], id);
  });
}
