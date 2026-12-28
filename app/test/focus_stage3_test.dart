import 'dart:io';

import 'package:app21/activity_progress.dart';
import 'package:app21/chronicle.dart';
import 'package:app21/focus.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> testJournal(WidgetTester tester) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final dir = Directory.systemTemp.createTempSync('app21-focus-');
  await databaseFactory.setDatabasesPath(dir.path);
  final db = (await tester.runAsync(openJournal))!;
  addTearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });
  return db;
}

Future<void> selectPeriod(
    WidgetTester tester, String label, int expectedDays) async {
  final dropdown = find.byType(DropdownButton<int>);
  await tester.ensureVisible(dropdown);
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  // Tap the visible popup entry, not a cached label in DropdownButton's stack.
  final option = find.text(label).hitTestable();
  expect(option, findsOneWidget);
  await tester.tap(option);
  await tester.pumpAndSettle();
  expect(tester.widget<DropdownButton<int>>(dropdown).value, expectedDays);
  // Selecting in a scrolled ListView can leave the preceding summary offscreen.
  final historyList = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first; // The outer list; the text inputs each have their own Scrollable.
  await tester.scrollUntilVisible(find.text('Завершённые сессии'), -200,
      scrollable: historyList);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'Задача и произвольная длительность восстанавливаются; отмена без XP',
      (tester) async {
    final db = await testJournal(tester);
    var time = DateTime.now();
    final started = time;
    await tester.pumpWidget(
        MaterialApp(home: FocusPage(task: 'Глава', clock: () => time)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '37');
    await tester.tap(find.text('Начать сессию'));
    await tester.pumpAndSettle();
    final row = (await db.query('focus')).single;
    expect(row['task'], 'Глава');
    expect(row['day'], dayKey(started));
    expect(row['ends'],
        started.add(const Duration(minutes: 37)).millisecondsSinceEpoch);
    expect(row['active'], 1);
    expect((await readProgress(started)).sessions, 0);
    expect((await readProgress(started)).xp, 0);

    await tester.pumpWidget(const SizedBox());
    time = time.add(const Duration(minutes: 10));
    await tester.pumpWidget(MaterialApp(home: FocusPage(clock: () => time)));
    await tester.pumpAndSettle();
    expect(find.text('Глава'), findsOneWidget);
    expect(find.text('27:00'), findsOneWidget);
    await tester.tap(find.text('Прервать сессию'));
    await tester.pumpAndSettle();
    expect(await db.query('focus'), isEmpty);
    expect((await readProgress(started)).sessions, 0);
    expect((await readProgress(started)).xp, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Завершение после фона и полуночи сохраняется ровно один раз',
      (tester) async {
    final db = await testJournal(tester);
    final start = DateTime(2040, 12, 31, 23, 59);
    var time = start;
    await tester.pumpWidget(MaterialApp(
        home: FocusPage(task: 'Чтение', minutes: 2, clock: () => time)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать сессию'));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    time = start.add(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 5));
    expect((await db.query('focus')).single['active'], 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Всего минут: 2 · XP: 1'), findsOneWidget);
    expect((await db.query('focus')).single['active'], 0);
    expect((await db.query('focus')).single['day'], '2040-12-31');
    // The current convention credits the start date, even after midnight.
    expect((await readProgress(start)).sessions, 1);
    expect((await readProgress(time)).xp, 1);
    expect(
        (await chronicleWeek('2041-01-01'))
            .where((row) => row['kind'] == 3)
            .single['day'],
        '2040-12-31');

    await selectPeriod(tester, 'Сегодня', 1);
    expect(find.text('Всего минут: 0 · XP: 0'), findsOneWidget);
    await selectPeriod(tester, 'Последние 7 дней', 7);
    expect(find.text('Всего минут: 2 · XP: 1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    time = start.subtract(const Duration(minutes: 1));
    await tester.pumpWidget(MaterialApp(home: FocusPage(clock: () => time)));
    await tester.pumpAndSettle();
    expect(find.text('Всего минут: 2 · XP: 1'), findsOneWidget);
    expect((await db.query('focus')).single['active'], 0);
    expect((await readProgress(start)).xp, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Сводка истории учитывает всю выбранную выборку, не только страницу',
      (tester) async {
    final db = await testJournal(tester);
    final today = DateTime(2027, 1, 31, 12);
    for (var i = 0; i < 23; i++) {
      final start = i < 21
          ? today.subtract(Duration(minutes: i * 2 + 1))
          : today.subtract(Duration(days: i == 21 ? 8 : 32));
      await db.insert('focus', {
        'task': 'Сессия $i',
        'started': start.millisecondsSinceEpoch,
        'ends': start.add(const Duration(minutes: 1)).millisecondsSinceEpoch,
        'day': dayKey(start),
        'active': 0,
      });
    }
    await tester.pumpWidget(MaterialApp(home: FocusPage(clock: () => today)));
    await tester.pumpAndSettle();
    expect(find.text('Всего минут: 23 · XP: 23'), findsOneWidget);
    expect(find.text('Сессий: 23'), findsOneWidget);
    expect(find.text('Страница 1 из 2'), findsOneWidget);
    final next = find.byTooltip('Следующая страница');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Страница 2 из 2'), findsOneWidget);
    expect(find.text('Всего минут: 23 · XP: 23'), findsOneWidget);
    await selectPeriod(tester, 'Сегодня', 1);
    expect(find.text('Всего минут: 21 · XP: 21'), findsOneWidget);
    expect(find.text('Страница 1 из 2'), findsOneWidget);
    await selectPeriod(tester, 'Последние 30 дней', 30);
    expect(find.text('Всего минут: 22 · XP: 22'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
