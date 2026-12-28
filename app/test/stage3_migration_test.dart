import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/chronicle.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _tables = ['project_step_links', 'project_step_history'];
const _day = '2026-12-27';

Uint8List _file(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString(),
    }));

void main() {
  setUp(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  for (final previous in [9, 10, 11]) {
    test('Миграция v$previous сохраняет обычные этапы без выдуманной даты',
        () async {
      final dir =
          await Directory.systemTemp.createTemp('app21-project-migrate-');
      await databaseFactory.setDatabasesPath(dir.path);
      var db = await openDatabase('app21.db', version: previous,
          onCreate: (db, _) async {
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
        if (previous >= 10) await addCompletionChanges(db);
        if (previous >= 11) await addProjectCalendar(db);
      });
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      await db.insert('notes', {'day': _day, 'body': 'Старая заметка'});
      await db
          .insert('projects', {'id': 1, 'title': 'Экзамен', 'deadline': _day});
      await db.insert('project_steps',
          {'id': 1, 'project_id': 1, 'title': 'Тема', 'done': 1});
      await db.insert('activities', {
        'id': 5,
        'title': 'Читать',
        'habit': 0,
        'start_day': _day,
        'interval_days': 1
      });
      if (previous >= 10) {
        await db.insert('completion_changes',
            {'activity_id': 5, 'recorded_at': 123, 'new_day': _day});
      }
      await db.close();
      db = await openJournal();
      expect(await db.getVersion(), journalSchemaVersion);
      expect((await db.query('project_steps')).single['done'], 1);
      expect((await db.query('notes')).single['body'], 'Старая заметка');
      expect(await db.query('completion_changes'),
          hasLength(previous >= 10 ? 1 : 0));
      for (final table in _tables) {
        expect(await db.query(table), isEmpty);
      }
      await db.insert(
          'project_step_links', {'step_id': 1, 'activity_id': 5, 'day': _day});
      await db.insert('project_step_history', {'step_id': 1, 'day': _day});
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await db.delete('project_steps');
      for (final table in _tables) {
        expect(await db.query(table), isEmpty);
      }
    });
  }

  test('Файлы v1–9 и копии прежних схем: связи, даты и атомарная замена',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-project-backups-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final at = DateTime.parse(_day);
    await db.insert('notes', {'day': _day, 'body': 'Первая'});
    await db.insert('activities', {
      'id': 5,
      'title': 'Учить',
      'habit': 0,
      'start_day': _day,
      'interval_days': 1
    });
    await setCompletion(db, 5, _day, true);
    await db.insert('projects', {
      'id': 1,
      'title': 'Босс',
      'deadline': _day,
      'won_on': _day,
      'memory': 'Сдал'
    });
    await db.insert('project_steps',
        {'id': 1, 'project_id': 1, 'title': 'Тема', 'done': 1});
    await db.insert(
        'project_step_links', {'step_id': 1, 'activity_id': 5, 'day': _day});
    await db.insert('project_step_history', {'step_id': 1, 'day': _day});
    expect(
        (await chronicleWeek(_day))
            .where((row) => row['kind'] == 4)
            .single['detail'],
        'Босс · Сдал');
    final current = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(current))['payload'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    final tables = payload['tables'] as Map<String, dynamic>;
    final legacy = Map<String, dynamic>.of(tables);
    for (final name in [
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
      legacy.remove(name);
    }
    for (final name in _tables) {
      legacy.remove(name);
    }
    expect(() => JournalBackup.read(_file({...payload, 'tables': legacy})),
        throwsFormatException);
    expect(await backupIfDue(at: at, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(() async {
      await archive.close();
      await db.close();
      await dir.delete(recursive: true);
    });
    Future<void> expectStage3(bool present) async {
      for (final name in _tables) {
        final rows = await db.query(name);
        if (present) {
          expect(rows.single['step_id'], 1);
          expect(rows.single['day'], _day);
        } else {
          expect(rows, isEmpty);
        }
      }
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    }

    for (final name in _tables) {
      await db.delete(name);
    }
    await restoreBackup(at);
    await expectStage3(true);
    await archive.update('copies', {'version': 10, 'sha256': null},
        where: 'slot=0');
    for (final name in _tables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await restoreBackup(at);
    await expectStage3(false);
    expect(await db.query('completion_changes'), hasLength(1));
    for (final version in [2, 1]) {
      await JournalBackup.read(current).restore();
      await expectStage3(true);
      if (version == 1) legacy.remove('completion_changes');
      await JournalBackup.read(
          _file({...payload, 'version': version, 'tables': legacy})).restore();
      await expectStage3(false);
      expect(await db.query('completion_changes'),
          hasLength(version == 2 ? 1 : 0));
      expect((await db.query('projects')).single['memory'], 'Сдал');
    }
    await JournalBackup.read(current).restore();
    await db.update('notes', {'body': 'Оставить при ошибке'});
    final badTables = {
      ...tables,
      'project_step_links': [
        {'step_id': 1, 'activity_id': 999, 'day': _day}
      ],
    };
    final broken = JournalBackup.read(_file({...payload, 'tables': badTables}));
    await expectLater(broken.restore(), throwsA(isA<DatabaseException>()));
    await expectStage3(true);
    expect((await db.query('notes')).single['body'], 'Оставить при ошибке');
  });
}
