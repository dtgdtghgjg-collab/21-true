import 'dart:io';
import 'package:app21/cycle_shop_room.dart';
import 'package:app21/journal.dart';
import 'package:app21/character_cycle_service.dart';
import 'package:app21/project_progress.dart';
import 'package:app21/projects.dart' show createProject;
import 'package:app21/reward_reconciliation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory folder;
  late Database db;
  late int active;
  final at = DateTime.now(), day = dayKey(at);
  const offers = {
    'fixture-item': CycleShopOffer(
        title: 'Тестовый предмет', rarity: CycleShopRarity.common),
    'fixture-expensive': CycleShopOffer(
        title: 'Другая тестовая вещь', rarity: CycleShopRarity.rare),
  };

  Future<void> winBoss(String rank) async {
    final boss = await createProject(db, 'Тестовый босс $rank', at, ['Тема'],
        rank: rank);
    final step = (await db
            .query('project_steps', where: 'project_id=?', whereArgs: [boss]))
        .single['id'] as int;
    await markManualProjectStep(db, step, true, at);
    expect(
        await finishProject(db, boss, at, 'Сдано',
            expectedRank: rank, expectedCycleId: active),
        isTrue);
  }

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-new-cycle-shop-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
    final pending = await readCharacterState(at: at);
    active = await startNewCharacter(
        expectedCycleId: pending.expectedCycleId,
        previewToken: pending.previewToken,
        baselines: {},
        at: at);
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  test('Утверждённые четыре цены; старый ассортимент не перенесён', () {
    expect({
      for (final rarity in CycleShopRarity.values) rarity: rarity.price
    }, {
      CycleShopRarity.common: 1500,
      CycleShopRarity.rare: 6000,
      CycleShopRarity.epic: 25000,
      CycleShopRarity.legendary: 100000,
    });
    expect(approvedCycleShopOffers, isEmpty);
  });

  test(
      'Без утверждённого предмета покупка невозможна; типовая цена дебетуется ровно один раз',
      () async {
    expect(await spendablePesetasIn(db, active), 0);
    expect(
        await buyCycleItem(db,
            expectedCycleId: active,
            itemKey: 'fixture-item',
            approvedOffers: offers,
            at: at),
        CyclePurchaseResult.insufficient);
    expect(await db.query('cycle_purchases'), isEmpty);
    await winBoss(
        'R'); // Actual confirmed 300 XP and 1500 P, not a fake ledger credit.
    expect(await spendablePesetasIn(db, active), 1500);
    for (final key in ['fixture-item', 'bookmark', 'lantern', 'ink']) {
      expect(
          await buyCycleItem(db, expectedCycleId: active, itemKey: key, at: at),
          CyclePurchaseResult.pricePending);
    }
    expect(await db.query('cycle_purchases'), isEmpty);
    final results = await Future.wait([
      buyCycleItem(db,
          expectedCycleId: active,
          itemKey: 'fixture-item',
          approvedOffers: offers,
          at: at),
      buyCycleItem(db,
          expectedCycleId: active,
          itemKey: 'fixture-item',
          approvedOffers: offers,
          at: at)
    ]);
    expect(
        results.where((r) => r == CyclePurchaseResult.purchased), hasLength(1));
    expect(results.where((r) => r == CyclePurchaseResult.alreadyOwned),
        hasLength(1));
    final receipt = (await db.query('cycle_purchases')).single;
    expect(receipt['cycle_id'], active);
    expect(receipt['price'], 1500);
    final debit =
        (await db.query('reward_ledger', where: "entry_type='purchase'"))
            .single;
    expect(debit['cycle_id'], active);
    expect(debit['grant_key'], 'purchase/$active/fixture-item');
    expect(debit['source_id'], isNull);
    expect(debit['delta'], -1500);
    expect(debit['asset'], 'peseta');
    expect(debit['reason'], 'Тестовый предмет');
    expect(await spendablePesetasIn(db, active), 0);
    await db.transaction((tx) => reconcileRewards(tx, at: at));
    expect(
        (await db.query('reward_ledger', where: "entry_type='purchase'"))
            .length,
        1);
    expect(await spendablePesetasIn(db, active), 0);
    expect(
        await buyCycleItem(db,
            expectedCycleId: active,
            itemKey: 'fixture-expensive',
            approvedOffers: offers,
            at: at),
        CyclePurchaseResult.insufficient);
    expect(await db.query('cycle_purchases'), hasLength(1));
  });

  test('Исправление дейлика создаёт дефицит, но не отменяет купленный предмет',
      () async {
    await winBoss('SSS');
    await winBoss('A');
    expect(await spendablePesetasIn(db, active), 1475);
    final task = await createActivity(
        db,
        {
          'title': 'Тест для дефицита',
          'habit': 0,
          'start_day': day,
          'interval_days': 1,
          'rank': 'F',
          'reward': 5,
          'reward_mode': 'rank'
        },
        at: at);
    await setCompletion(db, task, day, true);
    expect(await spendablePesetasIn(db, active), 1500);
    const deficitOffer = {
      'deficit-item': CycleShopOffer(
          title: 'Тест при дефиците', rarity: CycleShopRarity.common)
    };
    expect(
        await buyCycleItem(db,
            expectedCycleId: active,
            itemKey: 'deficit-item',
            approvedOffers: deficitOffer,
            at: at),
        CyclePurchaseResult.purchased);
    await setCompletion(db, task, day, false);
    expect(await signedPesetaBalanceIn(db, active), -25);
    expect(await spendablePesetasIn(db, active), 0);
    expect((await db.query('cycle_purchases')).single['item'], 'deficit-item');
    expect(
        (await db.query('reward_ledger', where: "entry_type='purchase'"))
            .single['delta'],
        -1500);
    expect((await db.query('cycle_purchases')).single['price'], 1500);
  });

  test(
      'Архивный персонаж не может покупать или выставлять предметы в новой комнате',
      () async {
    await winBoss('R');
    // Separate synthetic archived row used solely to exercise the ownership
    // guard. Production does not currently offer a second slow-cycle reset.
    final old = await db.insert('character_cycles', {
      'rule_version': 'legacy_v1',
      'status': 'archived',
      'closed_at': at.millisecondsSinceEpoch,
      'closed_day': day
    });
    await db.insert('cycle_purchases',
        {'cycle_id': old, 'item': 'old-only', 'day': day, 'price': 3});
    await db
        .insert('cycle_room', {'cycle_id': old, 'slot': 1, 'item': 'old-only'});
    expect(await readCycleShop(db, old), isNull);
    expect(
        await buyCycleItem(db,
            expectedCycleId: old,
            itemKey: 'fixture-item',
            approvedOffers: offers,
            at: at),
        CyclePurchaseResult.cycleChanged);
    expect(
        await setCycleShelf(db, expectedCycleId: active, itemKey: 'old-only'),
        CycleRoomResult.notOwned);
    expect(await setCycleShelf(db, expectedCycleId: old, itemKey: null),
        CycleRoomResult.cycleChanged);
    expect(
        await buyCycleItem(db,
            expectedCycleId: active,
            itemKey: 'fixture-item',
            approvedOffers: offers,
            at: at),
        CyclePurchaseResult.purchased);
    expect(
        await setCycleShelf(db,
            expectedCycleId: active, itemKey: 'fixture-item'),
        CycleRoomResult.saved);
    expect(
        (await readCycleShelf(db, active))!.displayedItemKey, 'fixture-item');
    expect(await setCycleShelf(db, expectedCycleId: active, itemKey: null),
        CycleRoomResult.saved);
    expect((await db.query('cycle_room')).single['cycle_id'], old);
    expect((await db.query('cycle_room')).single['item'], 'old-only');
    expect((await db.query('cycle_purchases')).length, 2);
    final prior = (await db
            .query('cycle_purchases', where: 'cycle_id=?', whereArgs: [old]))
        .single;
    expect(prior['item'], 'old-only');
    expect(prior['price'], 3);
    final current = (await db
            .query('cycle_purchases', where: 'cycle_id=?', whereArgs: [active]))
        .single;
    expect(current['price'], 1500);
    expect(await spendablePesetasIn(db, active), 0);
    expect(
        (await db.query('reward_ledger', where: "entry_type='purchase'"))
            .single['cycle_id'],
        active);
  });
}
