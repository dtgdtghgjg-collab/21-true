import 'dart:io';

import 'package:app21/backups.dart';
import 'package:app21/character_cycle_service.dart';
import 'package:app21/journal.dart';
import 'package:app21/reward_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late Directory directory;
  final at = DateTime(2026, 12, 28, 10, 30);
  final day = dayKey(at);

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    directory = await Directory.systemTemp.createTemp('app21-cycle-start-');
    await databaseFactory.setDatabasesPath(directory.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });

  Future<int> activity(String title, int reward,
          {String rank = 'F', String? mode}) =>
      createActivity(
          db,
          {
            'title': title,
            'habit': 0,
            'start_day': day,
            'interval_days': 1,
            'reward': reward,
            'rank': rank,
            if (mode != null) 'reward_mode': mode
          },
          at: at);

  Future<void> trait(String name, int baseline) async {
    await db.transaction((tx) async {
      await tx.insert('profile_entries', {
        'kind': 'trait',
        'name': name,
        'group_name': 'Mind',
        'baseline': baseline
      });
      await registerProfileTagIn(tx, 'trait', name, baseline);
    });
  }

  Future<int> activate(CharacterState p, Map<int, int> b) => startNewCharacter(
      expectedCycleId: p.expectedCycleId,
      previewToken: p.previewToken,
      baselines: b,
      at: at);

  test(
      'Fresh setup preserves real notes and definitions, chooses baseline with no fake archive',
      () async {
    await db.insert('notes', {'day': day, 'body': 'private note'});
    await trait('Patience', 42);
    await activity('Read', 1);
    final p = await readCharacterState(at: at);
    expect(p.needsCreation, isTrue);
    expect(p.willArchiveCurrent, isFalse);
    expect(p.current, isNull);
    expect(p.baselineChoices.single.priorBaseline, 42);
    final tag = p.baselineChoices.single.tagId;
    await expectLater(activate(p, {}), throwsA(isA<CharacterCycleProblem>()));
    expect(await hasActiveSlowCycle(db), isFalse);
    final id = await activate(p, {tag: 17});
    expect(id, p.expectedCycleId);
    expect(await hasActiveSlowCycle(db), isTrue);
    expect(await db.query('character_archive'), isEmpty);
    expect((await db.query('character_baselines')).single['value'], 17);
    expect((await db.query('profile_entries')).single['baseline'], 42);
    expect((await db.query('notes')).single['body'], 'private note');
    expect((await db.query('activities')).single['reward'], 1);
    expect((await db.query('cycle_cutoffs')).single['start_minute'], 630);
    expect(await db.query('reward_ledger'), isEmpty);
    await expectLater(
        activate(p, {tag: 17}), throwsA(isA<CharacterCycleProblem>()));
    final active = await readCharacterState(at: at);
    expect(active.canStartNew, isFalse);
    expect(active.current!.xp, 0);
    expect(active.current!.level, 1);
    expect(active.current!.rank, 'F');
    expect(active.current!.spendablePesetas, 0);
    await trait('Attention', 30);
    expect(await db.query('character_baselines'), hasLength(2));
  });

  test(
      'Stale preview fails atomically; pending facts are sealed exactly and claims never re-earn',
      () async {
    final a = await activity('Read', 1);
    await setCompletion(db, a, day, true, eventMinute: 620);
    await db.insert('purchases', {'item': 'bookmark', 'day': day, 'price': 3});
    await db.insert('room', {'slot': 1, 'item': 'bookmark'});
    await trait('Patience', 42);
    final stale = await readCharacterState(at: at);
    expect(stale.willArchiveCurrent, isTrue);
    expect(stale.current!.xp, greaterThan(0));
    final tag = stale.baselineChoices.single.tagId;
    await db.update('activities', {'title': 'Changed'},
        where: 'id=?', whereArgs: [a]);
    await expectLater(
        activate(stale, {tag: 11}), throwsA(isA<CharacterCycleProblem>()));
    expect(await db.query('character_archive'), isEmpty);
    expect(await hasActiveSlowCycle(db), isFalse);
    final fresh = await readCharacterState(at: at);
    final id = await activate(fresh, {tag: 11});
    expect(id, isNot(fresh.expectedCycleId));
    final state = await readCharacterState(at: at);
    final old = state.archived.single;
    expect(old.xp, fresh.current!.xp);
    expect(old.spentPesetas, fresh.current!.spentPesetas);
    expect(old.inventory.any((i) => i.itemKey == 'bookmark'), isTrue);
    expect(old.room.single.itemKey, 'bookmark');
    expect(old.traits.single.baseline, 42);
    expect(old.closedAt!.millisecondsSinceEpoch, at.millisecondsSinceEpoch);
    expect(state.current!.xp, 0);
    expect(state.current!.inventory, isEmpty);
    expect(await db.query('purchases'), hasLength(1));
    expect(await db.query('room'), hasLength(1));
    expect(await db.query('completions'), hasLength(1));
    await setCompletion(db, a, day, false);
    await setCompletion(db, a, day, true, eventMinute: 631);
    expect(await db.query('reward_ledger'), isEmpty);
    final after = await readCharacterState(at: at);
    expect(after.archived.single.xp, old.xp);
    expect(after.current!.xp, 0);
    final backup = JournalBackup.read(await exportJournal());
    await backup.validate();
    await backup.restore();
    expect((await readCharacterState(at: at)).archived.single.xp, old.xp);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'Activity mode is explicit for new slow definitions, old numeric snapshot stays immutable',
      () async {
    final a = await activity('Old default', 1);
    final imported = await activity('Old unusual manual', 777);
    final p = await readCharacterState(at: at);
    await activate(p, {});
    final old =
        (await activitiesOnDay(db, day)).firstWhere((r) => r['id'] == a);
    expect(old['reward'], 1);
    expect(old['effective_reward'], 5);
    final bad =
        (await activitiesOnDay(db, day)).firstWhere((r) => r['id'] == imported);
    expect(bad['reward'], 777);
    expect(bad['reward_valid'], isFalse);
    final manual = await activity('Custom', 5, mode: 'manual');
    final rank = await activity('Rank', 1, rank: 'E', mode: 'rank');
    final definitions = await activityDefinitions(db, at);
    expect(definitions.firstWhere((r) => r['id'] == manual)['reward_mode'],
        'manual');
    expect(definitions.firstWhere((r) => r['id'] == rank)['reward'], 10);
    await expectLater(activity('Invalid', 301, mode: 'manual'),
        throwsA(isA<ScheduleProblem>()));
    await setCompletion(db, manual, day, true, eventMinute: 631);
    await editActivity(
        db, manual, {'reward_mode': 'rank', 'rank': 'E', 'reward': 10},
        at: at);
    final completed =
        (await activitiesOnDay(db, day)).firstWhere((r) => r['id'] == manual);
    expect(completed['reward'], 5);
    expect(completed['reward_mode'], 'manual');
    expect(
        (await activityDefinitions(db, at))
            .firstWhere((r) => r['id'] == manual)['reward_mode'],
        'rank');
    expect(
        (await db.query('activities', where: 'id=?', whereArgs: [imported]))
            .single['reward'],
        777);
  });
}
