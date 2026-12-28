import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/reward_reconciliation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const day = '2027-01-04';
final started = DateTime(2027, 1, 4, 9);
final at = DateTime(2027, 1, 6, 12);

Future<({Database db, int cycle})> openFixture() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final dir = Directory.systemTemp.createTempSync('app21-reconciliation-');
  await databaseFactory.setDatabasesPath(dir.path);
  final db = await openJournal();
  addTearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });
  final pending =
      (await db.query('character_cycles', where: "status='pending'"))
          .single['id'] as int;
  // This fixture explicitly constructs an active cycle; the reconciler itself
  // must never activate or close a character.
  await db.update(
      'character_cycles',
      {
        'status': 'active',
        'started_at': started.millisecondsSinceEpoch,
        'start_day': day,
      },
      where: 'id=?',
      whereArgs: [pending]);
  await db
      .insert('cycle_cutoffs', {'cycle_id': pending, 'start_minute': 9 * 60});
  return (db: db, cycle: pending);
}

Future<int> addSource(Database db, int cycle, String kind, String eventDay,
        {String ruleVersion = 'slow_v2'}) =>
    db.insert('reward_sources', {
      'cycle_id': cycle,
      'kind': kind,
      'rule_version': ruleVersion,
      'original_day': eventDay,
      'event_day': eventDay,
      'created_at': at.millisecondsSinceEpoch,
      'active': 1,
    });

Future<({int activity, int source})> addOrdinary(
    Database db, int cycle, String name,
    {String rank = 'F',
    int base = 5,
    String eventDay = day,
    int? eventMinute,
    String? family,
    int? tagId,
    String ruleVersion = 'slow_v2',
    bool awardable = true}) async {
  final activity = await db.insert('activities', {
    'title': name,
    'habit': 0,
    'start_day': eventDay,
    'interval_days': 1,
    'rank': rank,
    'reward': base,
  });
  await db.insert('completions', {'activity_id': activity, 'day': eventDay});
  await db.insert('completion_details', {
    'activity_id': activity,
    'day': eventDay,
    'title': name,
    'habit': 0,
    'rank': rank,
    'reward': base,
    'traits': '',
    'skills': '',
    'created_at': at.millisecondsSinceEpoch,
    'event_minute': eventMinute,
    'provenance': 'captured',
  });
  final source = await addSource(db, cycle, 'activity', eventDay,
      ruleVersion: ruleVersion);
  await db.insert('activity_source_details', {
    'source_id': source,
    'activity_id': activity,
    'family_key': family ?? name,
    'title': name,
    'habit': 0,
    'rank': rank,
    'reward_mode': 'rank',
    'base_xp': base,
    'awardable': awardable ? 1 : 0,
    'provenance': 'captured',
  });
  await db.insert('completion_source_links', {
    'activity_id': activity,
    'day': eventDay,
    'source_id': source,
  });
  await db.insert('activity_day_claims', {
    'activity_id': activity,
    'day': eventDay,
    'owner_cycle_id': cycle,
    'last_source_id': source,
  });
  if (tagId != null) {
    await db.insert('source_tags', {'source_id': source, 'tag_id': tagId});
  }
  return (activity: activity, source: source);
}

Future<int> addFocus(
    Database db, int cycle, DateTime start, int minutes) async {
  final focus = await db.insert('focus', {
    'task': 'Фокус',
    'started': start.millisecondsSinceEpoch,
    'ends': start.add(Duration(minutes: minutes)).millisecondsSinceEpoch,
    'day': day,
    'active': 0,
  });
  final source = await addSource(db, cycle, 'focus', day);
  await db
      .insert('focus_source_links', {'focus_id': focus, 'source_id': source});
  return source;
}

