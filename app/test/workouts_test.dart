import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/workouts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
    await tester.enterText(find.byType(TextFormField).at(1), '3');
    await tester.enterText(find.byType(TextFormField).at(2), '8');
    await tester.enterText(find.byType(TextFormField).at(3), '0');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Введи вес больше нуля'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(3), '2,5');
    await tester.tap(find.text('Сохранить'));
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
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('3 × 8 · без гантелей'), findsOneWidget);
    await tester.tap(find.text('Отжимания'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить запись'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(find.text('За этот день упражнений пока нет'), findsOneWidget);
    expect(find.textContaining('Дней: 2 · Подходов: 2 · Повторений: 10'),
        findsOneWidget);
  });
}
