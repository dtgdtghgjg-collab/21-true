import 'dart:io';

import 'package:app21/analytics_service.dart';
import 'package:app21/analytics_dashboard.dart';
import 'package:app21/balance_rules.dart';
import 'package:app21/character_cycle_service.dart';
import 'package:app21/development.dart';
import 'package:app21/journal.dart';
import 'package:app21/measures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate, const Duration(seconds: 8));
}

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 160,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(target);
  await _settle(tester);
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await _settle(tester);
}

void main() {
  test('Временные периоды включительны, високосный год и неделя не теряют дату',
      () {
    final day = DateTime(2028, 3, 1);
    final range = AnalyticsRange.anchored(AnalyticsSpan.week, day);
    expect(range.firstKey, '2028-02-28');
    expect(range.lastKey, '2028-03-01');
    expect(range.days, 3);
    final year =
        AnalyticsRange.anchored(AnalyticsSpan.year, DateTime(2028, 12, 31));
    expect(year.days, 366);
    expect(analyticsBuckets(year), hasLength(12));
    expect(() => AnalyticsRange(DateTime(2027, 1, 1), DateTime(2028, 2, 1)),
        throwsFormatException);
  });

  late Directory folder;
  late Database db;
  late int cycle, traitId;
  final at = DateTime(2028, 3, 1, 12), start = DateTime(2028, 2, 27, 12);
  final range = AnalyticsRange(DateTime(2028, 2, 28), DateTime(2028, 3, 1));
  final d1 = range.firstKey, d2 = '2028-02-29', d3 = range.lastKey;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-local-analytics-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
    await addProfileEntry('trait', 'Группа', 'Самооценка', 55);
    final initial = await readCharacterState(at: start);
    final baselines = {
      for (final t in initial.baselineChoices) t.tagId: t.priorBaseline
    };
    traitId = initial.baselineChoices.single.tagId;
    cycle = await startNewCharacter(
        expectedCycleId: initial.expectedCycleId,
        previewToken: initial.previewToken,
        baselines: baselines,
        at: start);

    // Real record fixtures independent of game formulae. Snapshot habit flag
    // is authoritative for the completed event.
    final task = await db.insert('activities',
        {'title': 'Тест', 'habit': 1, 'start_day': d1, 'interval_days': 1});
    await db.insert('completions', {'activity_id': task, 'day': d1});
    await db.insert('completion_details', {
      'activity_id': task,
      'day': d1,
      'title': 'Было обычным делом',
      'habit': 0,
      'reward': 1,
      'rank': 'F',
      'traits': '',
      'skills': '',
      'provenance': 'legacy_estimate'
    });
    await db.insert('completions', {'activity_id': task, 'day': d3});

    final first = DateTime(2028, 2, 28, 10).millisecondsSinceEpoch;
    await db.insert('focus', {
      'task': 'Завершено',
      'started': first,
      'ends': first + 25 * 60000,
      'day': d1,
      'active': 0
    });
    final pending = at.millisecondsSinceEpoch;
    await db.insert('focus', {
      'task': 'Ещё в работе',
      'started': pending,
      'ends': pending + 15 * 60000,
      'day': d3,
      'active': 1
    });
    for (final row in [
      {'kind': 'water', 'day': d1, 'amount': 0, 'goal': 2000},
      {'kind': 'water', 'day': d3, 'amount': 2100, 'goal': 2000},
      {'kind': 'sleep', 'day': d2, 'amount': 480, 'goal': 480}
    ]) {
      await db.insert('measures', row);
    }
    await db.insert('cycle_purchases', {
      'cycle_id': cycle,
      'item': 'fixture',
      'day': d1,
      'price': 20,
      'purchased_at': first
    });
    Future<void> ledger(String key, String day, String asset, int delta,
        {int? tag, bool purchase = false}) async {
      await db.insert('reward_ledger', {
        'cycle_id': cycle,
        'grant_key': key,
        'source_id': null,
        'effective_day': day,
        'recorded_at': at.millisecondsSinceEpoch,
        'asset': asset,
        'target_tag_id': tag,
        'delta': delta,
        'entry_type': purchase ? 'purchase' : 'award',
        'reason': 'Тестовая запись'
      });
    }

    await ledger('xp', d1, 'xp', 10);
    await ledger('xp-correction', d1, 'xp', -3);
    await ledger('p', d1, 'peseta', 50);
    await ledger('purchase/$cycle/fixture', d1, 'peseta', -20, purchase: true);
    await ledger('p-correction', d2, 'peseta', -15);
    await ledger('i', d2, 'isotret', 1);
    await ledger('i-correction', d2, 'isotret', -1);
    await ledger('trait-before', dayKey(start), 'trait_xp', 200, tag: traitId);
    await ledger('trait-grow', d1, 'trait_xp', 400, tag: traitId);
    await ledger('trait-correct', d2, 'trait_xp', -100, tag: traitId);
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  test(
      'Реальные действия, доступный журнал и отсутствие измерения отличны от нуля',
      () async {
    final before = await db.query('reward_ledger');
    final stats = await readAnalytics(db, range,
        at: at,
        readLegacy: (tx, day, {cutoffNow}) async =>
            throw StateError('Unexpected legacy calculation'));
    final whole = AnalyticsBucket(range.first, range.last);
    expect(stats.activeCycleId, cycle);
    expect(stats.legacy, isFalse);
    expect(stats.completions(whole), (daily: 1, habits: 1));
    expect(stats.focus(whole), const Duration(minutes: 25));
    expect(stats.total(LedgerMetric.xp), (positive: 10, negative: -3));
    expect(stats.total(LedgerMetric.peseta), (positive: 50, negative: -35));
    expect(stats.total(LedgerMetric.isotret), (positive: 1, negative: -1));
    final water = stats.measure('water', whole);
    expect(water.observed, 2);
    expect(water.missing, 1);
    expect(water.hits, 1);
    expect(water.observedMean, 1050);
    expect(stats.measurements['water']![d1]!.amount, 0);
    expect(stats.measurements['water']![d2], isNull);
    expect(stats.measure('steps', whole).observedMean, isNull);
    expect(await db.query('reward_ledger'), before);
    final choices = await readAnalyticsTags(db, cycle);
    final selected = choices.tags.singleWhere((t) => t.id == traitId);
    final tag = await readTagAnalytics(db, cycle, selected, range);
    expect(tag.choice.baseline, 55);
    expect(tag.before, 200);
    expect(tag.earnedThrough(d3), 500);
    expect(tag.displayedTraitValue(d3), traitScoreV2(55, 500));
    expect(await db.query('reward_ledger'), before);
  });

  testWidgets(
      '375 px: фильтр периода, подписанные суммы и только настоящие измерения',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AnalyticsRange? historyPeriod;
    int? historyCycle;
    await tester.pumpWidget(MaterialApp(
        home: AnalyticsDashboardPage(
            initialDay: at,
            openHistory: (r, id, metric) async {
              historyPeriod = r;
              historyCycle = id;
            })));
    await _settle(tester);
    await tester.tap(find.text('Неделя'));
    await _settle(tester);
    await _tapVisible(tester, find.text('Песеты'));
    expect(find.text('Итог: +15'), findsOneWidget);
    await _tapVisible(tester, find.text('Операции журнала за период'));
    expect(historyPeriod!.firstKey, d1);
    expect(historyPeriod!.lastKey, d3);
    expect(historyCycle, cycle);
    await _tapVisible(tester, find.text(Measure.values.byName('water').label));
    expect(find.text('Записано: 2 · Без записи: 1 · Цель достигнута: 1'),
        findsOneWidget);
    expect(find.text('0 / 2000 мл · Цель не достигнута'), findsOneWidget);
    expect(find.text('2100 / 2000 мл · Цель достигнута'), findsOneWidget);
    expect(find.text('Нет записи'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
