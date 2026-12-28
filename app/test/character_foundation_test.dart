import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _foundation = [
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
];
Uint8List _file(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

void main() {
  setUp(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('Пустая база ожидает выбора стартовых значений, не создаёт лживый архив',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-cycle-empty-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final at = DateTime.utc(2027, 1, 1);
    await backupSettings();
    final archive = await openDatabase('app21-backups.db');
    addTearDown(() async {
      await archive.close();
      await db.close();
      await dir.delete(recursive: true);
    });
    final state = (await db.query('character_cycles')).single;
    expect(state['status'], 'pending');
    expect(state['rule_version'], 'slow_v2');
    expect(state['started_at'], isNull);
    expect(state['start_day'], isNull);
    expect(await db.query('character_archive'), isEmpty);
    expect(await db.query('character_baselines'), isEmpty);
    expect(await backupIfDue(at: at, manual: true), isFalse);
    await expectLater(
        db.insert('character_cycles',
            {'rule_version': 'legacy_v1', 'status': 'active'}),
        throwsA(isA<DatabaseException>()));
    await db.insert('notes', {'day': '2027-01-01', 'body': 'Личная запись'});
    await ensureCharacterFoundation(db);
    expect((await db.query('character_cycles')).single['status'], 'pending');
    expect(await db.query('character_archive'), isEmpty);
  });

  test(
      'v15→16: старый персонаж и сырой reward сохранены; архив ещё не запечатан',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-cycle-legacy-');
    await databaseFactory.setDatabasesPath(dir.path);
    var db =
        await openDatabase('app21.db', version: 15, onCreate: (db, _) async {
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
      await addEntryMetadata(db);
    });
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    const d = '2027-01-01';
    final day = DateTime.parse(d);
    await db.insert('notes', {'day': d, 'body': 'Сохранить'});
    await db.insert('profile_entries', {
      'kind': 'trait',
      'name': 'Память',
      'group_name': 'Интеллект',
      'baseline': 42
    });
    final first = await createActivity(
        db,
        {
          'title': '  Учить  Тему ',
          'habit': 0,
          'start_day': d,
          'interval_days': 1,
          'reward': 1,
          'rank': 'F',
          'traits': 'ПАМЯТЬ',
          'skills': 'Необычный навык'
        },
        at: day);
    final second = await createActivity(
        db,
        {
          'title': 'Другой проект',
          'habit': 0,
          'start_day': d,
          'interval_days': 1,
          'reward': 777,
          'rank': 'R'
        },
        at: day);
    await setCompletion(db, first, d, true);
    await setCompletion(db, second, d, true);
    await db.insert('purchases', {'item': 'bookmark', 'day': d, 'price': 3});
    await db.insert('room', {'slot': 1, 'item': 'bookmark'});
    final before = <String, List<Map<String, Object?>>>{
      for (final table in [
        'notes',
        'activities',
        'activity_revisions',
        'completions',
        'completion_details',
        'profile_entries',
        'purchases',
        'room'
      ])
        table: await db.query(table)
    };
    await db.close();
    db = await openJournal();
    final legacy = (await db.query('character_cycles')).single;
    expect(legacy['status'], 'active');
    expect(legacy['rule_version'], 'legacy_v1');
    expect(legacy['started_at'], isNull);
    expect(legacy['start_day'], isNull);
    expect(await db.query('character_archive'), isEmpty);
    for (final item in before.entries) {
      expect(await db.query(item.key), item.value);
    }
    final modes =
        await db.query('activity_reward_modes', orderBy: 'activity_id');
    expect(modes.map((r) => r['mode']), ['rank', 'manual']);
    expect(modes.every((r) => r['provenance'] == 'inferred'), isTrue);
    expect(
        (await db.query('activity_families',
                where: 'activity_id=?', whereArgs: [first]))
            .single['family_key'],
        'учить тему');
    expect(
        (await db.query('completion_details',
                where: 'activity_id=?', whereArgs: [second]))
            .single['reward'],
        777);
    final tags = await db.query('progress_tags', orderBy: 'id');
    expect(tags, hasLength(2));
    expect(tags.where((t) => t['kind'] == 'trait').single['profile_name'],
        'Память');
    expect(
        tags.where((t) => t['kind'] == 'skill').single['profile_name'], isNull);
    expect((await db.query('character_baselines')).single['value'], 42);
    expect((await db.query('cycle_purchases')).single['price'], 3);
    expect((await db.query('cycle_room')).single['item'], 'bookmark');
    await ensureCharacterFoundation(db);
    expect(await db.query('character_cycles'), hasLength(1));
    expect(await db.query('progress_tags'), hasLength(2));
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'Архив запечатан; новый формат и локальные копии сохраняют цикл, v7/v15 восстанавливают старые факты',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-cycle-backup-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final at = DateTime.utc(2027, 1, 2), day = dayKey(at);
    await db.insert('notes', {'day': day, 'body': 'Личный текст'});
    await db.insert('activities', {
      'title': 'Старое дело',
      'habit': 0,
      'start_day': day,
      'interval_days': 1,
      'reward': 999,
      'rank': 'R'
    });
    // Explicit schema fixture only: no activation API or game reset is exposed.
    final id = (await db.query('character_cycles')).single['id'] as int;
    await db.update(
        'character_cycles', {'rule_version': 'legacy_v1', 'status': 'active'},
        where: 'id=?', whereArgs: [id]);
    await ensureCharacterFoundation(db);
    const sealed =
        '{"format":"21-character-archive","version":1,"xp":999,"rank":"F"}';
    final sealedRow = {
      'cycle_id': id,
      'format_version': 1,
      'snapshot_json': sealed,
      'snapshot_sha256': sha256.convert(utf8.encode(sealed)).toString()
    };
    await expectLater(db.insert('character_archive', sealedRow),
        throwsA(isA<DatabaseException>()));
    await db.update(
        'character_cycles',
        {
          'status': 'archived',
          'closed_at': at.millisecondsSinceEpoch,
          'closed_day': day
        },
        where: 'id=?',
        whereArgs: [id]);
    await db.insert('character_archive', sealedRow);
    await expectLater(
        db.update('character_archive', {'snapshot_json': '{}'},
            where: 'cycle_id=?', whereArgs: [id]),
        throwsA(isA<DatabaseException>()));
    await expectLater(
        db.update('character_cycles',
            {'status': 'active', 'closed_at': null, 'closed_day': null},
            where: 'id=?', whereArgs: [id]),
        throwsA(isA<DatabaseException>()));
    await db.insert('character_cycles', {
      'rule_version': 'slow_v2',
      'status': 'active',
      'started_at': at.millisecondsSinceEpoch,
      'start_day': day
    });
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    final current = JournalBackup.read(bytes);
    await current.validate();
    expect(await backupIfDue(at: at, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(() async {
      await archive.close();
      await db.close();
      await dir.delete(recursive: true);
    });
    await db.update('notes', {'body': 'Другая'});
    await current.restore();
    expect(
        (await db.query('character_archive')).single['snapshot_json'], sealed);
    expect((await db.query('notes')).single['body'], 'Личный текст');
    expect(await db.query('character_cycles'), hasLength(2));
    await restoreBackup(at);
    expect((await db.query('character_archive')).single['snapshot_sha256'],
        sealedRow['snapshot_sha256']);
    final oldTables =
        Map<String, dynamic>.of(payload['tables'] as Map<String, dynamic>);
    for (final name in _foundation) {
      oldTables.remove(name);
    }
    final old = JournalBackup.read(
        _file({...payload, 'version': 7, 'tables': oldTables}));
    await old.validate();
    await old.restore();
    expect((await db.query('character_cycles')).single['rule_version'],
        'legacy_v1');
    expect((await db.query('character_cycles')).single['started_at'], isNull);
    expect(await db.query('character_archive'), isEmpty);
    expect((await db.query('activities')).single['reward'], 999);

    final digest = StringBuffer();
    void append(Object value) => digest.writeln(jsonEncode(value));
    append([0, 15, at.millisecondsSinceEpoch]);
    for (final name in oldTables.keys) {
      final cols = (await archive.rawQuery('PRAGMA main.table_info(${name}_0)'))
          .map((r) => r['name'])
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
          'version': 15,
          'sha256': sha256.convert(utf8.encode(digest.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _foundation) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(at);
    await restoreBackup(at);
    expect(await db.query('character_archive'), isEmpty);
    expect((await db.query('character_cycles')).single['rule_version'],
        'legacy_v1');
    expect((await db.query('notes')).single['body'], 'Личный текст');
    expect((await db.query('activities')).single['reward'], 999);
  });
}
