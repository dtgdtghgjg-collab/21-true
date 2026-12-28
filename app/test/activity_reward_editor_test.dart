import 'dart:async';
import 'dart:io';

import 'package:app21/activities.dart';
import 'package:app21/activity_editor.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Finder _field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label);

Finder get _rank => find.byKey(const ValueKey('activity-rank'));
Finder get _manual => find.byKey(const ValueKey('manual-reward-mode'));

Future<void> _reveal(WidgetTester tester, Finder target,
    {double delta = 150}) async {
  final scrollable = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, delta, scrollable: scrollable);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _chooseRank(WidgetTester tester, String rank,
    {double delta = -150}) async {
  await _reveal(tester, _rank, delta: delta);
  final previous =
      tester.widget<DropdownButtonFormField<String>>(_rank).initialValue;
  await tester.tap(_rank.hitTestable());
  await tester.pumpAndSettle();
  final popup = find
      .byWidgetPredicate((widget) => widget is ListView && widget.shrinkWrap);
  expect(popup, findsOneWidget);
  final item = find.descendant(of: popup, matching: find.text(rank));
  final scrollable =
      find.descendant(of: popup, matching: find.byType(Scrollable));
  final direction =
      ranks.indexOf(rank) < ranks.indexOf(previous ?? '') ? -150.0 : 150.0;
  await tester.scrollUntilVisible(item, direction, scrollable: scrollable);
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  expect(item.hitTestable(), findsOneWidget);
  await tester.tap(item.hitTestable());
  await tester.pumpAndSettle();
  expect(
      tester.widget<DropdownButtonFormField<String>>(_rank).initialValue, rank);
}

Future<void> _switchMode(WidgetTester tester) async {
  await _reveal(tester, _manual);
  await tester.tap(find.descendant(of: _manual, matching: find.byType(Switch)));
  await tester.pumpAndSettle();
}

Future<Completer<Map<String, Object?>?>> _openEditor(WidgetTester tester,
    {Map<String, Object?>? existing}) async {
  final result = Completer<Map<String, Object?>?>();
  await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
              body: TextButton(
                  child: const Text('Открыть редактор'),
                  onPressed: () async {
                    result.complete(await Navigator.push<Map<String, Object?>>(
                        context,
                        MaterialPageRoute(
                            builder: (_) => ActivityEditor(
                                DateTime(2027, 1, 5), false,
                                existing: existing, slowRewards: true))));
                  })))));
  await tester.tap(find.text('Открыть редактор'));
  await tester.pumpAndSettle();
  return result;
}

