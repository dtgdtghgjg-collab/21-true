import 'dart:io';

import 'package:app21/backups.dart';
import 'package:app21/collection.dart';
import 'package:app21/daily_event_card.dart';
import 'package:app21/developer_diagnostics_page.dart';
import 'package:app21/chess_game_page.dart';
import 'package:app21/concentration_game.dart';
import 'package:app21/logic_puzzle_page.dart';
import 'package:app21/memory_game_page.dart';
import 'package:app21/reaction_game.dart';
import 'package:app21/journal.dart';
import 'package:app21/main.dart';
import 'package:app21/personal_profile.dart';
import 'package:app21/profile_home.dart';
import 'package:app21/projects.dart';
import 'package:app21/workouts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Finder _tab(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
}

Future<void> _select(WidgetTester tester, String label) async {
  await tester.tap(_tab(label));
  await _settle(tester);
  expect(tester.takeException(), isNull);
}

Future<void> _revealVisible(WidgetTester tester, Finder target,
    {double delta = 150}) async {
  final scrollable = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, delta, scrollable: scrollable);
  await tester.ensureVisible(target);
  await _settle(tester);
  expect(target.hitTestable(), findsOneWidget);
}

Future<void> _tapVisible(WidgetTester tester, Finder target,
    {double delta = 150}) async {
  await _revealVisible(tester, target, delta: delta);
  await tester.tap(target.hitTestable());
  await _settle(tester);
}

Future<void> _choose(WidgetTester tester, Finder button, DateTime date) async {
  await tester.tap(button);
  await _settle(tester);
  final dialog = find.byType(DatePickerDialog);
  final loc = MaterialLocalizations.of(tester.element(dialog));
  await tester.tap(find.byTooltip(loc.inputDateModeButtonLabel));
  await _settle(tester);
  await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      loc.formatCompactDate(date));
  await tester.tap(find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, loc.okButtonLabel)));
  await _settle(tester);
}

