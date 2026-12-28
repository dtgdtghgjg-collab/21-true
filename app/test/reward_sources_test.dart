import 'dart:convert';
import 'dart:io';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:app21/reward_sources.dart';
import 'package:app21/reward_reconciliation.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _newTables = [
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

Future<void> expectXp(Database db, int cycle, int xp) async {
  final value = (await db.rawQuery(
          "SELECT COALESCE(sum(delta),0) FROM reward_ledger WHERE cycle_id=? AND asset='xp'",
          [cycle]))
      .single
      .values
      .single;
  expect(value, xp);
}

Future<int> task(Database db, String title, String start,
        {String rank = 'F', int reward = 1}) =>
    db.insert('activities', {
      'title': title,
      'habit': 0,
      'start_day': start,
      'interval_days': 1,
      'rank': rank,
      'reward': reward
    });

Future<int> owner(Database db, int id, String day) async {
  final rows = await db.rawQuery(
      'SELECT s.cycle_id FROM completion_source_links l '
      'JOIN reward_sources s ON s.id=l.source_id WHERE l.activity_id=? AND l.day=?',
      [id, day]);
  return rows.single['cycle_id'] as int;
}

Future<int> sourceOf(Database db, int id, String day) async =>
    (await db.query('completion_source_links',
            where: 'activity_id=? AND day=?', whereArgs: [id, day]))
        .single['source_id'] as int;

Future<int> activeFixture(Database db, DateTime start) async {
  final current = (await db.query('character_cycles')).single;
  await db.update(
      'character_cycles',
      {
        'status': 'active',
        'rule_version': 'slow_v2',
        'started_at': start.millisecondsSinceEpoch,
        'start_day': dayKey(start)
      },
      where: 'id=?',
      whereArgs: [current['id']]);
  await db.insert('cycle_cutoffs', {
    'cycle_id': current['id'],
    'start_minute': start.hour * 60 + start.minute
  });
  return current['id'] as int;
}

