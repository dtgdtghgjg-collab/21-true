import 'dart:io';

import 'package:app21/character_cycle_service.dart';
import 'package:app21/journal.dart';
import 'package:app21/project_progress.dart';
import 'package:app21/projects.dart' show createProject;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
      'Новый персонаж: ранг обязателен, реальная победа награждает один раз, связанный дейлик отдельно',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final folder = await Directory.systemTemp.createTemp('app21-boss-rank-');
    await databaseFactory.setDatabasesPath(folder.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final at = DateTime.now(), day = dayKey(at);
    final old = await createProject(db, 'Прежняя победа', at, ['Этап']);
    final oldStep = (await db
            .query('project_steps', where: 'project_id=?', whereArgs: [old]))
        .single['id'] as int;
    await markManualProjectStep(db, oldStep, true, at);
    expect(await finishProject(db, old, at, 'Старая победа'), isTrue);
    final live =
        await createProject(db, 'Проект без прежнего ранга', at, ['Тема']);
    final status = await readCharacterState(at: at);
    final cycle = await startNewCharacter(
        expectedCycleId: status.expectedCycleId,
        previewToken: status.previewToken,
        baselines: {},
        at: at);
    expect(await finishProject(db, old, at, ''), isFalse);
    expect(await setProjectRank(db, old, 'R', at), isFalse);

    final task = await createActivity(
        db,
        {
          'title': 'Связанный дейлик',
          'habit': 0,
          'start_day': day,
          'interval_days': 1
        },
        at: at);
    final step = (await db
            .query('project_steps', where: 'project_id=?', whereArgs: [live]))
        .single['id'] as int;
    expect(await setProjectLink(db, step, task, at, at), isTrue);
    await setCompletion(db, task, day, true);
    final dailySource = (await db.query('completion_source_links',
            where: 'activity_id=? AND day=?', whereArgs: [task, day]))
        .single['source_id'] as int;
    Future<List<Map<String, Object?>>> ledger(int source) =>
        db.query('reward_ledger',
            where: 'source_id=? AND cycle_id=?',
            whereArgs: [source, cycle],
            orderBy: 'id');
    final initialDaily = await ledger(dailySource);
    expect(initialDaily, isNotEmpty);
    expect(await finishProject(db, live, at, 'Без ранга'), isFalse);
    expect(await setProjectRank(db, live, 'B', at), isTrue);
    expect(
        await finishProject(db, live, at, 'Другой ранг',
            expectedRank: 'A', expectedCycleId: cycle),
        isFalse);
    expect(
        await finishProject(db, live, at, 'Сдал',
            expectedRank: 'B', expectedCycleId: cycle),
        isTrue);
    final bossSource = (await db.query('project_source_links',
            where: 'project_id=?', whereArgs: [live]))
        .single['source_id'] as int;
    final award = await ledger(bossSource);
    expect(award.map((row) => row['asset']).toSet(), {'xp', 'peseta'});
    int total(String asset) => award
        .where((row) => row['asset'] == asset)
        .fold(0, (sum, row) => sum + (row['delta'] as int));
    expect(total('xp'), 50);
    expect(total('peseta'), 250);
    expect(await ledger(dailySource), initialDaily);
    expect(
        await finishProject(db, live, at, 'Повтор',
            expectedRank: 'B', expectedCycleId: cycle),
        isFalse);
    expect(await setProjectRank(db, live, 'R', at), isFalse);
    await setCompletion(db, task, day, false);
    expect(await ledger(bossSource), award);
    expect(
        (await projectSteps(db, at))
            .singleWhere((r) => r['id'] == step)['done'],
        1);
    final oldLink = (await db.query('project_source_links',
            where: 'project_id=?', whereArgs: [old]))
        .single;
    expect(await ledger(oldLink['source_id'] as int), isEmpty);
  });
}