void main() {
  late Directory folder;
  late Database db;
  late Database archive;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-navigation-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal().timeout(const Duration(seconds: 10));
    await backupSettings().timeout(const Duration(seconds: 10));
    archive = await openDatabase('app21-backups.db')
        .timeout(const Duration(seconds: 10));
  });
  tearDown(() async {
    await archive.close().timeout(const Duration(seconds: 10));
    await db.close().timeout(const Duration(seconds: 10));
    await folder.delete(recursive: true);
  });

  testWidgets(
      'Пять вкладок на 375px, профиль содержит тренировки и общую выбранную дату',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MaterialApp(home: CalendarScreen()));
    await _settle(tester);
    final nav = find.byType(NavigationBar);
    final actualToday = dayKey(DateTime.now());
    final firstRoll =
        (await tester.runAsync(() => db.query('daily_event_rolls')))!;
    expect(firstRoll, hasLength(1));
    expect(firstRoll.single['day'], actualToday);
    expect(
        tester
            .widget<NavigationBar>(nav)
            .destinations
            .map((w) => (w as NavigationDestination).label)
            .toList(),
        ['Дейлики', 'Предметы', 'Мини-игры', 'Календарь', 'Профиль']);
    await _revealVisible(tester, find.byType(TextField));
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    expect(find.text('Песеты · 0'), findsOneWidget);
    expect(find.text('Изотрет · 0'), findsOneWidget);
    await _select(tester, 'Предметы');
    expect(find.byType(CollectionPage), findsOneWidget);
    await _select(tester, 'Мини-игры');
    expect(find.byType(ProjectsPage), findsOneWidget);
    expect(find.byType(DailyEventCard), findsOneWidget);
    const gamePages = <String, Type>{
      'reaction': ReactionGamePage,
      'concentration': ConcentrationGamePage,
      'memory': MemoryGamePage,
      'logic': LogicPuzzlePage,
      'chess': ChessGamePage,
    };
    for (final game in gamePages.entries) {
      final launch = find.byKey(ValueKey('game-${game.key}'));
      expect(launch, findsOneWidget);
      await tester.ensureVisible(launch);
      await _settle(tester);
      expect(launch.hitTestable(), findsOneWidget);
      await tester.tap(launch);
      await _settle(tester);
      expect(find.byType(game.value), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await _settle(tester);
      expect(tester.widget<NavigationBar>(nav).selectedIndex, 2);
    }
    await _select(tester, 'Дейлики');
    await tester.tap(find.text('Это было вчера'));
    await _settle(tester);
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    await _select(tester, 'Профиль');
    expect(find.byType(PersonalProfileCard), findsOneWidget);
    await _tapVisible(tester, find.widgetWithText(ListTile, 'Тренировки'));
    expect(find.byType(ProfileWorkoutPage), findsOneWidget);
    expect(dayKey(tester.widget<WorkoutLog>(find.byType(WorkoutLog)).day),
        dayKey(yesterday));
    await _choose(tester, find.byKey(const ValueKey('workout-day')), today);
    expect(dayKey(tester.widget<WorkoutLog>(find.byType(WorkoutLog)).day),
        dayKey(today));
    await tester.pageBack();
    await _settle(tester);
    expect(tester.widget<NavigationBar>(nav).selectedIndex, 4);
    final diagnostics =
        find.widgetWithText(ListTile, 'Диагностика разработчика');
    await _tapVisible(tester, diagnostics);
    expect(find.byType(DeveloperDiagnosticsPage), findsOneWidget);
    expect(find.text('Диагностика выключена'), findsOneWidget);
    await tester.tap(find.text('Режим разработчика'));
    await _settle(tester);
    expect(find.text('Обновить диагностику'), findsOneWidget);
    expect(find.text('Версия схемы SQLite (user_version)'), findsNothing);
    await tester.pageBack();
    await _settle(tester);
    await _tapVisible(tester, diagnostics);
    expect(find.text('Обновить диагностику'), findsOneWidget);
    expect(find.text('Версия схемы SQLite (user_version)'), findsNothing);
    await tester.tap(find.text('Режим разработчика'));
    await _settle(tester);
    expect(find.text('Диагностика выключена'), findsOneWidget);
    await tester.pageBack();
    await _settle(tester);
    await _select(tester, 'Календарь');
    final dateButton = find.byKey(const ValueKey('selected-day'));
    await _revealVisible(tester, dateButton, delta: -150);
    final loc = MaterialLocalizations.of(tester.element(dateButton));
    expect(
        find.descendant(
            of: dateButton, matching: find.text(loc.formatFullDate(today))),
        findsOneWidget);
    final selectedCell = find.byKey(ValueKey(('calendar-day', dayKey(today))));
    await _revealVisible(tester, selectedCell);
    expect(tester.widget<Semantics>(selectedCell).properties.selected, isTrue);
    await tester.tap(find.byTooltip('Характеристики и навыки'));
    await _settle(tester);
    expect(find.text('Развитие'), findsOneWidget);
    await tester.pageBack();
    await _settle(tester);
    await _revealVisible(tester, find.byType(TextField));
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    // Calendar/date/tab changes and foreground resume cannot reroll the actual day.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _settle(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect((await tester.runAsync(() => db.query('daily_event_rolls')))!,
        firstRoll);
    final guards =
        (await tester.runAsync(() => db.query('daily_event_open_guard')))!;
    expect(guards, hasLength(1));
    expect(guards.single['day'], actualToday);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Шапка обновляет реальный сегодняшний баланс после отметок и покупки',
      (tester) async {
    final today = dayKey(DateTime.now());
    await tester.runAsync(() async {
      for (final title in ['Первое дело', 'Второе дело', 'Третье дело']) {
        final id = await db.insert('activities', {
          'title': title,
          'habit': 0,
          'start_day': today,
          'interval_days': 1
        });
        if (title != 'Третье дело') await setCompletion(db, id, today, true);
      }
    });
    await tester.pumpWidget(const MaterialApp(home: CalendarScreen()));
    await _settle(tester);
    expect(find.text('Песеты · 2'), findsOneWidget);
    expect(find.text('Изотрет · 1'), findsOneWidget);
    await _select(tester, 'Дейлики');
    final task = find
        .ancestor(
            of: find.textContaining('Третье дело'),
            matching: find.byType(ListTile))
        .first;
    final checkbox = find.descendant(of: task, matching: find.byType(Checkbox));
    await _tapVisible(tester, checkbox);
    expect(find.text('Песеты · 3'), findsOneWidget);
    await _tapVisible(tester, checkbox);
    expect(find.text('Песеты · 2'), findsOneWidget);
    await _tapVisible(tester, checkbox);
    expect(find.text('Песеты · 3'), findsOneWidget);
    await _tapVisible(tester, find.text('Это было вчера'), delta: -150);
    expect(find.text('Песеты · 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Магазин'));
    await _settle(tester);
    final offer = find.widgetWithText(ListTile, 'Янтарная закладка');
    await _tapVisible(
        tester, find.descendant(of: offer, matching: find.text('Купить')));
    expect(find.descendant(of: offer, matching: find.text('В коллекции')),
        findsOneWidget);
    await tester.pageBack();
    await _settle(tester);
    expect(find.text('Песеты · 0'), findsOneWidget);
    await _select(tester, 'Предметы');
    await tester.scrollUntilVisible(find.text('Янтарная закладка'), 150,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Янтарная закладка'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
