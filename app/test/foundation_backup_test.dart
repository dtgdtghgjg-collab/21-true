import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString(),
    }));

void main() {
  test('Профиль и правила напоминаний переносятся, маркер локальный', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('app21-v4-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    const day = '2027-01-01';
    await db.insert('notes', {'day': day, 'body': 'Дневник'});
    await db.insert('user_profile', {'id': 1, 'first_name': 'Аня'});
    await db
        .insert('user_profile_fields', {'label': 'Город', 'value': 'Место'});
    await db.insert('reminder_rules',
        {'category': 'water', 'day': '', 'hour': 9, 'minute': 5, 'repeat': 1});
    await db.insert('reminder_settings', {'category': 'sleep', 'enabled': 0});
    await db.insert('reminder_meta', {'key': 'local_only', 'value': '1'});
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    final tables = payload['tables'] as Map<String, dynamic>;
    expect(tables.containsKey('reminder_meta'), isFalse);
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    await db.update('notes', {'body': 'Новая заметка'});
    await db.delete('user_profile');
    await db.delete('reminder_rules');
    final invalid = {
      ...tables,
      'notes': [
        {'day': '2027-02-31', 'body': 'Невозможная дата'}
      ],
    };
    final invalidCopy =
        JournalBackup.read(signed({...payload, 'tables': invalid}));
    await expectLater(invalidCopy.validate(), throwsFormatException);
    await expectLater(invalidCopy.restore(), throwsFormatException);
    expect((await db.query('notes')).single['body'], 'Новая заметка');
    final truncatedPng = base64Encode([
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
      0,
      0,
      0,
      13,
      73,
      72,
      68,
      82,
      0,
      0,
      1,
      128,
      0,
      0,
      1,
      128,
      8,
      6,
      0,
      0,
      0,
      164,
      199,
      181,
      191
    ]);
    final profile = Map<String, dynamic>.of(tables['user_profile'][0]);
    profile['avatar_base64'] = truncatedPng;
    final badAvatar = JournalBackup.read(signed({
      ...payload,
      'tables': {
        ...tables,
        'user_profile': [profile]
      }
    }));
    await expectLater(badAvatar.validate(), throwsFormatException);
    await expectLater(badAvatar.restore(), throwsFormatException);
    expect((await db.query('notes')).single['body'], 'Новая заметка');
    await copy.restore();
    expect((await db.query('notes')).single['body'], 'Дневник');
    expect((await db.query('user_profile')).single['first_name'], 'Аня');
    expect((await db.query('user_profile_fields')).single['label'], 'Город');
    expect((await db.query('reminder_rules')).single['hour'], 9);
    expect((await db.query('reminder_settings')).single['enabled'], 0);
    expect((await db.query('reminder_meta')).map((r) => r['key']),
        unorderedEquals(['local_only', 'legacy_migrated', 'reset_needed']));
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

    final legacy = Map<String, dynamic>.of(tables);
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
      legacy.remove(table);
    }
    final old = JournalBackup.read(
        signed({...payload, 'version': 3, 'tables': legacy}));
    await old.validate();
    await old.restore();
    expect(await db.query('user_profile'), isEmpty);
    expect(await db.query('reminder_rules'), isEmpty);
    expect((await db.query('notes')).single['body'], 'Дневник');
  });

  test(
      'Локальная копия проверяется до восстановления; старый формат допускается',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('app21-copy-check-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final moment = DateTime(2027, 1, 1);
    final day = dayKey(moment);
    await db.insert('notes', {'day': day, 'body': 'Было'});
    final activity = await db.insert('activities',
        {'title': 'Дело', 'habit': 0, 'start_day': day, 'interval_days': 1});
    await setCompletion(db, activity, day, true);

    // The previous archive schema must upgrade without inventing hashes.
    final oldArchive = await openDatabase('app21-backups.db', version: 1,
        onCreate: (db, _) async {
      await db.execute('CREATE TABLE settings(days INTEGER NOT NULL)');
      await db.insert('settings', {'days': 1});
      await db.execute('CREATE TABLE copies(slot INTEGER PRIMARY KEY, '
          'created INTEGER NOT NULL, version INTEGER NOT NULL)');
    });
    await oldArchive.close();
    expect(await backupIfDue(at: moment, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(() async {
      await archive.close();
      await db.close();
      await dir.delete(recursive: true);
    });
    expect((await archive.query('copies')).single['sha256'], isA<String>());
    await validateLocalBackup(moment);
    await db.update('notes', {'body': 'Оставить'});
    await archive.update('notes_0', {'body': 'Искажение'});
    await expectLater(validateLocalBackup(moment), throwsFormatException);
    await expectLater(restoreBackup(moment), throwsFormatException);
    expect((await db.query('notes')).single['body'], 'Оставить');
    await archive.update('notes_0', {'body': 'Было'});
    await validateLocalBackup(moment);
    await restoreBackup(moment);
    expect((await db.query('notes')).single['body'], 'Было');

    await archive.update('copies', {'version': 11, 'sha256': null});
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
      await archive.execute('DROP TABLE main.${table}_0');
    }
    await validateLocalBackup(moment);
    await restoreBackup(moment);
    expect((await db.query('completions')).single['activity_id'], activity);
    // Even old copies without a checksum must satisfy foreign keys.
    await archive.update('completions_0', {'activity_id': activity + 999});
    await expectLater(
        validateLocalBackup(moment), throwsA(isA<DatabaseException>()));
    await expectLater(restoreBackup(moment), throwsA(isA<DatabaseException>()));
    expect((await db.query('completions')).single['activity_id'], activity);
  });
}
