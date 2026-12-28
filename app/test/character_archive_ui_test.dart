import 'dart:io';

import 'package:app21/activity_progress.dart';
import 'package:app21/backups.dart';
import 'package:app21/character_cycle_service.dart';
import 'package:app21/development.dart';
import 'package:app21/journal.dart';
import 'package:app21/main.dart';
import 'package:app21/slow_collection_page.dart';
import 'package:app21/slow_shop_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
}

Future<void> _tapVisible(WidgetTester tester, Finder target,
    {double delta = 150}) async {
  await tester.scrollUntilVisible(target, delta,
      scrollable: find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first);
  await tester.ensureVisible(target);
  await _settle(tester);
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await _settle(tester);
}

Finder _nav(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  late Directory folder;
  late Database db, archiveDb;
  late CharacterState previous;
  final today = dayKey(DateTime.now());
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-character-ui-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
    await backupSettings();
    archiveDb = await openDatabase('app21-backups.db');
    await db.insert('notes', {'day': today, 'body': 'Моя настоящая заметка'});
    await addProfileEntry('trait', 'Группа', 'Самооценка', 55);
    for (final title in ['Дело A', 'Дело B', 'Дело C']) {
      final id = await createActivity(db,
          {'title': title, 'habit': 0, 'start_day': today, 'interval_days': 1});
      await setCompletion(db, id, today, true);
    }
    expect(await buyItem('bookmark'), isTrue);
    await db.insert('room', {'slot': 1, 'item': 'bookmark'});
    previous = await readCharacterState();
    expect(previous.willArchiveCurrent, isTrue);
    expect(previous.current!.inventory.any((i) => i.itemKey == 'bookmark'),
        isTrue);
  });
  tearDown(() async {
    await archiveDb.close();
    await db.close();
    await folder.delete(recursive: true);
  });

  testWidgets(
      'Профиль: явное создание с выбранной самооценкой, прошлое остаётся в архиве, новый магазин без старых цен',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: CalendarScreen()));
    await _settle(tester);
    await tester.tap(_nav('Профиль'));
    await _settle(tester);
    await _tapVisible(
        tester, find.widgetWithText(ListTile, 'Персонаж и архив'));
    await _tapVisible(tester, find.text('Начать нового персонажа'));
    await _tapVisible(tester, find.text('Задать свои 0–100'));
    await _tapVisible(tester, find.text('Обнулить все стартовые значения'));
    expect(find.text('0 / 100'), findsOneWidget);
    await _tapVisible(tester, find.text('Проверить новый старт'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await _settle(tester);
    expect((await tester.runAsync(readCharacterState))!.canStartNew, isTrue);
    await _tapVisible(tester, find.text('Проверить новый старт'));
    await tester.tap(find.text('Подтвердить новый старт'));
    await _settle(tester);
    final next = (await tester.runAsync(readCharacterState))!;
    expect(next.canStartNew, isFalse);
    expect(next.current!.level, 1);
    expect(next.current!.rank, 'F');
    expect(next.current!.xp, 0);
    expect(next.current!.spendablePesetas, 0);
    expect(next.current!.spendableIsotret, 0);
    expect(next.current!.traits.single.baseline, 0);
    expect(next.current!.inventory, isEmpty);
    expect(next.current!.room, isEmpty);
    final archived = next.archived.single;
    expect(archived.xp, previous.current!.xp);
    expect(archived.traits.single.baseline, 55);
    expect(archived.inventory.any((i) => i.itemKey == 'bookmark'), isTrue);
    expect(archived.inventory.singleWhere((i) => i.itemKey == 'bookmark').price,
        3);
    expect(archived.room.single.itemKey, 'bookmark');
    await _tapVisible(tester, find.text('Персонаж · цикл ${archived.cycleId}'));
    expect(find.textContaining('Данные сохранены по тогдашним правилам'),
        findsOneWidget);
    await _tapVisible(tester, find.text('Инвентарь'));
    expect(find.text('Янтарная закладка'), findsOneWidget);
    expect(find.text('Купить'), findsNothing);
    await tester.pageBack();
    await _settle(tester);
    await tester.pageBack();
    await _settle(tester);
    expect(find.text('Песеты · 0'), findsOneWidget);
    expect(find.text('Изотрет · 0'), findsOneWidget);
    await tester.tap(_nav('Предметы'));
    await _settle(tester);
    expect(find.byType(SlowCollectionPage), findsOneWidget);
    expect(find.text('Инвентарь пока пуст'), findsOneWidget);
    expect(find.text('Янтарная закладка'), findsNothing);
    await tester.tap(find.byTooltip('Магазин'));
    await _settle(tester);
    expect(find.byType(SlowShopPage), findsOneWidget);
    expect(find.text('Ассортимент нового персонажа ещё не утверждён'),
        findsOneWidget);
    expect(find.text('Янтарная закладка'), findsNothing);
    for (final price in [
      '1500 песет',
      '6000 песет',
      '25000 песет',
      '100000 песет'
    ]) {
      await tester.scrollUntilVisible(find.text(price), 120,
          scrollable: find
              .descendant(
                  of: find.byType(ListView), matching: find.byType(Scrollable))
              .first);
      expect(find.text(price), findsOneWidget);
    }
    expect(find.text('Купить'), findsNothing);
    final notes = (await tester.runAsync(() => db.query('notes')))!.single;
    expect(notes['body'], 'Моя настоящая заметка');
    expect((await tester.runAsync(() => db.query('activities')))!.length, 3);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
