import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/workout_catalog.dart';
import 'package:app21/workout_storage.dart';
import 'package:app21/workouts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Finder _field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label);

Finder _parameter(String part, int index) =>
    find.byKey(ValueKey(('workout-parameter-$part', index)));

Future<void> _reveal(WidgetTester tester, Finder target,
    {double delta = 150}) async {
  final scrollable = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, delta, scrollable: scrollable);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _tapForm(WidgetTester tester, Finder target,
    {double delta = 150}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await _reveal(tester, target, delta: delta);
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, Finder field, String value,
    {double delta = 150}) async {
  await _reveal(tester, field, delta: delta);
  await tester.enterText(field, value);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

Future<void> _addParameter(
    WidgetTester tester, int index, String name, String value) async {
  await _tapForm(tester, find.text('Добавить параметр'));
  await _enter(tester, _parameter('name', index), name);
  await _enter(tester, _parameter('value', index), value);
}

Future<Map<String, String>> _fields(Database db, int id) async => {
      for (final row in await db
          .query('workout_fields', where: 'entry_id=?', whereArgs: [id]))
        row['name'] as String: row['value'] as String
    };

Future<Map<String, Object?>> _metadata(Database db, int id) async =>
    (await db.query('workout_metadata', where: 'entry_id=?', whereArgs: [id]))
        .single;

Future<Map<String, Object?>> _entry(Database db, int id) async =>
    (await db.query('workout_entries', where: 'id=?', whereArgs: [id])).single;

void main() {
  test('Каталог покрывает четыре категории без повторов и старые подсказки',
      () {
    final names = workoutPresets.values.expand((items) => items).toList();
    expect(workoutPresets.keys.toSet(),
        {'Гантели', 'Собственный вес', 'Подвижность', 'Кардио'});
    expect(names, hasLength(64));
    expect(names.map(workoutFieldKey).toSet(), hasLength(64));
    expect(workoutPresets['Гантели']!.take(3),
        ['Сгибание рук', 'Тяга гантели', 'Жим гантелей']);
    expect(workoutPresets['Собственный вес']!.take(3),
        ['Приседания', 'Отжимания', 'Выпады']);
  });

  test('Поля свободного ввода не теряют значения и исключают дубликаты', () {
    expect(validatedWorkoutFields({' Темп ': 'свой', 'Заметка': 'два подхода'}),
        {'Темп': 'свой', 'Заметка': 'два подхода'});
    expect(
        () => validatedWorkoutFields({'Отдых': '30 сек', ' отдых ': '45 сек'}),
        throwsArgumentError);
    expect(() => validatedWorkoutFields({'Отдых': '  '}), throwsArgumentError);
  });

  test('Метаданные, поля и старый день сохраняются в файле, сбой откатывается',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final folder =
        await Directory.systemTemp.createTemp('app21-workout-fields-');
    await databaseFactory.setDatabasesPath(folder.path);
    var db = await openJournal();
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final oldId = await db.insert('workout_entries', {
      'day': '2027-02-01',
      'exercise': 'Тяга гантели',
      'sets': 2,
      'reps': 8,
      'weight_kg': 2.5
    });
    await db.insert('workout_metadata', {'entry_id': oldId});
    final old = await _entry(db, oldId);
    final created = DateTime.utc(2027, 2, 9, 8);
    final updated = DateTime.utc(2027, 2, 10, 9);
    final id = await saveWorkoutEntry(db,
        day: '2027-02-05',
        exercise: 'Планка',
        sets: 1,
        reps: 1,
        fields: {'Длительность': '30 сек', 'Отдых': '15 сек'},
        now: created);
    await saveWorkoutEntry(db,
        id: id,
        day: '2027-02-05',
        exercise: 'Планка',
        sets: 2,
        reps: 1,
        fields: {'Длительность': '45 сек'},
        now: updated);
    await saveWorkoutEntry(db,
        id: id,
        day: '2027-02-05',
        exercise: 'Планка',
        sets: 2,
        reps: 1,
        fields: {'Длительность': '45 сек'},
        now: updated.add(const Duration(days: 1)));
    final saved = await _entry(db, id);
    final savedMeta = await _metadata(db, id);
    expect(savedMeta['created_at'], created.millisecondsSinceEpoch);
    expect(savedMeta['updated_at'], updated.millisecondsSinceEpoch);
    expect(saved['weight_kg'], isNull);

    await db.execute(
        "CREATE TRIGGER fail_workout_field BEFORE INSERT ON workout_fields "
        "WHEN NEW.name='Отказ' BEGIN SELECT RAISE(ABORT, 'forced failure'); END");
    await expectLater(
        saveWorkoutEntry(db,
            id: id,
            day: '2027-02-05',
            exercise: 'Планка',
            sets: 3,
            reps: 2,
            fields: {'Отказ': 'тест'},
            now: updated.add(const Duration(days: 2))),
        throwsA(isA<DatabaseException>()));
    expect(await _entry(db, id), saved);
    expect(await _metadata(db, id), savedMeta);
    expect(await _fields(db, id), {'Длительность': '45 сек'});
    await db.execute('DROP TRIGGER fail_workout_field');

    await db.close();
    db = await openJournal();
    expect(await _entry(db, oldId), old);
    expect(await _metadata(db, oldId), {
      'entry_id': oldId,
      'created_at': null,
      'updated_at': null,
    });
    expect(await _fields(db, oldId), isEmpty);
    expect(await _entry(db, id), saved);
    expect(await _metadata(db, id), savedMeta);
    expect(await _fields(db, id), {'Длительность': '45 сек'});

    await saveWorkoutEntry(db,
        id: oldId,
        day: '2027-02-01',
        exercise: 'Тяга гантели',
        sets: 3,
        reps: 8,
        weightKg: 2.5,
        now: updated);
    expect((await _metadata(db, oldId))['created_at'], isNull);
    expect((await _metadata(db, oldId))['updated_at'],
        updated.millisecondsSinceEpoch);

    await db.delete('workout_entries', where: 'id=?', whereArgs: [id]);
    expect(await _fields(db, id), isEmpty);
    expect(
        await db
            .query('workout_metadata', where: 'entry_id=?', whereArgs: [id]),
        isEmpty);
    expect(await _entry(db, oldId), containsPair('day', '2027-02-01'));
  });

  testWidgets('Поиск без гантелей, свои параметры и правка истории на 375px',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-workout-custom-ui-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = (await tester.runAsync(openJournal))!;
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final oldId = await db.insert('workout_entries', {
      'day': '2027-02-01',
      'exercise': 'Сгибание рук',
      'sets': 1,
      'reps': 5,
      'weight_kg': 2.5
    });
    await db.insert('workout_metadata', {'entry_id': oldId});
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: WorkoutLog(day: DateTime(2027, 2, 5))))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Записать упражнение'));
    await tester.pumpAndSettle();
    await _tapForm(tester, find.text('Каталог упражнений'));
    expect(find.text('Найдено: 64'), findsOneWidget);
    await tester.enterText(_field('Найти упражнение'), 'скакал');
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 1'), findsOneWidget);
    await tester.tap(find.text('Прыжки со скакалкой'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_field('Упражнение')).controller!.text,
        'Прыжки со скакалкой');
    expect(_field('Вес одной гантели, кг'), findsNothing);
    await _enter(tester, _field('Подходы'), '2');
    await _enter(tester, _field('Повторения в подходе'), '7');
    await _addParameter(tester, 0, 'Длительность', '12 мин');
    await _addParameter(tester, 1, ' длительность ', '45 сек');
    await _tapForm(tester, find.text('Сохранить'));
    expect(find.text('Названия параметров не должны повторяться.'),
        findsOneWidget);
    expect(
        await db.query('workout_entries',
            where: 'day=?', whereArgs: ['2027-02-05']),
        isEmpty);
    await _enter(tester, _parameter('name', 1), 'Отдых', delta: -150);
    await _tapForm(tester, find.text('Сохранить'));

    final saved = (await db.query('workout_entries',
            where: 'day=?', whereArgs: ['2027-02-05']))
        .single;
    final id = saved['id'] as int;
    expect(saved['weight_kg'], isNull);
    expect(
        await _fields(db, id), {'Длительность': '12 мин', 'Отдых': '45 сек'});
    final created = (await _metadata(db, id))['created_at'];
    expect(created, isA<int>());
    expect(find.textContaining('Дней: 2 · Подходов: 3 · Повторений: 19'),
        findsOneWidget);

    await tester.tap(find.text('Прыжки со скакалкой'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Создано:'), findsOneWidget);
    await _enter(tester, _parameter('value', 0), '15 мин');
    await _tapForm(tester, _parameter('remove', 1));
    await _tapForm(tester, find.text('Сохранить'));
    expect(await _fields(db, id), {'Длительность': '15 мин'});
    expect((await _metadata(db, id))['created_at'], created);
    expect((await _metadata(db, oldId))['created_at'], isNull);
    expect((await _entry(db, oldId))['exercise'], 'Сгибание рук');

    await tester.tap(find.text('Прыжки со скакалкой'));
    await tester.pumpAndSettle();
    await _tapForm(tester, _parameter('remove', 0));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(await _fields(db, id), {'Длительность': '15 мин'});
    await tester.pumpWidget(const SizedBox());
  });
}