Future<void> _save(WidgetTester tester, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final save = find.widgetWithText(FilledButton, label);
  await _reveal(tester, save, delta: 180);
  await tester.tap(save.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  late Directory dir;
  late Database db;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('app21-reward-editor-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal().timeout(const Duration(seconds: 10));
  });
  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 10));
    await dir.delete(recursive: true);
  });

  testWidgets('Ранг, ручная награда и ввод сохраняются в длинной форме 375px',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final result = await _openEditor(tester);
    await tester.enterText(_field('Название'), 'Своё задание');
    final interval = _field('Интервал в днях');
    await _reveal(tester, interval);
    await tester.enterText(interval, '7');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await _reveal(tester, _manual);
    expect(find.text('По рангу: 5 XP'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(_manual).value, isFalse);
    await _chooseRank(tester, 'R');
    await _reveal(tester, _manual);
    expect(find.text('По рангу: 300 XP'), findsOneWidget);
    await _switchMode(tester);
    final manual = _field('Награда, XP');
    await _reveal(tester, manual);
    expect(tester.widget<TextField>(manual).controller!.text, '300');
    await tester.enterText(manual, '17');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await _chooseRank(tester, 'E');
    await _reveal(tester, manual);
    expect(tester.widget<TextField>(manual).controller!.text, '17');

    await _reveal(tester, _manual, delta: -150);
    await _switchMode(tester);
    expect(find.text('По рангу: 10 XP'), findsOneWidget);
    await _chooseRank(tester, 'C');
    await _reveal(tester, _manual);
    expect(find.text('По рангу: 35 XP'), findsOneWidget);
    await _switchMode(tester);
    await _reveal(tester, manual);
    expect(tester.widget<TextField>(manual).controller!.text, '17');

    await tester.enterText(manual, '301');
    await _save(tester, 'Создать');
    expect(result.isCompleted, isFalse);
    expect(find.text('Награда должна быть целым числом от 0 до 300.'),
        findsOneWidget);
    await _reveal(tester, manual, delta: -180);
    await tester.enterText(manual, '17');
    await _save(tester, 'Создать');
    expect(result.isCompleted, isTrue);
    final saved = (await result.future)!;
    expect(saved['title'], 'Своё задание');
    expect(saved['interval_days'], 7);
    expect(saved['rank'], 'C');
    expect(saved['reward'], 17);
    expect(saved['reward_mode'], 'manual');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Старые значения распознаются, явная ручная награда сохраняется',
      (tester) async {
    for (final variant in [
      (rank: 'E', reward: 2, mode: null, manual: false),
      (rank: 'E', reward: 4, mode: null, manual: true),
      (rank: 'E', reward: 2, mode: 'manual', manual: true),
      (rank: 'E', reward: 400, mode: 'manual', manual: true),
      (rank: 'Z', reward: 4, mode: null, manual: true),
    ]) {
      final result = await _openEditor(tester, existing: {
        'title': 'Старое задание',
        'rank': variant.rank,
        'reward': variant.reward,
        if (variant.mode != null) 'reward_mode': variant.mode,
      });
      await _reveal(tester, _manual);
      expect(tester.widget<SwitchListTile>(_manual).value, variant.manual);
      if (variant.manual) {
        await _switchMode(tester);
        await _switchMode(tester);
        final manual = _field('Награда, XP');
        await _reveal(tester, manual);
        expect(tester.widget<TextField>(manual).controller!.text,
            '${variant.reward}');
      } else {
        expect(find.text('По рангу: 10 XP'), findsOneWidget);
      }
      await _chooseRank(tester, 'R');
      if (variant.manual) {
        final manual = _field('Награда, XP');
        await _reveal(tester, manual);
        expect(tester.widget<TextField>(manual).controller!.text,
            '${variant.reward}');
      } else {
        await _reveal(tester, _manual);
        expect(find.text('По рангу: 300 XP'), findsOneWidget);
      }
      await _save(tester, 'Сохранить');
      if (variant.reward > 300) {
        expect(result.isCompleted, isFalse);
        expect(find.text('Награда должна быть целым числом от 0 до 300.'),
            findsOneWidget);
        final manual = _field('Награда, XP');
        await _reveal(tester, manual, delta: -180);
        await tester.enterText(manual, '300');
        await _save(tester, 'Сохранить');
      }
      final saved = (await result.future)!;
      expect(saved['rank'], 'R');
      expect(saved['reward_mode'], variant.manual ? 'manual' : 'rank');
      expect(
          saved['reward'], variant.manual ? variant.reward.clamp(0, 300) : 300);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
      'До подтверждённого старта редактор и предложения остаются прежними',
      (tester) async {
    final date = DateTime.now();
    final day = dayKey(date);
    final offered = offers(date);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: Activities(day: date)))));
    await tester.pumpAndSettle();
    final add = find.byTooltip('Добавить дейлик');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final reward = _field('Награда, XP');
    await _reveal(tester, reward);
    expect(tester.widget<TextField>(reward).controller!.text, '1');
    expect(_manual, findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final expansion = find.text('Выбрать задание дня');
    await tester.ensureVisible(expansion);
    await tester.tap(expansion);
    await tester.pumpAndSettle();
    final selected = find.widgetWithText(ListTile, offered.first);
    await tester.ensureVisible(selected);
    expect(find.descendant(of: selected, matching: find.textContaining('XP')),
        findsNothing);
    await tester.tap(selected.hitTestable());
    await tester.pumpAndSettle();
    final saved = (await activityDefinitions(db, date)).single;
    expect(saved['offer_day'], day);
    expect(saved['reward'], 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Активный slow_v2 даёт редактору и предложению базовую награду F',
      (tester) async {
    final date = DateTime.now();
    expect(
        await db.update(
            'character_cycles',
            {
              'status': 'active',
              'started_at': date.millisecondsSinceEpoch,
              'start_day': dayKey(date),
            },
            where: "rule_version='slow_v2' AND status='pending'"),
        1);
    final previous = DateTime(date.year, date.month, date.day - 1);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: Activities(day: previous)))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Выбрать задание дня'));
    await tester.tap(find.text('Выбрать задание дня'));
    await tester.pumpAndSettle();
    expect(
        find.text('Историческая дата · без XP нового цикла'), findsNWidgets(3));
    await tester.pumpWidget(const SizedBox());

    final day = dayKey(date);
    final offered = offers(date);
    expect(offered.toSet(), hasLength(3));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: Activities(day: date)))));
    await tester.pumpAndSettle();
    final add = find.byTooltip('Добавить дейлик');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await _reveal(tester, _manual);
    expect(find.text('По рангу: 5 XP'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final expansion = find.text('Выбрать задание дня');
    await tester.ensureVisible(expansion);
    await tester.tap(expansion);
    await tester.pumpAndSettle();
    final selected = find.widgetWithText(ListTile, offered.first);
    await tester.ensureVisible(selected);
    expect(
        find.descendant(
            of: selected, matching: find.text('F · базовая награда 5 XP')),
        findsOneWidget);
    await tester.tap(selected.hitTestable());
    await tester.pump();
    final busy = find.byType(LinearProgressIndicator);
    for (var i = 0; i < 80 && busy.evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Separate durable insertion from UI refresh after notification sync.
    final persisted = await tester.runAsync(() => db.query('activities',
        where: 'offer_day=?',
        whereArgs: [day]).timeout(const Duration(seconds: 5)));
    expect(persisted, hasLength(1),
        reason: 'Предложение дня должно быть записано до обновления экрана.');
    expect(persisted!.single['title'], offered.first);
    expect(persisted.single['reward'], 5);
    expect(busy, findsNothing,
        reason: 'Запись есть в базе, но обновление экрана не завершилось.');
    expect(find.textContaining('Не удалось прочитать или изменить список'),
        findsNothing);
    await tester.pumpAndSettle(const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    final saved = (await activityDefinitions(db, date)).single;
    expect(saved['offer_day'], day);
    expect(saved['title'], offered.first);
    expect(saved['rank'], 'F');
    expect(saved['reward_mode'], 'rank');
    expect(saved['reward'], 5);
    expect(find.textContaining('F · 5 XP базово'), findsOneWidget);
    await setCompletion(db, saved['id'] as int, day, true);
    expect((await db.query('completion_details')).single['reward'], 5);
    expect(find.text('Выбрать задание дня'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