void main() {
  setUp(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
      'Старая отменённая отметка на cutover не получает новый XP; дата/время и lineage защищены',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-source-cutoff-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    final today = dayKey(start),
        yesterday = dayKey(DateTime(start.year, start.month, start.day - 1));
    final old = (await db.query('character_cycles')).single['id'] as int;
    await db.update(
        'character_cycles', {'status': 'active', 'rule_version': 'legacy_v1'},
        where: 'id=?', whereArgs: [old]);
    final cancelled = await task(db, 'Старая отметка', yesterday);
    await setCompletion(db, cancelled, today, true);
    await setCompletion(db, cancelled, today, false);
    await db.transaction((tx) => backfillHistoricalRewardSources(tx));
    final tombstone = (await db.query('activity_day_claims',
            where: 'activity_id=? AND day=?', whereArgs: [cancelled, today]))
        .single;
    expect(tombstone['owner_cycle_id'], old);
    await db.update(
        'character_cycles',
        {
          'status': 'archived',
          'closed_at': start.millisecondsSinceEpoch,
          'closed_day': today
        },
        where: 'id=?',
        whereArgs: [old]);
    final cycle = await db.insert('character_cycles', {
      'status': 'active',
      'rule_version': 'slow_v2',
      'started_at': start.millisecondsSinceEpoch,
      'start_day': today
    });
    await db.insert('cycle_cutoffs',
        {'cycle_id': cycle, 'start_minute': start.hour * 60 + start.minute});
    final fresh = await task(db, 'Новое действие', yesterday);
    await setCompletion(db, fresh, today, true);
    final stable = await sourceOf(db, fresh, today);
    expect(await owner(db, fresh, today), cycle);
    expect(
        (await db.query('completion_details',
                where: 'activity_id=? AND day=?', whereArgs: [fresh, today]))
            .single['reward'],
        5);
    await expectXp(db, cycle, 5);
    await setCompletion(db, cancelled, today, true);
    expect(await owner(db, cancelled, today), old);
    await expectXp(db, cycle, 5);

    if (start.hour * 60 + start.minute > 0) {
      final earlier = await task(db, 'Утром', yesterday);
      await setCompletion(db, earlier, today, true,
          eventMinute: start.hour * 60 + start.minute - 1);
      expect(await owner(db, earlier, today), old);
      await expectXp(db, cycle, 5);
    }
    expect(await moveCompletion(db, fresh, today, yesterday), isTrue);
    expect(await sourceOf(db, fresh, yesterday), stable);
    await expectXp(db, cycle, 0);
    expect(await moveCompletion(db, fresh, yesterday, today), isTrue);
    expect(await sourceOf(db, fresh, today), stable);
    await expectXp(db, cycle, 5);
    await setCompletion(db, fresh, today, false);
    await expectXp(db, cycle, 0);
    await setCompletion(db, fresh, today, true);
    final replacement = await sourceOf(db, fresh, today);
    expect(replacement, isNot(stable));
    expect(
        (await db.query('reward_sources',
                where: 'id=?', whereArgs: [replacement]))
            .single['previous_source_id'],
        stable);
    await expectXp(db, cycle, 5);
    final invalid =
        await task(db, 'Ручная старая награда', today, rank: 'R', reward: 777);
    await setCompletion(db, invalid, today, true);
    final bad = (await db.query('activity_source_details',
            where: 'activity_id=?', whereArgs: [invalid]))
        .single;
    expect(bad['base_xp'], 777);
    expect(bad['awardable'], 0);
    await expectXp(db, cycle, 5);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'Фокус, измерения и победа привязывают стабильный факт, а не пересчитывают прошлое',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-source-types-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final now = DateTime(2027, 1, 2, 10),
        today = dayKey(now),
        yesterday = '2027-01-01';
    final cycle = await activeFixture(db, now);
    final old = await db.insert('focus', {
      'task': 'До старта',
      'started':
          now.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch,
      'ends': now.add(const Duration(minutes: 20)).millisecondsSinceEpoch,
      'day': today,
      'active': 0
    });
    final oldSource =
        await db.transaction((tx) => bindFocusSource(tx, old, at: now));
    expect(
        (await db
                .query('reward_sources', where: 'id=?', whereArgs: [oldSource]))
            .single['cycle_id'],
        isNull);
    final f = await db.insert('focus', {
      'task': 'Новая сессия',
      'started': now.millisecondsSinceEpoch,
      'ends': now.add(const Duration(minutes: 25)).millisecondsSinceEpoch,
      'day': today,
      'active': 1
    });
    final source =
        await db.transaction((tx) => bindFocusSource(tx, f, at: now));
    await db.transaction((tx) async {
      await deactivateFocusSource(tx, f);
      await tx.delete('focus', where: 'id=?', whereArgs: [f]);
    });
    final f2 = await db.insert('focus', {
      'task': 'Повтор',
      'started': now.millisecondsSinceEpoch,
      'ends': now.add(const Duration(minutes: 25)).millisecondsSinceEpoch,
      'day': today,
      'active': 0
    });
    final second =
        await db.transaction((tx) => bindFocusSource(tx, f2, at: now));
    expect(second, isNot(source));
    await db.insert('measures',
        {'kind': 'steps', 'day': yesterday, 'amount': 8000, 'goal': 8000});
    final historical = await db.transaction(
        (tx) => bindMeasureSource(tx, 'steps', yesterday, at: now));
    expect(
        (await db.query('reward_sources',
                where: 'id=?', whereArgs: [historical]))
            .single['cycle_id'],
        isNull);
    await db.insert('measures',
        {'kind': 'water', 'day': today, 'amount': 2000, 'goal': 2000});
    final water = await db
        .transaction((tx) => bindMeasureSource(tx, 'water', today, at: now));
    expect(
        await db.transaction(
            (tx) => bindMeasureSource(tx, 'water', today, at: now)),
        water);
    final project = await db.insert(
        'projects', {'title': 'Победа', 'deadline': today, 'won_on': today});
    await db
        .insert('project_reward_ranks', {'project_id': project, 'rank': 'B'});
    final boss =
        await db.transaction((tx) => bindBossSource(tx, project, 'B', at: now));
    expect(
        await db.transaction((tx) => bindBossSource(tx, project, 'B', at: now)),
        boss);
    await db.transaction(
        (tx) => reconcileRewards(tx, at: now.add(const Duration(minutes: 30))));
    await expectXp(db, cycle, 60);
    expect(
        (await db.query('reward_sources', where: 'id=?', whereArgs: [source]))
            .single['active'],
        0);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'Portable v9 keeps source claims and cutoff; legacy v8/local16 infer history without paying XP',
      () async {
    final dir = await Directory.systemTemp.createTemp('app21-source-backup-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    final at = DateTime.now(), day = dayKey(at);
    final cycle = await activeFixture(db, at);
    final id = await task(db, 'Проверка', day);
    await setCompletion(db, id, day, true);
    final source = await sourceOf(db, id, day);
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
    await setCompletion(db, id, day, false);
    await current.restore();
    expect(await sourceOf(db, id, day), source);
    expect((await db.query('cycle_cutoffs')).single['cycle_id'], cycle);
    await expectXp(db, cycle, 5);

    final tables = Map<String, dynamic>.of(payload['tables']);
    for (final name in _newTables) {
      tables.remove(name);
    }
    final oldPayload = {...payload, 'version': 8, 'tables': tables};
    final older = JournalBackup.read(utf8.encode(jsonEncode({
      'payload': oldPayload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(oldPayload))).toString()
    })));
    await older.validate();
    await older.restore();
    expect(await db.query('reward_ledger'), isEmpty);
    final rebound = await sourceOf(db, id, day);
    expect(
        (await db.query('reward_sources', where: 'id=?', whereArgs: [rebound]))
            .single['rule_version'],
        'history');
    expect((await db.query('completion_details')).single['reward'], 5);

    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 16, at.millisecondsSinceEpoch]);
    for (final name in tables.keys) {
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
          'version': 16,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _newTables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(at);
    await restoreBackup(at);
    expect(await db.query('reward_ledger'), isEmpty);
    expect(await db.query('cycle_cutoffs'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
