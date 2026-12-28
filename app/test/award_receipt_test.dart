import 'dart:io';

import 'package:app21/award_receipt.dart';
import 'package:app21/journal.dart';
import 'package:app21/measures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> _db() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final dir = await Directory.systemTemp.createTemp('app21-award-receipt-');
  await databaseFactory.setDatabasesPath(dir.path);
  final db = await openJournal();
  addTearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  return db;
}

Future<int> _activate(Database db, DateTime now) async {
  final cycle = (await db.query('character_cycles', where: "status='pending'"))
      .single['id'] as int;
  await db.update(
      'character_cycles',
      {
        'status': 'active',
        'start_day': dayKey(now),
        'started_at': now.millisecondsSinceEpoch,
      },
      where: 'id=?',
      whereArgs: [cycle]);
  await db.insert('cycle_cutoffs', {'cycle_id': cycle, 'start_minute': 0});
  return cycle;
}

Future<int> _source(DatabaseExecutor tx, int cycle, DateTime now,
        {String kind = 'activity'}) =>
    tx.insert('reward_sources', {
      'cycle_id': cycle,
      'kind': kind,
      'rule_version': 'slow_v2',
      'original_day': dayKey(now),
      'event_day': dayKey(now),
      'created_at': now.millisecondsSinceEpoch,
      'active': 1,
    });

Future<int> _delta(DatabaseExecutor tx, int cycle, DateTime now, int? source,
        String asset, int delta,
        {String entryType = 'award'}) =>
    tx.insert('reward_ledger', {
      'cycle_id': cycle,
      'grant_key': 'fixture/$source/$asset',
      'source_id': source,
      'effective_day': dayKey(now),
      'recorded_at': now.millisecondsSinceEpoch,
      'asset': asset,
      'delta': delta,
      'entry_type': entryType,
      'reason': 'fixture',
    });

