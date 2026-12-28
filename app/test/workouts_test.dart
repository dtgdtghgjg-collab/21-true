import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/workouts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Finder workoutField(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label);

Future<void> revealWorkoutForm(WidgetTester tester, Finder target,
    {double delta = 150}) async {
  final scrollable = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, delta, scrollable: scrollable);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> enterWorkoutField(WidgetTester tester, String label, String value,
    {double delta = 150}) async {
  final target = workoutField(label);
  await revealWorkoutForm(tester, target, delta: delta);
  await tester.enterText(target, value);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

Future<void> tapWorkoutForm(WidgetTester tester, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final target = find.text(label);
  await revealWorkoutForm(tester, target);
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Запись с дробным весом, исправление и удаление упражнения',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-workout-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = (await tester.runAsync(openJournal))!;
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    for (final date in [
      '2027-01-31',
      '2027-02-01',
      '2027-02-07',
      '2027-02-08'
    ]) {
      await db.insert('workout_entries',
          {'day': date, 'exercise': 'Тест', 'sets': 1, 'reps': 5});
    }
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: WorkoutLog(day: DateTime(2027, 2, 5)))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Записать упражнение'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('С гантелями'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тяга гантели'));
    await enterWorkoutField(tester, 'Подходы', '3');
    await enterWorkoutField(tester, 'Повторения в подходе', '8');
    await enterWorkoutField(tester, 'Вес одной гантели, кг', '0');
    await tapWorkoutForm(tester, 'Сохранить');
    await tester.pumpAndSettle();
    expect(find.text('Проверь вес одной гантели.'), findsOneWidget);
    expect(
        await db.query('workout_entries',
            where: 'day=?', whereArgs: ['2027-02-05']),
        isEmpty);
    await enterWorkoutField(tester, 'Вес одной гантели, кг', '2,5',
        delta: -150);
    await tapWorkoutForm(tester, 'Сохранить');
    await tester.pumpAndSettle();
    expect(find.text('3 × 8 · 2,5 кг на гантель'), findsOneWidget);
    expect(find.textContaining('Дней: 3 · Подходов: 5 · Повторений: 34'),
        findsOneWidget);
    expect(
        (await db.query('workout_entries', where: 'weight_kg IS NOT NULL'))
            .single['day'],
        '2027-02-05');
    await tester.tap(find.text('Тяга гантели'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('С гантелями'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отжимания'));
    await tapWorkoutForm(tester, 'Сохранить');
    await tester.pumpAndSettle();
    expect(find.text('3 × 8 · без гантелей'), findsOneWidget);
    await tester.tap(find.text('Отжимания'));
    await tester.pumpAndSettle();
    await tapWorkoutForm(tester, 'Удалить запись');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(find.text('За этот день упражнений пока нет'), findsOneWidget);
    expect(find.textContaining('Дней: 2 · Подходов: 2 · Повторений: 10'),
        findsOneWidget);
  });

  testWidgets('Своё упражнение без гантелей сохраняется после отмены удаления',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-workout-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = (await tester.runAsync(openJournal))!;
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });

    Future<void> openDay(DateTime day) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: WorkoutLog(key: ValueKey(dayKey(day)), day: day))));
      await tester.pumpAndSettle();
    }

    final friday = DateTime(2027, 2, 5);
    const custom = 'Подъёмы на носки';
    await openDay(friday);
    await tester.tap(find.text('Записать упражнение'));
    await tester.pumpAndSettle();
    await enterWorkoutField(tester, 'Упражнение', custom);
    await enterWorkoutField(tester, 'Подходы', '2');
    await enterWorkoutField(tester, 'Повторения в подходе', '7');
    await tapWorkoutForm(tester, 'Сохранить');
    await tester.pumpAndSettle();

    await tester.tap(find.text(custom));
    await tester.pumpAndSettle();
    await tapWorkoutForm(tester, 'Удалить запись');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(find.text('Изменить запись'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await openDay(DateTime(2027, 2, 6));
    expect(find.text(custom), findsNothing);
    expect(find.text('За этот день упражнений пока нет'), findsOneWidget);
    expect(find.textContaining('Дней: 1 · Подходов: 2 · Повторений: 14'),
        findsOneWidget);
    await openDay(friday);
    expect(find.text(custom), findsOneWidget);
    expect(find.text('2 × 7 · без гантелей'), findsOneWidget);
  });
}
