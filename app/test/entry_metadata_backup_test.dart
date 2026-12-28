import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:app21/measures.dart';
import 'package:app21/note_storage.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List _signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

void main() {
  setUp(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
      'v14→15: время старой записи неизвестно; новые и исправленные записи хранят реальные даты',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-entry-metadata-');
    await databaseFactory.setDatabasesPath(dir.path);
    var db =
        await openDatabase('app21.db', version: 14, onCreate: (db, _) async {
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
      await addActivityScheduleHistory(db);
    });
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    const legacy = '2027-01-01', fresh = '2027-01-02';
    await db.insert('notes', {'day': legacy, 'body': 'Старая запись'});
    await db.insert('measures',
        {'kind': 'sleep', 'day': legacy, 'amount': 420, 'goal': 480});
    await db.close();
    db = await openJournal();
    for (final table in ['note_metadata', 'measure_metadata']) {
      final row = (await db.query(table)).single;
      expect(row['created_at'], isNull);
      expect(row['updated_at'], isNull);
    }
    final now = DateTime.utc(2027, 1, 3, 10),
        clockRollback = now.subtract(const Duration(hours: 1));
    await saveNote(db, legacy, 'Исправлена', now: now);
    await saveMeasure(db, Measure.sleep, DateTime.parse(legacy), 450, 480,
        at: now);
    for (final table in ['note_metadata', 'measure_metadata']) {
      final row =
          (await db.query(table, where: 'day=?', whereArgs: [legacy])).single;
      expect(row['created_at'], isNull);
      expect(row['updated_at'], now.millisecondsSinceEpoch);
    }
    await saveNote(db, fresh, 'Новая', now: now);
    await saveMeasure(db, Measure.sleep, DateTime.parse(fresh), 470, 480,
        at: now);
    await saveNote(db, fresh, 'Исправлена при откате часов',
        now: clockRollback);
    await saveMeasure(db, Measure.sleep, DateTime.parse(fresh), 460, 480,
        at: clockRollback);
    for (final table in ['note_metadata', 'measure_metadata']) {
      final row =
          (await db.query(table, where: 'day=?', whereArgs: [fresh])).single;
      expect(row['created_at'], now.millisecondsSinceEpoch);
      expect(row['updated_at'], clockRollback.millisecondsSinceEpoch);
    }
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'Переносимый v7 и локальный v15 хранят даты; v6 и локальный v14 оставляют неизвестные NULL',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-entry-transfer-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final event = DateTime.utc(2027, 1, 1), now = DateTime.utc(2027, 1, 2, 9);
    final day = dayKey(event);
    await saveNote(db, day, 'Дневник вчера', now: now);
    await saveMeasure(db, Measure.sleep, event, 430, 480, at: now);
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    final tables = payload['tables'] as Map<String, dynamic>;
    final current = JournalBackup.read(bytes);
    await current.validate();
    final invalid = Map<String, dynamic>.of(tables);
    final note =
        Map<String, dynamic>.of((tables['note_metadata'] as List).single);
    note['created_at'] = 8640000000000001;
    invalid['note_metadata'] = [note];
    final invalidCopy =
        JournalBackup.read(_signed({...payload, 'tables': invalid}));
    await expectLater(invalidCopy.validate(), throwsFormatException);
    expect((await db.query('notes')).single['body'], 'Дневник вчера');

    expect(await backupIfDue(at: now, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(() async {
      await archive.close();
      await db.close();
      await dir.delete(recursive: true);
    });
    Future<void> verify({required bool known}) async {
      for (final table in ['note_metadata', 'measure_metadata']) {
        final row = (await db.query(table)).single;
        expect(row['day'], day);
        expect(row['created_at'], known ? now.millisecondsSinceEpoch : null);
        expect(row['updated_at'], known ? now.millisecondsSinceEpoch : null);
      }
      expect((await db.query('notes')).single['body'], 'Дневник вчера');
      expect((await db.query('measures')).single['kind'], 'sleep');
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    }

    await saveNote(db, day, 'Вторая запись',
        now: now.add(const Duration(minutes: 5)));
    await saveMeasure(db, Measure.sleep, event, 500, 480,
        at: now.add(const Duration(minutes: 5)));
    await current.restore();
    await verify(known: true);
    await saveNote(db, day, 'Вторая запись');
    await restoreBackup(now);
    await verify(known: true);
    final legacy = Map<String, dynamic>.of(tables)
      ..remove('note_metadata')
      ..remove('measure_metadata');
    for (final name in [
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
    final older = JournalBackup.read(
        _signed({...payload, 'version': 6, 'tables': legacy}));
    await older.validate();
    await older.restore();
    await verify(known: false);

    // A genuine v14 digest hashes the old table set, not the added metadata.
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 14, now.millisecondsSinceEpoch]);
    for (final name in legacy.keys) {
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
          'version': 14,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    await archive.execute('DROP TABLE main.note_metadata_0');
    await archive.execute('DROP TABLE main.measure_metadata_0');
    await validateLocalBackup(now);
    await restoreBackup(now);
    await verify(known: false);
  });
}
