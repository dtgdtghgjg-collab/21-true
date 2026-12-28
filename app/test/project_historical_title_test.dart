import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/project_progress.dart';
import 'package:app21/projects.dart' show createProject;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('Связанный этап показывает название отметки, не новое имя дела',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final folder =
        await Directory.systemTemp.createTemp('app21-project-historical-title');
    await databaseFactory.setDatabasesPath(folder.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final at = DateTime(2028, 5, 10, 14), key = dayKey(at);
    final activity = await createActivity(
        db,
        {
          'title': 'Старое название',
          'habit': 0,
          'start_day': key,
          'interval_days': 1,
        },
        at: at);
    final first = await createProject(db, 'Проект 1', at, ['Этап']);
    final step = (await projectSteps(db, at)).single['id'] as int;
    expect(await setProjectLink(db, step, activity, at, at), isTrue);
    await setCompletion(db, activity, key, true);
    await editActivity(db, activity, {'title': 'Новое название'}, at: at);
    expect((await projectSteps(db, at)).single['activity_title'],
        'Старое название');
    expect((await calendarProjectSteps(db, at, at)).single['activity_title'],
        'Старое название');
    expect(await finishProject(db, first, at, 'Готово'), isTrue);
    await setCompletion(db, activity, key, false);
    expect((await projectSteps(db, at)).single['activity_title'],
        'Старое название');

    final second = await createProject(db, 'Проект 2', at, ['Этап 2']);
    final secondStep = (await projectSteps(db, at))
        .singleWhere((s) => s['project_id'] == second)['id'] as int;
    expect(await setProjectLink(db, secondStep, activity, at, at), isTrue);
    expect(
        (await projectSteps(db, at))
            .singleWhere((s) => s['project_id'] == second)['activity_title'],
        'Новое название');
    await setCompletion(db, activity, key, true);
    expect(await finishProject(db, second, at, ''), isTrue);
    await setCompletion(db, activity, key, false);
    expect(
        (await projectSteps(db, at))
            .where((s) => s['project_id'] == first)
            .single['activity_title'],
        'Старое название');
    expect(
        (await projectSteps(db, at))
            .singleWhere((s) => s['project_id'] == second)['activity_title'],
        'Новое название');
    expect((await projectSteps(db, at)).map((s) => s['done']), [1, 1]);
    // A pre-receipt historical win remains unknown when conflicting names
    // exist. Do not manufacture evidence for legacy rows.
    final legacy = await db.insert(
        'projects', {'title': 'Старая победа', 'deadline': key, 'won_on': key});
    final legacyStep = await db.insert(
        'project_steps', {'project_id': legacy, 'title': 'Тема', 'done': 1});
    await db.insert('project_step_links',
        {'step_id': legacyStep, 'activity_id': activity, 'day': key});
    expect(
        (await projectSteps(db, at))
            .singleWhere((s) => s['project_id'] == legacy)['activity_title'],
        contains('название в прошлом неизвестно'));
    expect(
        (await db.query('project_victory_details',
            where: 'project_id=?', whereArgs: [legacy])),
        isEmpty);
    expect(
        (await db.query('project_step_victory_names',
            where: 'step_id=?', whereArgs: [legacyStep])),
        isEmpty);
  });
}
