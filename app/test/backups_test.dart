import 'dart:convert';
import 'dart:io';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:app21/activity_progress.dart';
import 'package:app21/projects.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('Файл переносит журнал в чистую базу и откатывает ошибочный импорт',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final root = await Directory.systemTemp.createTemp('app21-transfer-');
    final source = await Directory('${root.path}/source').create();
    final target = await Directory('${root.path}/target').create();
    await databaseFactory.setDatabasesPath(source.path);
    var db = await openJournal();
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    const day = '2027-01-01';
    await db.insert('notes', {'day': day, 'body': 'Дневник 📖'});
    final id = await db.insert('activities',
        {'title': 'Читать', 'habit': 1, 'start_day': day, 'interval_days': 1});
    await setCompletion(db, id, day, true);
    final file = File('${root.path}/journal.json');
    await file.writeAsBytes(await exportJournal());
    await db.close();
    await databaseFactory.setDatabasesPath(target.path);
    db = await openJournal();
    expect(await db.query('notes'), isEmpty);
    final bytes = await file.readAsBytes();
    final backup = JournalBackup.read(bytes);
    expect(backup.noteCount, 1);
    await backup.restore();
    expect((await db.query('completion_changes')).single['new_day'], day);
    expect((await db.query('notes')).single['body'], 'Дневник 📖');
    expect((await db.query('completions')).single['activity_id'], id);
    final document = jsonDecode(utf8.decode(bytes));
    final payload = document['payload'];
    payload['tables']['completions'][0]['activity_id'] = id + 99;
    expect(() => JournalBackup.read(utf8.encode(jsonEncode(document))),
        throwsFormatException);
    document['sha256'] =
        sha256.convert(utf8.encode(jsonEncode(payload))).toString();
    await db.update('notes', {'body': 'Новая запись'});
    final broken = JournalBackup.read(utf8.encode(jsonEncode(document)));
    await expectLater(broken.restore(), throwsA(isA<DatabaseException>()));
    expect((await db.query('notes')).single['body'], 'Новая запись');
    expect((await db.query('completions')).single['activity_id'], id);
    payload['tables']['completions'][0]['activity_id'] = id;
    payload['version'] = 1;
    payload['tables'].remove('completion_changes');
    payload['tables'].remove('project_step_history');
    payload['tables'].remove('project_step_links');
    for (final table in [
      'user_profile',
      'user_profile_fields',
      'reminder_rules',
      'reminder_settings',
      'completion_details',
      'completion_change_details',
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
      payload['tables'].remove(table);
    }
    document['sha256'] =
        sha256.convert(utf8.encode(jsonEncode(payload))).toString();
    await JournalBackup.read(utf8.encode(jsonEncode(document))).restore();
    expect(await db.query('completion_changes'), isEmpty);
    expect((await db.query('completions')).single['activity_id'], id);
  });

  test('Ручная копия сохраняет текущие записи до срока автокопии', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('app21-manual-backup-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final day = DateTime(2027, 1, 1);
    expect(await backupIfDue(at: day, manual: true), isFalse);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(() async {
      await archive.close();
      await db.close();
      await dir.delete(recursive: true);
    });
    await setBackupInterval(7);
    await db.insert('notes', {'day': dayKey(day), 'body': 'До правки'});
    expect(await backupIfDue(at: day), isTrue);
    await db.update('notes', {'body': 'После правки'});
    final moment = day.add(const Duration(minutes: 1));
    expect(await backupIfDue(at: moment), isFalse);
    expect(await backupIfDue(at: moment, manual: true), isTrue);
    expect(await backupIfDue(at: moment, manual: true), isTrue);
    final settings = await backupSettings();
    expect(settings.days, 7);
    expect(settings.copies, [moment, day]);
    await restoreBackup(day);
    expect((await db.query('notes')).single['body'], 'До правки');
    await restoreBackup(moment);
    expect((await db.query('notes')).single['body'], 'После правки');
  });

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
    expect(await buyItem('bookmark'), isFalse);
    for (final title in ['Разминка', 'Гаммы', 'Эскиз']) {
      final yesterday =
          dayKey(DateTime.now().subtract(const Duration(days: 1)));
      final task = await db.insert('activities', {
        'title': title,
        'habit': 0,
        'start_day': yesterday,
        'interval_days': 1
      });
      await db.insert('completions', {'activity_id': task, 'day': yesterday});
    }
    final attempts =
        await Future.wait([buyItem('bookmark'), buyItem('bookmark')]);
    expect(attempts.where((v) => v), hasLength(1));
    final wallet = await readProgress(DateTime.now());
    expect(wallet.spent, 3);
    expect(wallet.pesetas, wallet.pesetaHistory.length - 3);
    // The remaining fixture checks restoration of the original activity.
    await db.delete('completions', where: 'activity_id<>?', whereArgs: [id]);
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
    await db.insert('room', {'slot': 1, 'item': 'bookmark'});
    await db.insert('workout_entries', {
      'day': dayKey(day),
      'exercise': 'Жим',
      'sets': 3,
      'reps': 8,
      'weight_kg': 2.5
    });
    await backupIfDue(at: second);
    await db.delete('room');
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
    expect((await db.query('room')).single['item'], 'bookmark');
    expect((await db.query('purchases')).single['item'], 'bookmark');
    expect((await db.query('workout_entries')).single['weight_kg'], 2.5);
    expect((await db.query('projects')).single['memory'], 'Сдал');
    expect((await db.query('project_boss')).single['done'], 1);
    expect(await db.query('project_steps'), hasLength(2));
    expect((await db.query('profile_entries')).single['baseline'], 10);
    expect((await db.query('notes')).single['body'], 'Вторая');
    expect((await db.query('completions')).single['activity_id'], id);
    await archive.update('copies', {'version': 9, 'sha256': null},
        where: 'slot=1');
    await archive.execute('DROP TABLE main.completion_changes_1');
    await restoreBackup(second);
    expect(await db.query('completion_changes'), isEmpty);
    expect((await db.query('room')).single['item'], 'bookmark');
    await archive.update('copies', {'version': 8}, where: 'slot=1');
    await archive.execute('DROP TABLE main.room_1');
    await restoreBackup(second);
    expect(await db.query('room'), isEmpty);
    expect((await db.query('purchases')).single['item'], 'bookmark');
    await archive.update('copies', {'version': 7}, where: 'slot=1');
    await archive.execute('DROP TABLE main.purchases_1');
    await restoreBackup(second);
    expect(await db.query('purchases'), isEmpty);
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
    await expectLater(restoreBackup(third), throwsFormatException);
    expect((await db.query('notes')).single['body'], 'Вторая');
    expect((await db.query('completions')).single['activity_id'], id);
  });
}