void main() {
  test(
      'Receipt only includes newly persisted signed source awards and net earnings',
      () async {
    final db = await _db();
    final now = DateTime(2026, 12, 28, 12);
    expect(await beginAwardReceiptIn(db), isNull);
    final cycle = await _activate(db, now);
    final own = await _source(db, cycle, now);
    final other = await _source(db, cycle, now, kind: 'focus');
    final peer = await _source(db, cycle, now);

    final positive = await db.transaction((tx) async {
      final checkpoint = await beginAwardReceiptIn(tx);
      expect(checkpoint!.cycleId, cycle);
      await _delta(tx, cycle, now, own, 'xp', 5);
      await _delta(tx, cycle, now, own, 'peseta', 25);
      return readAwardReceiptIn(tx, checkpoint, sourceIds: [own]);
    });
    expect(positive!.hasPositiveAward, isTrue);
    expect(positive.sourceXp, 5);
    expect(positive.sourcePesetas, 25);
    expect(positive.transactionXp, 5);

    final replay = await db.transaction((tx) async {
      final checkpoint = await beginAwardReceiptIn(tx);
      return readAwardReceiptIn(tx, checkpoint, sourceIds: [own]);
    });
    expect(replay!.hasPositiveAward, isFalse);
    expect(replay.sourceXp, 0);

    final unrelated = await db.transaction((tx) async {
      final checkpoint = await beginAwardReceiptIn(tx);
      await _delta(tx, cycle, now, other, 'xp', 10);
      await _delta(tx, cycle, now, other, 'peseta', 50);
      return readAwardReceiptIn(tx, checkpoint, sourceIds: [own]);
    });
    expect(unrelated!.sourceXp, 0);
    expect(unrelated.transactionXp, 10);
    expect(unrelated.hasPositiveAward, isFalse);

    final transfer = await db.transaction((tx) async {
      final checkpoint = await beginAwardReceiptIn(tx);
      await _delta(tx, cycle, now, own, 'xp', 5);
      await _delta(tx, cycle, now, own, 'peseta', 25);
      await _delta(tx, cycle, now, other, 'xp', -5);
      await _delta(tx, cycle, now, other, 'peseta', -25);
      return readAwardReceiptIn(tx, checkpoint, sourceIds: [own]);
    });
    expect(transfer!.sourceXp, 5);
    expect(transfer.transactionXp, 0);
    expect(transfer.hasPositiveAward, isFalse);

    final masked = await db.transaction((tx) async {
      final checkpoint = await beginAwardReceiptIn(tx);
      await _delta(tx, cycle, now, own, 'xp', 5);
      await _delta(tx, cycle, now, peer, 'xp', -5);
      await _delta(tx, cycle, now, other, 'xp', 5);
      return readAwardReceiptIn(tx, checkpoint, sourceIds: [own]);
    });
    expect(masked!.sourceXp, 5);
    expect(masked.scopeXp, 0);
    expect(masked.transactionXp, 5);
    expect(masked.hasPositiveAward, isFalse);

    final purchase = await db.transaction((tx) async {
      final checkpoint = await beginAwardReceiptIn(tx);
      await _delta(tx, cycle, now, null, 'peseta', -3, entryType: 'purchase');
      return readAwardReceiptIn(tx, checkpoint, sourceIds: [own]);
    });
    expect(purchase!.sourcePesetas, 0);
    expect(purchase.transactionPesetas, 0);
    expect(purchase.hasPositiveAward, isFalse);

    final revoked = await db.transaction((tx) async {
      final checkpoint = await beginAwardReceiptIn(tx);
      await _delta(tx, cycle, now, own, 'xp', -5);
      await _delta(tx, cycle, now, own, 'peseta', -25);
      return readAwardReceiptIn(tx, checkpoint, sourceIds: [own]);
    });
    expect(revoked!.hasPositiveAward, isFalse);
    expect(revoked.sourceXp, -5);
  });

  test(
      'Committed mark cues once; idempotent and fourth duplicate remain silent',
      () async {
    final db = await _db();
    final now = DateTime.now(), day = dayKey(now);
    await _activate(db, now);
    final heard = <AwardReceipt>[];
    Future<int> activity() => createActivity(
        db,
        {
          'title': 'Повтор',
          'habit': 0,
          'start_day': day,
          'interval_days': 1,
          'rank': 'F',
          'reward': 5,
          'reward_mode': 'rank',
        },
        at: now);
    final first = await activity();
    await setCompletion(db, first, day, true,
        eventMinute: 0, onAward: heard.add);
    expect(heard, hasLength(1));
    expect(heard.single.hasPositiveAward, isTrue);
    await setCompletion(db, first, day, true,
        eventMinute: 0, onAward: heard.add);
    expect(heard, hasLength(1));
    for (var i = 0; i < 2; i++) {
      await setCompletion(db, await activity(), day, true,
          eventMinute: 0, onAward: heard.add);
    }
    final before = heard.length;
    final fourth = await activity();
    await setCompletion(db, fourth, day, true,
        eventMinute: 0, onAward: heard.add);
    expect(heard, hasLength(before));
    await setCompletion(db, first, day, false, onAward: heard.add);
    expect(heard, hasLength(before));
  });

  test('Legacy cue proves distinct earned P without guessing duplicate XP',
      () async {
    final db = await _db();
    final now = DateTime.now(), day = dayKey(now);
    final heard = <AwardReceipt>[];
    for (final title in ['Прочитать', ' прочитать ']) {
      final id = await createActivity(
          db,
          {
            'title': title,
            'habit': 0,
            'start_day': day,
            'interval_days': 1,
            'rank': 'F',
            'reward': 1,
          },
          at: now);
      await setCompletion(db, id, day, true, onAward: heard.add);
    }
    expect(heard, hasLength(1));
    expect(heard.single.sourcePesetas, 1);
    expect(heard.single.cycleId, isNull);
  });

  test('Goal sound occurs only when an actual positive award was persisted',
      () async {
    final db = await _db();
    final now = DateTime.now();
    await _activate(db, now);
    final heard = <AwardReceipt>[];
    Future<bool> save(int amount) =>
        saveMeasure(db, Measure.water, now, amount, 500,
            at: now, onAward: heard.add);
    expect(await save(200), isTrue);
    expect(heard, isEmpty);
    expect(await save(500), isTrue);
    expect(heard, hasLength(1));
    expect(heard.single.sourceXp, 5);
    expect(await save(500), isFalse);
    expect(await save(600), isTrue);
    expect(await save(100), isTrue);
    expect(heard, hasLength(1));
  });

  test('Optional receipt callback cannot report a committed action as failed',
      () {
    var calls = 0;
    notifyCommittedAward(null, (_) => calls++);
    notifyCommittedAward(
        const AwardReceipt.legacy(xp: 0, pesetas: 0), (_) => calls++);
    expect(calls, 0);
    expect(
        () => notifyCommittedAward(const AwardReceipt.legacy(xp: 0, pesetas: 1),
                (_) {
              calls++;
              throw StateError('audio unavailable');
            }),
        returnsNormally);
    expect(calls, 1);
  });
}