Future<void> addGoal(Database db, int cycle, String kind) async {
  await db.insert('measures', {
    'kind': kind,
    'day': day,
    'amount': 100,
    'goal': 100,
  });
  final source = await addSource(db, cycle, 'measure', day);
  await db.insert(
      'measure_source_links', {'kind': kind, 'day': day, 'source_id': source});
  await db.insert('measure_day_claims', {
    'kind': kind,
    'day': day,
    'owner_cycle_id': cycle,
    'last_source_id': source,
  });
}

Future<int> sumAsset(Database db, int cycle, String asset,
    {int? sourceId}) async {
  final value = (await db.rawQuery(
          'SELECT coalesce(sum(delta),0) AS total FROM reward_ledger WHERE cycle_id=? AND asset=?'
          '${sourceId == null ? '' : ' AND source_id=?'}',
          [cycle, asset, if (sourceId != null) sourceId]))
      .single['total'];
  return value as int;
}

void main() {
  test(
      'Reconcile excludes old/future/pre-cutoff and appends exact signed corrections',
      () async {
    final fixture = await openFixture();
    final db = fixture.db, cycle = fixture.cycle;
    final tag = await db.insert('progress_tags', {
      'kind': 'trait',
      'stable_key': 'test/memory',
      'canonical_name': 'память',
      'display_name': 'Память',
    });
    final first = await addOrdinary(db, cycle, 'Читать',
        family: 'чтение', eventMinute: 9 * 60, tagId: tag);
    final second = await addOrdinary(db, cycle, 'Читать ещё',
        family: 'чтение', eventMinute: 10 * 60, tagId: tag);
    final early = await addOrdinary(db, cycle, 'До сброса',
        rank: 'R', base: 300, eventMinute: 8 * 60);
    final future = await addOrdinary(db, cycle, 'Будущее',
        rank: 'R', base: 300, eventDay: '2027-01-07');
    final oldCycle = await db.insert('character_cycles', {
      'status': 'archived',
      'rule_version': 'legacy_v1',
      'closed_at': started.millisecondsSinceEpoch,
      'closed_day': day,
    });
    final old = await addOrdinary(db, oldCycle, 'Старый факт',
        ruleVersion: 'legacy_v1', base: 1, awardable: false);

    Future<void> reconcile() =>
        db.transaction((tx) => reconcileRewards(tx, at: at));
    await reconcile();
    expect(await sumAsset(db, cycle, 'xp'), 7);
    expect(await sumAsset(db, cycle, 'trait_xp'), 7);
    expect(await signedPesetaBalanceIn(db, cycle), 35);
    expect(await sumAsset(db, cycle, 'isotret'), 1);
    expect(await sumAsset(db, cycle, 'xp', sourceId: first.source), 5);
    expect(await sumAsset(db, cycle, 'xp', sourceId: second.source), 2);
    for (final excluded in [early.source, future.source, old.source]) {
      expect(
          await db.query('reward_ledger',
              where: 'source_id=?', whereArgs: [excluded]),
          isEmpty);
    }
    final count = (await db.query('reward_ledger')).length;
    await reconcile();
    expect((await db.query('reward_ledger')).length, count);

    await db.insert('cycle_purchases', {
      'cycle_id': cycle,
      'item': 'test-item',
      'day': day,
      'price': 30,
      'purchased_at': at.millisecondsSinceEpoch,
    });
    await db.insert('reward_ledger', {
      'cycle_id': cycle,
      'grant_key': 'purchase/test-item',
      'effective_day': day,
      'recorded_at': at.millisecondsSinceEpoch,
      'asset': 'peseta',
      'delta': -30,
      'entry_type': 'purchase',
      'reason': 'Покупка'
    });
    expect(await spendablePesetasIn(db, cycle), 5);
    // Correct only the actual time of the first existing mark.
    await db.update('completion_details', {'event_minute': 8 * 60},
        where: 'activity_id=? AND day=?', whereArgs: [first.activity, day]);
    await reconcile();
    expect(await sumAsset(db, cycle, 'xp', sourceId: first.source), 0);
    expect(await sumAsset(db, cycle, 'xp', sourceId: second.source), 5);
    expect(await sumAsset(db, cycle, 'xp'), 5);
    expect(await sumAsset(db, cycle, 'trait_xp'), 5);
    expect(await signedPesetaBalanceIn(db, cycle), -5);
    expect(await spendablePesetasIn(db, cycle), 0);
    expect(await db.query('cycle_purchases'), hasLength(1));
    final debit =
        (await db.query('reward_ledger', where: "entry_type='purchase'"))
            .single;
    expect(debit['delta'], -30);
    expect((await db.query('reward_ledger')).length, greaterThan(count));
    expect(await sumAsset(db, cycle, 'isotret'), 1);
    await db.update('completion_details', {'event_minute': 9 * 60},
        where: 'activity_id=? AND day=?', whereArgs: [first.activity, day]);
    await reconcile();
    expect(await sumAsset(db, cycle, 'xp'), 7);
    expect(await signedPesetaBalanceIn(db, cycle), 5);
    final finalCount = (await db.query('reward_ledger')).length;
    await reconcile();
    expect((await db.query('reward_ledger')).length, finalCount);
  });

  test(
      'Registered focus, goals and confirmed boss earn independently of ordinary cap',
      () async {
    final fixture = await openFixture();
    final db = fixture.db, cycle = fixture.cycle;
    final ordinary = await addOrdinary(db, cycle, 'Сложное дело',
        rank: 'R', base: 300, eventMinute: 10 * 60);
    final focus1 = await addFocus(db, cycle, DateTime(2027, 1, 4, 10), 15);
    final focus2 = await addFocus(db, cycle, DateTime(2027, 1, 4, 11), 10);
    for (final kind in ['water', 'sleep', 'steps']) {
      await addGoal(db, cycle, kind);
    }
    final project = await db.insert('projects', {
      'title': 'Босс',
      'deadline': day,
      'won_on': day,
      'memory': '',
    });
    await db
        .insert('project_reward_ranks', {'project_id': project, 'rank': 'R'});
    final boss = await addSource(db, cycle, 'boss', day);
    await db.insert(
        'project_source_links', {'project_id': project, 'source_id': boss});
    await db.insert('project_source_details', {
      'source_id': boss,
      'project_id': project,
      'title': 'Босс',
      'rank': 'R',
      'base_xp': 300,
      'awardable': 1,
    });

    Future<void> reconcile() =>
        db.transaction((tx) => reconcileRewards(tx, at: at));
    await reconcile();
    expect(await sumAsset(db, cycle, 'xp', sourceId: ordinary.source), 212);
    expect(await sumAsset(db, cycle, 'xp', sourceId: focus1), 0);
    expect(await sumAsset(db, cycle, 'xp', sourceId: focus2), 5);
    expect(await sumAsset(db, cycle, 'xp', sourceId: boss), 300);
    expect(await sumAsset(db, cycle, 'xp'), 532);
    expect(await signedPesetaBalanceIn(db, cycle), 2660);
    expect(await sumAsset(db, cycle, 'isotret'), 3);
    await db.update('measures', {'amount': 50},
        where: "kind='water' AND day=?", whereArgs: [day]);
    await reconcile();
    expect(await sumAsset(db, cycle, 'xp'), 527);
    expect(await signedPesetaBalanceIn(db, cycle), 2635);
    await db.update('reward_sources', {'active': 0},
        where: 'id=?', whereArgs: [focus1]);
    await reconcile();
    expect(await sumAsset(db, cycle, 'xp', sourceId: focus2), 0);
    expect(await sumAsset(db, cycle, 'xp'), 522);
    expect(await signedPesetaBalanceIn(db, cycle), 2610);
    // The remaining completed session still earns the first-session trophy.
    expect(await sumAsset(db, cycle, 'isotret'), 3);
    final count = (await db.query('reward_ledger')).length;
    await reconcile();
    expect((await db.query('reward_ledger')).length, count);
  });
}
