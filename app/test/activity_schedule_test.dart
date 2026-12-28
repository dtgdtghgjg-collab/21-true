import 'dart:convert';
import 'dart:io';

import 'package:app21/activity_progress.dart';
import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Map<String, Object?>?> dayActivity(
        Database db, int id, String day) async =>
    (await db.rawQuery(
            'SELECT * FROM ($activitiesForDay) WHERE id=?2', [day, id]))
        .firstOrNull;

Map<String, Object?> activity(String name, String day,
        {int every = 2, int habit = 0, int reward = 2}) =>
    {
      'title': name,
      'habit': habit,
      'start_day': day,
      'interval_days': every,
      'reward': reward
    };

void main() {
  setUp(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
      'v13→14: известное расписание сохранено, время старой редакции неизвестно',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-schedule-legacy-');
    await databaseFactory.setDatabasesPath(dir.path);
    var db =
        await openDatabase('app21.db', version: 13, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE notes(day TEXT PRIMARY KEY,body TEXT NOT NULL)');
      await addActivities(db);
      await extendActivities(db);
      await addProfile(db);
      await addProjects(db);
      await addWorkouts(db);
      await addBossDetails(db);
      await addPurchases(db);
      await addRoom(db);
      await addCompletionChanges(db);
      await addProjectCalendar(db);
      await addStageOneProfileAndReminders(db);
      await addCompletionDetails(db);
    });
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    const first = '2027-01-01';
    final id = await db.insert(
        'activities', activity('Старая тема', first, every: 1, reward: 4));
    await db.insert('completions', {'activity_id': id, 'day': first});
    await db.insert('completion_details', {
      'activity_id': id,
      'day': first,
      'title': 'Старая тема',
      'habit': 0,
      'reward': 4,
      'rank': 'F',
      'traits': '',
      'skills': '',
      'created_at': 1234,
      'event_minute': 60,
      'provenance': 'captured'
    });
    await db.close();
    db = await openJournal();
    final baseline = (await db.query('activity_revisions')).single;
    expect(baseline['start_day'], first);
    expect(baseline['effective_day'], isNull);
    expect(baseline['recorded_at'], isNull);
    expect(baseline['provenance'], 'legacy_baseline');
    expect(await db.query('activity_schedule_changes'), isEmpty);
    await editActivity(
        db,
        id,
        {
          'title': 'Новая тема',
          'start_day': '2027-01-04',
          'interval_days': 2,
          'reward': 9
        },
        at: DateTime(2027, 1, 3));
    expect((await dayActivity(db, id, '2027-01-02'))?['title'], 'Старая тема');
    expect(await dayActivity(db, id, '2027-01-03'), isNull);
    expect((await dayActivity(db, id, '2027-01-04'))?['title'], 'Новая тема');
    expect((await readProgress(DateTime.parse(first))).xp, 4);
    expect((await db.query('completion_details')).single['created_at'], 1234);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Редакции в один день и архив не меняют прежние отметки', () async {
    final dir =
        await Directory.systemTemp.createTemp('app21-schedule-revisions-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final first = DateTime(2027, 1, 1),
        edit = DateTime(2027, 1, 2),
        archive = DateTime(2027, 1, 4);
    final id = await createActivity(
        db, activity('До', dayKey(first), every: 1, reward: 3),
        at: first);
    await setCompletion(db, id, dayKey(first), true);
    await editActivity(db, id, {'title': 'Промежуточно', 'reward': 5},
        at: edit);
    await editActivity(db, id, {'title': 'После', 'reward': 7, 'minutes': null},
        at: edit);
    expect(await db.query('activity_revisions'), hasLength(3));
    expect((await dayActivity(db, id, dayKey(first)))?['title'], 'До');
    expect((await dayActivity(db, id, dayKey(edit)))?['title'], 'После');
    await setCompletion(db, id, dayKey(archive), true);
    await archiveActivity(db, id, true, at: archive);
    expect((await dayActivity(db, id, dayKey(archive)))?['done'], 1);
    expect(await dayActivity(db, id, '2027-01-05'), isNull);
    expect((await archivedActivities(db, archive)).single['id'], id);
    expect((await readProgress(first)).xp, 3);
    await archiveActivity(db, id, false, at: DateTime(2027, 1, 6));
    expect(await archivedActivities(db, DateTime(2027, 1, 6)), isEmpty);
    expect((await dayActivity(db, id, '2027-01-06'))?['title'], 'После');
    expect(
        (await db.query('completion_details',
                where: 'day=?', whereArgs: [dayKey(first)]))
            .single['reward'],
        3);
  });

  test(
      'Перенос отдельного дня обратим, напоминания следуют только плановому переносу',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-schedule-move-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final now = DateTime(2027, 1, 3);
    const from = '2027-01-03',
        to = '2027-01-04',
        regular = '2027-01-05',
        next = '2027-01-06';
    final id = await createActivity(
        db, activity('Привычка', '2027-01-01', habit: 1),
        at: DateTime(2027, 1, 1));
    Future<void> rule(String day, int repeat) async {
      await db.insert('reminder_rules', {
        'category': 'habit',
        'entity_id': id,
        'day': day,
        'hour': 8,
        'minute': 0,
        'repeat': repeat
      });
    }

    await rule('', 1);
    await rule(from, 0);
    await movePlannedOccurrence(db, id, from, to, at: now);
    expect(await dayActivity(db, id, from), isNull);
    expect((await dayActivity(db, id, to))?['planned_from'], from);
    expect((await db.query('reminder_rules', where: 'repeat=0')).single['day'],
        to);
    expect((await db.query('reminder_rules', where: 'repeat=1')).single['day'],
        '');
    await expectLater(movePlannedOccurrence(db, id, to, regular, at: now),
        throwsA(isA<ScheduleProblem>()));
    await rule(next, 0);
    await expectLater(movePlannedOccurrence(db, id, to, next, at: now),
        throwsA(isA<ScheduleProblem>()));
    expect((await db.query('activity_occurrence_overrides')).single['new_day'],
        to);
    await db.delete('reminder_rules',
        where: 'entity_id=? AND day=?', whereArgs: [id, next]);
    await movePlannedOccurrence(db, id, to, next, at: now);
    expect(
        (await db.query('activity_occurrence_overrides'))
            .single['original_day'],
        from);
    expect((await db.query('reminder_rules', where: 'repeat=0')).single['day'],
        next);
    await movePlannedOccurrence(db, id, next, from, at: now);
    expect(await db.query('activity_occurrence_overrides'), isEmpty);
    expect((await dayActivity(db, id, from))?['done'], 0);
    expect((await db.query('reminder_rules', where: 'repeat=0')).single['day'],
        from);
    expect(await db.query('activity_schedule_changes'), hasLength(3));

    await movePlannedOccurrence(db, id, from, to, at: now);
    await expectLater(editActivity(db, id, {'interval_days': 1}, at: now),
        throwsA(isA<ScheduleProblem>()));
    expect((await db.query('activity_occurrence_overrides')).single['new_day'],
        to);
    await setCompletion(db, id, to, true, eventMinute: 60);
    expect(await moveCompletion(db, id, to, regular), isTrue);
    expect((await db.query('completion_details')).single['event_minute'], 60);
    expect((await db.query('reminder_rules', where: 'repeat=0')).single['day'],
        to);
    expect((await db.query('activity_occurrence_overrides')).single['new_day'],
        to);
    await setCompletion(db, id, regular, false);
    await setActivityPaused(db, id, to, true, at: now);
    expect((await dayActivity(db, id, to))?['paused'], 1);
    await setActivityPaused(db, id, to, true, at: now);
    await setActivityPaused(db, id, to, false, at: now);
    expect((await dayActivity(db, id, to))?['paused'], 0);
    final operations =
        await db.query('activity_schedule_changes', orderBy: 'id');
    expect(operations.map((r) => r['kind']),
        ['move', 'move', 'move', 'move', 'pause', 'resume']);
  });

  test('Активная связь проекта и соседний перенос не позволяют скрыть действие',
      () async {
    final dir =
        await Directory.systemTemp.createTemp('app21-schedule-project-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final now = DateTime(2027, 1, 3);
    const day = '2027-01-03';
    final id = await createActivity(db, activity('Проект', '2027-01-01'),
        at: DateTime(2027, 1, 1));
    final boss = await db
        .insert('projects', {'title': 'Босс', 'deadline': '2027-01-08'});
    final step =
        await db.insert('project_steps', {'project_id': boss, 'title': 'Тема'});
    await db.insert(
        'project_step_links', {'step_id': step, 'activity_id': id, 'day': day});
    await expectLater(movePlannedOccurrence(db, id, day, '2027-01-04', at: now),
        throwsA(isA<ScheduleProblem>()));
    await expectLater(archiveActivity(db, id, true, at: now),
        throwsA(isA<ScheduleProblem>()));
    await expectLater(
        editActivity(db, id, {'start_day': '2027-01-04'}, at: now),
        throwsA(isA<ScheduleProblem>()));
    expect((await db.query('project_step_links')).single['day'], day);
    expect(await db.query('activity_revisions'), hasLength(1));
    await editActivity(db, id, {'title': 'Переименовано'}, at: now);
    expect((await dayActivity(db, id, day))?['title'], 'Переименовано');

    final second = await createActivity(db, activity('Другое', '2027-01-01'),
        at: DateTime(2027, 1, 1));
    await movePlannedOccurrence(db, second, '2027-01-05', '2027-01-06',
        at: now);
    await expectLater(
        movePlannedOccurrence(db, second, day, '2027-01-05', at: now),
        throwsA(isA<ScheduleProblem>()));
    expect((await db.query('activity_occurrence_overrides')).single['new_day'],
        '2027-01-06');
  });

  test('Новый формат сохраняет расписание, v5 не выдумывает историю редакций',
      () async {
    final dir =
        await Directory.systemTemp.createTemp('app21-schedule-backups-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final now = DateTime(2027, 1, 3), first = DateTime(2027, 1, 1);
    final id =
        await createActivity(db, activity('До', dayKey(first)), at: first);
    await setCompletion(db, id, dayKey(first), true, eventMinute: 30);
    await movePlannedOccurrence(db, id, '2027-01-03', '2027-01-04', at: now);
    final bytes = await exportJournal();
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    await movePlannedOccurrence(db, id, '2027-01-04', '2027-01-03', at: now);
    await copy.restore();
    expect((await db.query('activity_occurrence_overrides')).single['new_day'],
        '2027-01-04');
    expect(
        (await db.query('activity_schedule_changes')).single['kind'], 'move');
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    payload['version'] = 5;
    for (final name in [
      'activity_revisions',
      'activity_occurrence_overrides',
      'activity_schedule_changes',
      'note_metadata',
      'measure_metadata',
      'character_cycles',
      'progress_tags',
      'character_baselines',
      'character_archive',
      'cycle_purchases',
      'cycle_room',
      'activity_families',
      'activity_reward_modes',
      'revision_reward_modes',
      'cycle_cutoffs',
      'reward_sources',
      'activity_source_details',
      'source_tags',
      'completion_source_links',
      'activity_day_claims',
      'focus_source_links',
      'measure_source_links',
      'measure_day_claims',
      'project_reward_ranks',
      'project_source_links',
      'project_source_details',
      'reward_ledger',
      'project_boss_images',
      'project_victory_details',
      'project_step_victory_names',
      'workout_metadata',
      'workout_fields',
      'calendar_moods',
      'calendar_mood_emotions',
      'calendar_events',
      'media_assets',
      'sound_packs',
      'sound_pack_rules',
      'sound_preferences',
      'wallpaper_choices',
      'wallpaper_settings',
      'wallpaper_rules',
      'visual_preferences',
      'real_items',
      'real_item_uses',
      'real_item_use_note_links',
      'daily_event_settings',
      'daily_event_rolls',
      'skill_template_links',
      'note_attachments',
      'note_labels'
    ]) {
      payload['tables'].remove(name);
    }
    expect(await backupIfDue(at: now, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(archive.close);
    final previousTables = (payload['tables'] as Map<String, dynamic>).keys;
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 13, now.millisecondsSinceEpoch]);
    for (final name in previousTables) {
      final cols = (await archive.rawQuery('PRAGMA main.table_info(${name}_0)'))
          .map((c) => c['name'])
          .toList();
      append([name, cols]);
      final rows = await archive.rawQuery(
          'SELECT rowid AS __snapshot_rowid,* FROM main.${name}_0 ORDER BY rowid');
      if (rows.isNotEmpty) {
        append([
          for (final row in rows)
            [row['__snapshot_rowid'], for (final col in cols) row[col]]
        ]);
      }
    }
    await archive.update(
        'copies',
        {
          'version': 13,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in [
      'activity_revisions',
      'activity_occurrence_overrides',
      'activity_schedule_changes',
      'note_metadata',
      'measure_metadata',
      'character_cycles',
      'progress_tags',
      'character_baselines',
      'character_archive',
      'cycle_purchases',
      'cycle_room',
      'activity_families',
      'activity_reward_modes',
      'revision_reward_modes',
      'cycle_cutoffs',
      'reward_sources',
      'activity_source_details',
      'source_tags',
      'completion_source_links',
      'activity_day_claims',
      'focus_source_links',
      'measure_source_links',
      'measure_day_claims',
      'project_reward_ranks',
      'project_source_links',
      'project_source_details',
      'reward_ledger',
      'project_boss_images',
      'project_victory_details',
      'project_step_victory_names',
      'workout_metadata',
      'workout_fields',
      'calendar_moods',
      'calendar_mood_emotions',
      'calendar_events',
      'media_assets',
      'sound_packs',
      'sound_pack_rules',
      'sound_preferences',
      'wallpaper_choices',
      'wallpaper_settings',
      'wallpaper_rules',
      'visual_preferences',
      'real_items',
      'real_item_uses',
      'real_item_use_note_links',
      'daily_event_settings',
      'daily_event_rolls',
      'skill_template_links',
      'note_attachments',
      'note_labels'
    ]) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(now);
    await restoreBackup(now);
    expect(await db.query('activity_occurrence_overrides'), isEmpty);
    expect((await db.query('completion_details')).single['event_minute'], 30);

    final legacy = JournalBackup.read(utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    })));
    await legacy.validate();
    await legacy.restore();
    expect(await db.query('activity_occurrence_overrides'), isEmpty);
    expect(await db.query('activity_schedule_changes'), isEmpty);
    final revision = (await db.query('activity_revisions')).single;
    expect(revision['provenance'], 'legacy_baseline');
    expect(revision['effective_day'], isNull);
    expect(revision['recorded_at'], isNull);
    expect((await db.query('completion_details')).single['event_minute'], 30);
  });
}
