import 'dart:io';
import 'package:app21/collection.dart';

import 'package:app21/activity_progress.dart';
import 'package:app21/development.dart';
import 'package:app21/journal.dart';
import 'package:app21/profile_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('Зимняя коллекция считает разные дни и хранит дату награды после сезона',
      () {
    final days = [
      '2027-03-01',
      '2026-11-30',
      '2027-02-28',
      '2026-12-01',
      '2026-12-01',
      '2027-01-15'
    ];
    expect(winterDays(days, '2027-01-01'), ['2026-12-01']);
    expect(winterDays(days, '2027-04-01'),
        ['2026-12-01', '2027-01-15', '2027-02-28']);
  });
  testWidgets('Коллекция отображает полученный трофей и скрывает секрет',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: CollectionPage({'Первое выполненное дело': '2027-01-02'})));
    expect(find.text('Собрано 1 из 6'), findsOneWidget);
    expect(find.text('Обычный · 2027-01-02'), findsOneWidget);
    expect(find.text('Семилучевая звезда'), findsNothing);
    await tester.tap(find.text('Карандаш хрониста'));
    await tester.pumpAndSettle();
    expect(find.text('Получен за достижение «Первое выполненное дело»'),
        findsOneWidget);
  });
  testWidgets(
      'Профиль на узком экране показывает историю и открывает ветку навыка',
      (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
        home: DevelopmentPage([
      {'kind': 'skill', 'group_name': 'Музыка', 'name': 'Гитара', 'baseline': 0}
    ], {
      ('skills', 'Гитара'): {'2027-01-04': 21}
    })));
    await tester.tap(find.text('Навыки'));
    await tester.pumpAndSettle();
    expect(find.text('Практик · 21 XP'), findsOneWidget);
    await tester.tap(find.text('Гитара'));
    await tester.pumpAndSettle();
    expect(find.text('2027-01-04'), findsOneWidget);
    await tester.tap(find.text('Добавить навык'));
    await tester.pumpAndSettle();
    expect(find.text('Ветка навыка'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('Пределы характеристик и уровни освоения', () {
    expect(traitScore(10, {'a': 210, 'b': 20}), 11);
    expect(traitScore(99, {'a': 21, 'b': 21}), 100);
    expect([0, 20, 21, 62, 63].map(skillTier),
        ['Базовый', 'Базовый', 'Практик', 'Практик', 'Мастер']);
  });
  test('Профиль, награды и отмена на границе двух недель', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('app21-development-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    for (final name in ['Память', 'Логика', 'Речь', 'Счёт', 'Внимание']) {
      await addProfileEntry('trait', 'Интеллект', name, 5);
    }
    await expectLater(addProfileEntry('trait', 'интеллект', 'Ритм', 0),
        throwsFormatException);
    await expectLater(
        addProfileEntry('trait', 'Другое', 'ПАМЯТЬ', 0), throwsFormatException);
    await addProfileEntry('skill', 'Музыка', 'Гитара', 0);
    await addProfileEntry('skill', 'Музыка', 'Блюз', 0, parentSkill: 'Гитара');
    final start = DateTime.utc(2027, 1, 4); // Monday
    for (var i = 0; i < 3; i++) {
      final id = await db.insert('activities', {
        'title': 'Дело $i',
        'habit': 0,
        'start_day': dayKey(start),
        'interval_days': 1,
        'traits': 'память, Память',
        'skills': 'Гитара',
        'reward': 3
      });
      for (var n = 0; n < (i == 0 ? 8 : 1); n++) {
        await db.insert('completions',
            {'day': dayKey(start.add(Duration(days: n))), 'activity_id': id});
      }
    }
    final end = start.add(const Duration(days: 7));
    final p = await readProgress(end);
    expect(p.traits['Память'], 30);
    expect(p.tagHistory[('traits', 'Память')]!.length, 8);
    expect(p.milestones['Семь дней подряд'], '2027-01-10');
    expect(p.crystals, 4); // first, tenth, streak, one weekly reward
    expect(p.xp, 30 + 1 + 1 + 2 + 3 * 5);
    expect((await readProgress(start)).crystals, 1);
    await db.delete('completions', where: 'day=?', whereArgs: ['2027-01-07']);
    final undone = await readProgress(end);
    expect(undone.crystals, 2);
    expect(undone.milestones.containsKey('Семь дней подряд'), isFalse);
    expect(
        undone.rewardHistory
            .where((r) => r.reason == 'Три разных дела за день'),
        hasLength(1));
  });
}
