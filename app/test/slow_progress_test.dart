import 'dart:io';

import 'package:app21/activity_progress.dart';
import 'package:app21/balance_rules.dart';
import 'package:app21/development.dart';
import 'package:app21/journal.dart';
import 'package:app21/profile_page.dart';
import 'package:app21/slow_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
      'Новый Progress читает только активный ledger и выбранные baseline по stable IDs',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('app21-slow-view-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    final now = DateTime.now(), day = dayKey(now);
    await addProfileEntry('trait', 'Интеллект', 'Память', 20);
    await addProfileEntry('skill', 'Учёба', 'Чтение', 0);
    final tag = (await db.query('progress_tags',
            where: "kind='trait' AND profile_name=?", whereArgs: ['Память']))
        .single['id'] as int;
    final cycle =
        (await db.query('character_cycles', where: "status='pending'"))
            .single['id'] as int;
    final midnight = DateTime(now.year, now.month, now.day);
    // Isolated fixture only: production activation is a separate transaction.
    await db.update(
        'character_cycles',
        {
          'status': 'active',
          'started_at': midnight.millisecondsSinceEpoch,
          'start_day': day,
        },
        where: 'id=?',
        whereArgs: [cycle]);
    await db.insert('cycle_cutoffs', {'cycle_id': cycle, 'start_minute': 0});
    await db.insert(
        'character_baselines', {'cycle_id': cycle, 'tag_id': tag, 'value': 40});

    final first = await createActivity(db, {
      'title': 'Глава',
      'habit': 0,
      'start_day': day,
      'interval_days': 1,
      'rank': 'F',
      'reward': 5,
      'reward_mode': 'rank',
      'traits': 'Память',
      'skills': 'Чтение',
    });
    final second = await createActivity(db, {
      'title': 'Прогулка',
      'habit': 0,
      'start_day': day,
      'interval_days': 1,
      'rank': 'F',
      'reward': 5,
      'reward_mode': 'rank',
    });
    await setCompletion(db, first, day, true);
    await setCompletion(db, second, day, true);
    final progress = await readProgress(now);
    expect(progress.slowRules, isTrue);
    expect(progress.xp, 10);
    expect(progress.level, 1);
    expect(progress.rank, 'F');
    expect(progress.levelCostXp, 200);
    expect(progress.pesetas, 50);
    expect(progress.earnedPesetas, 50);
    expect(progress.crystals, 1);
    expect(progress.activityDays.toList(), [day]);
    final p = progress.slowProgress!;
    final trait = p.tags.where((row) => row.kind == RewardTagKind.trait).single;
    final skill = p.tags.where((row) => row.kind == RewardTagKind.skill).single;
    expect(trait.id, tag);
    expect(trait.baseline, 40);
    expect(trait.xp, 3);
    expect(trait.displayedValue, 40);
    expect(skill.xp, 2);
    expect(skillTierNameV2(skill.xp), 'Базовый');
    expect(
        (await db.query('profile_entries', where: "kind='trait'"))
            .single['baseline'],
        20);

    await db.insert('cycle_purchases', {
      'cycle_id': cycle,
      'item': 'test-item',
      'day': day,
      'price': 30,
      'purchased_at': now.millisecondsSinceEpoch,
    });
    await db.insert('reward_ledger', {
      'cycle_id': cycle,
      'grant_key': 'purchase/test-item',
      'effective_day': day,
      'recorded_at': now.millisecondsSinceEpoch,
      'asset': 'peseta',
      'delta': -30,
      'entry_type': 'purchase',
      'reason': 'Покупка',
    });
    await setCompletion(db, second, day, false);
    final corrected = await readProgress(now);
    expect(corrected.xp, 5);
    expect(corrected.earnedPesetas, 25);
    expect(corrected.spent, 30);
    expect(corrected.signedPesetaBalance, -5);
    expect(corrected.pesetas, 0);
    expect(corrected.purchases.single['item'], 'test-item');
    expect(await buyItem('bookmark'), isFalse);
    expect(await db.query('purchases'), isEmpty);
    final past = await readProgress(DateTime(now.year, now.month, now.day - 1));
    expect(past.xp, 0);
    expect(past.pesetas, 0);
    expect(past.slowRules, isTrue);

    final created = await addProfileEntry('trait', 'Интеллект', 'Логика', 55);
    final refreshed = (await readProgress(now)).slowProgress!;
    expect(
        refreshed.tags
            .where((tag) => tag.id == created['tag_id'])
            .single
            .baseline,
        55);
    await expectLater(
        addProfileEntry('skill', 'Учёба', 'Специализация', 0,
            parentSkill: 'Чтение'),
        throwsFormatException);
    final snapshot = await db.transaction(
        (tx) => buildSlowCycleSnapshotIn(tx, cycleId: cycle, at: now));
    expect(snapshot['ruleVersion'], 'slow_v2');
    expect(snapshot['closedAt'], isNull);
    expect(snapshot['xp'], 5);
    expect(snapshot['pesetaDeficit'], 5);
    expect(
        (snapshot['inventory'] as List)
            .any((item) => item['itemKey'] == 'test-item'),
        isTrue);
  });

  testWidgets(
      'Развитие отображает выбранный baseline и утверждённые V2 ступени',
      (tester) async {
    final p = SlowCharacterProgress(
        cycleId: 1, startedAt: 0, startDay: '2027-01-01', asOf: '2027-01-05');
    p.tags.addAll([
      ActiveTagProgress(
          id: 1,
          kind: RewardTagKind.trait,
          name: 'Память',
          group: 'Интеллект',
          parent: null,
          configured: true,
          baseline: 40,
          history: {
            '2027-01-01': 50,
            '2027-01-02': 50,
            '2027-01-03': 50,
            '2027-01-04': 50
          }),
      ActiveTagProgress(
          id: 2,
          kind: RewardTagKind.skill,
          name: 'Чтение',
          group: 'Учёба',
          parent: null,
          configured: true,
          baseline: 0,
          history: {'2027-01-05': 400}),
    ]);
    await tester.pumpWidget(MaterialApp(home: DevelopmentPage.fromProgress(p)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Каждые 200 профильных XP'), findsOneWidget);
    expect(find.text('41 / 100'), findsOneWidget);
    await tester.tap(find.text('Навыки'));
    await tester.pumpAndSettle();
    expect(find.text('Практик · 400 XP'), findsOneWidget);
    expect(find.textContaining('Ученик (100 XP)'), findsOneWidget);
    expect(find.textContaining('Мастер (3000)'), findsOneWidget);
  });
}
