import 'dart:convert';
import 'dart:io';

import 'package:app21/activity_progress.dart';
import 'package:app21/backups.dart';
import 'package:app21/chronicle.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUp(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('Миграция v12 сохраняет старые отметки; фактическое время неизвестно',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-legacy-details-');
    await databaseFactory.setDatabasesPath(dir.path);
    var db =
        await openDatabase('app21.db', version: 12, onCreate: (db, _) async {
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
    });
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    const day = '2026-12-31';
    final id = await db.insert('activities', {
      'title': 'Чтение',
      'habit': 0,
      'start_day': day,
      'interval_days': 1,
      'reward': 4,
      'rank': 'F'
    });
    await db.insert('completions', {'activity_id': id, 'day': day});
    await db.insert('completion_changes',
        {'activity_id': id, 'recorded_at': 123, 'new_day': day});
    await db.close();
    db = await openJournal();
    final detail = (await db.query('completion_details')).single;
    expect(detail['title'], 'Чтение');
    expect(detail['reward'], 4);
    expect(detail['provenance'], 'legacy_estimate');
    expect(detail['created_at'], isNull);
    expect(detail['event_minute'], isNull);
    expect(await db.query('completion_change_details'), isEmpty);
    expect((await db.query('completion_changes')).single['recorded_at'], 123);
    await db.update('activities', {'title': 'Новое название', 'reward': 15},
        where: 'id=?', whereArgs: [id]);
    expect((await readProgress(DateTime.parse(day))).xp, 4);
    expect(
        (await chronicleWeek(day))
            .where((r) => r['kind'] == 1)
            .single['detail'],
        'Чтение');
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Отметка, перенос, редактирование и отмена сохраняют snapshot и журнал',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-details-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    const from = '2026-12-31', to = '2027-01-01';
    final id = await db.insert('activities', {
      'title': 'Чтение',
      'habit': 0,
      'start_day': from,
      'interval_days': 1,
      'reward': 4,
      'rank': 'F'
    });
    await setCompletion(db, id, from, true, eventMinute: 22 * 60 + 30);
    await setCompletion(db, id, from, true, eventMinute: 10);
    final initial = (await db.query('completion_details')).single;
    expect(initial['provenance'], 'captured');
    expect(initial['created_at'], isA<int>());
    expect(initial['event_minute'], 1350);
    expect(await db.query('completion_changes'), hasLength(1));
    await db.update('activities', {'title': 'Изменено', 'reward': 99},
        where: 'id=?', whereArgs: [id]);
    expect((await readProgress(DateTime.parse(from))).xp, 4);
    expect(await moveCompletion(db, id, from, to), isTrue);
    var detail = (await db.query('completion_details')).single;
    expect(detail['day'], to);
    expect(detail['title'], 'Чтение');
    expect(detail['reward'], 4);
    expect(detail['created_at'], initial['created_at']);
    expect(detail['event_minute'], 1350);
    expect(
        await moveCompletion(db, id, to, to, changeTime: true, eventMinute: 60),
        isTrue);
    expect(
        await moveCompletion(db, id, to, to, changeTime: true, eventMinute: 60),
        isFalse);
    expect(await moveCompletion(db, id, to, to, changeTime: true), isTrue);
    detail = (await db.query('completion_details')).single;
    expect(detail['event_minute'], isNull);
    expect(detail['created_at'], initial['created_at']);
    expect((await readProgress(DateTime.parse(from))).xp, 0);
    expect((await readProgress(DateTime.parse(to))).xp, 4);
    await setCompletion(db, id, to, false);
    await setCompletion(db, id, to, false);
    expect(await db.query('completion_details'), isEmpty);
    expect((await readProgress(DateTime.parse(to))).xp, 0);
    final details =
        await db.query('completion_change_details', orderBy: 'change_id');
    expect(details, hasLength(5));
    expect(details.map((r) => (r['old_event_minute'], r['new_event_minute'])),
        [(null, 1350), (1350, 1350), (1350, 60), (60, null), (null, null)]);
    expect(
        details.every((r) =>
            r['title'] == 'Чтение' && r['created_at'] == initial['created_at']),
        isTrue);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'Новая копия сохраняет snapshot, v4 восстанавливает только известные данные',
      () async {
    final dir =
        await Directory.systemTemp.createTemp('app21-details-transfer-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    const day = '2027-01-01';
    final id = await db.insert('activities', {
      'title': 'Чтение',
      'habit': 0,
      'start_day': day,
      'interval_days': 1,
      'reward': 4
    });
    await setCompletion(db, id, day, true, eventMinute: 35);
    await db.update('activities', {'title': 'Другая запись', 'reward': 8},
        where: 'id=?', whereArgs: [id]);
    final bytes = await exportJournal();
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    await setCompletion(db, id, day, false);
    await copy.restore();
    expect((await db.query('completion_details')).single['event_minute'], 35);
    expect((await readProgress(DateTime.parse(day))).xp, 4);
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    payload['version'] = 4;
    payload['tables'].remove('completion_details');
    payload['tables'].remove('completion_change_details');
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
    final oldBytes = utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));
    final old = JournalBackup.read(oldBytes);
    await old.validate();
    await old.restore();
    final detail = (await db.query('completion_details')).single;
    expect(detail['provenance'], 'legacy_estimate');
    expect(detail['title'], 'Другая запись');
    expect(detail['created_at'], isNull);
    expect(detail['event_minute'], isNull);
    expect(await db.query('completion_change_details'), isEmpty);
    expect(await db.query('completion_changes'), hasLength(1));
  });
  test('Новый слот хранит snapshot, прежняя контрольная сумма v12 читается',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-details-local-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final moment = DateTime.utc(2027, 1, 1), day = dayKey(moment);
    final id = await db.insert('activities', {
      'title': 'Читать',
      'habit': 0,
      'start_day': day,
      'interval_days': 1,
      'reward': 2
    });
    await setCompletion(db, id, day, true, eventMinute: 10);
    final payload = jsonDecode(utf8.decode(await exportJournal()))['payload']
        as Map<String, dynamic>;
    final legacyTables = (payload['tables'] as Map<String, dynamic>).keys.where(
        (name) =>
            name != 'completion_details' &&
            name != 'completion_change_details' &&
            name != 'activity_revisions' &&
            name != 'activity_occurrence_overrides' &&
            name != 'activity_schedule_changes' &&
            name != 'note_metadata' &&
            name != 'measure_metadata' &&
            name != 'character_cycles' &&
            name != 'progress_tags' &&
            name != 'character_baselines' &&
            name != 'character_archive' &&
            name != 'cycle_purchases' &&
            name != 'cycle_room' &&
            name != 'activity_families' &&
            name != 'activity_reward_modes' &&
            name != 'revision_reward_modes' &&
            name != 'cycle_cutoffs' &&
            name != 'reward_sources' &&
            name != 'activity_source_details' &&
            name != 'source_tags' &&
            name != 'completion_source_links' &&
            name != 'activity_day_claims' &&
            name != 'focus_source_links' &&
            name != 'measure_source_links' &&
            name != 'measure_day_claims' &&
            name != 'project_reward_ranks' &&
            name != 'project_source_links' &&
            name != 'project_source_details' &&
            name != 'reward_ledger' &&
            name != 'project_boss_images' &&
            name != 'project_victory_details' &&
            name != 'project_step_victory_names' &&
            name != 'workout_metadata' &&
            name != 'workout_fields' &&
            name != 'calendar_moods' &&
            name != 'calendar_mood_emotions' &&
            name != 'calendar_events' &&
            name != 'media_assets' &&
            name != 'sound_packs' &&
            name != 'sound_pack_rules' &&
            name != 'sound_preferences' &&
            name != 'wallpaper_choices' &&
            name != 'wallpaper_settings' &&
            name != 'wallpaper_rules' &&
            name != 'visual_preferences' &&
            name != 'real_items' &&
            name != 'real_item_uses' &&
            name != 'real_item_use_note_links' &&
            name != 'daily_event_settings' &&
            name != 'daily_event_rolls' &&
            name != 'skill_template_links' &&
            name != 'note_attachments' &&
            name != 'note_labels');
    expect(await backupIfDue(at: moment, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(() async {
      await archive.close();
      await db.close();
      await dir.delete(recursive: true);
    });
    await setCompletion(db, id, day, false);
    await restoreBackup(moment);
    expect((await db.query('completion_details')).single['event_minute'], 10);

    // The v12 checksum excludes v13 tables. This fixture reproduces the
    // earlier canonical digest for a snapshot with no table over 256 rows.
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 12, moment.millisecondsSinceEpoch]);
    for (final name in legacyTables) {
      final columns =
          (await archive.rawQuery('PRAGMA main.table_info(${name}_0)'))
              .map((c) => c['name'])
              .toList();
      append([name, columns]);
      final rows = await archive.rawQuery(
          'SELECT rowid AS __snapshot_rowid,* FROM main.${name}_0 ORDER BY rowid');
      if (rows.isNotEmpty) {
        append([
          for (final row in rows)
            [row['__snapshot_rowid'], for (final column in columns) row[column]]
        ]);
      }
    }
    final digest = sha256.convert(utf8.encode(buffer.toString())).toString();
    await archive.update('copies', {'version': 12, 'sha256': digest},
        where: 'slot=0');
    await archive.execute('DROP TABLE main.completion_details_0');
    await archive.execute('DROP TABLE main.completion_change_details_0');
    await validateLocalBackup(moment);
    await restoreBackup(moment);
    final detail = (await db.query('completion_details')).single;
    expect(detail['title'], 'Читать');
    expect(detail['provenance'], 'legacy_estimate');
    expect(detail['created_at'], isNull);
    expect(detail['event_minute'], isNull);
    expect(await db.query('completion_change_details'), isEmpty);
  });
}
