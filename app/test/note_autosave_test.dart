import 'dart:async';
import 'dart:io';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:app21/main.dart';
import 'package:app21/note_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Notes extends Fake implements Database {
  final rows = <Object?, Map<String, Object?>>{};
  final allowWrite = Completer<void>();
  bool failNextWrite = false;

  Future<void> write(Database _, String day, String body) async {
    await allowWrite.future;
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('failed write');
    }
    rows[day] = {'day': day, 'body': body};
  }

  @override
  Future<List<Map<String, Object?>>> query(String table,
      {bool? distinct,
      List<String>? columns,
      String? where,
      List<Object?>? whereArgs,
      String? groupBy,
      String? having,
      String? orderBy,
      int? limit,
      int? offset}) async {
    final row = rows[whereArgs!.single];
    return [if (row != null) row];
  }
}

Finder get _dateButton => find.byKey(const ValueKey('selected-day'));

Finder _tab(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> _scrollTo(WidgetTester tester, Finder target,
    {double delta = 150}) async {
  final scrollable = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, delta, scrollable: scrollable);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _chooseDate(WidgetTester tester, DateTime date) async {
  final button = _dateButton;
  await _scrollTo(tester, button, delta: -150);
  await tester.tap(button.hitTestable());
  await tester.pumpAndSettle();
  final dialog = find.byType(DatePickerDialog);
  final localizations = MaterialLocalizations.of(tester.element(dialog));
  await tester.tap(find.byTooltip(localizations.inputDateModeButtonLabel));
  await tester.pumpAndSettle();
  await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      localizations.formatCompactDate(date));
  await tester.tap(find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, localizations.okButtonLabel)));
  await tester.pumpAndSettle();
}

void main() {
  group('Автосохранение в календаре', () {
    late Directory folder;
    late Database db;
    late Database archive;
    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      folder = await Directory.systemTemp.createTemp('app21-note-widgets-');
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
    testWidgets('Последняя правка сохраняется даже после закрытия календаря',
        (tester) async {
      final notes = _Notes();
      final key = dayKey(DateTime.now());
      notes.rows[key] = {'day': key, 'body': 'Исходный текст'};
      final calendar = MaterialApp(
          home: CalendarScreen(
              openNotes: () async => notes, writeNote: notes.write));
      await tester.pumpWidget(calendar);
      await tester.pump();
      final field = find.byType(TextField);
      await _scrollTo(tester, field);
      await tester.enterText(field, 'Промежуточный текст');
      await tester.pump();
      await tester.enterText(field, 'Исходный текст');
      await tester.pumpWidget(const SizedBox());
      notes.allowWrite.complete();
      await tester.pump();
      expect(notes.rows[key]!['body'], 'Исходный текст');
      await tester.pumpWidget(calendar);
      await tester.pump();
      await _scrollTo(tester, field);
      await tester.enterText(field, 'Последняя запись');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(calendar);
      await tester.pump();
      await _scrollTo(tester, field);
      expect(
          tester.widget<TextField>(field).controller!.text, 'Последняя запись');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        'При смене вкладки и даты автосохранение сохраняет каждую заметку',
        (tester) async {
      final notes = _Notes();
      final today = DateTime.now();
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      await tester.pumpWidget(MaterialApp(
          home: CalendarScreen(
              openNotes: () async => notes, writeNote: notes.write)));
      await tester.pump();

      final field = find.byType(TextField);
      await _scrollTo(tester, field);
      final dateButton = _dateButton;
      await tester.enterText(field, 'Черновик на сегодня');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await _scrollTo(tester, dateButton, delta: -150);
      expect(tester.widget<OutlinedButton>(dateButton).onPressed, isNull);
      await tester.tap(_tab('Профиль'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      await tester.tap(_tab('Календарь'));
      await tester.pumpAndSettle();
      await _scrollTo(tester, field);
      expect(tester.widget<TextField>(field).controller!.text,
          'Черновик на сегодня');
      await tester.enterText(field, 'Заметка на сегодня');
      notes.allowWrite.complete();
      await tester.pumpAndSettle();
      expect(notes.rows[dayKey(today)]!['body'], 'Заметка на сегодня');
      FocusManager.instance.primaryFocus?.unfocus();
      await _scrollTo(tester, dateButton, delta: -150);
      expect(tester.widget<OutlinedButton>(dateButton).onPressed, isNotNull);

      await _chooseDate(tester, yesterday);
      await _scrollTo(tester, field);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tester.enterText(field, 'Заметка за вчера');
      await tester.pumpAndSettle();
      expect(notes.rows[dayKey(yesterday)]!['body'], 'Заметка за вчера');
      await _chooseDate(tester, today);
      await _scrollTo(tester, field);
      expect(tester.widget<TextField>(field).controller!.text,
          'Заметка на сегодня');
      await _chooseDate(tester, yesterday);
      await _scrollTo(tester, field);
      expect(
          tester.widget<TextField>(field).controller!.text, 'Заметка за вчера');

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        'Ошибка записи не стирает текст; повтор сохраняет последнюю правку',
        (tester) async {
      final notes = _Notes()..failNextWrite = true;
      notes.allowWrite.complete();
      final key = dayKey(DateTime.now());
      notes.rows[key] = {'day': key, 'body': 'Исходная запись'};
      await tester.pumpWidget(MaterialApp(
          home: CalendarScreen(
              openNotes: () async => notes, writeNote: notes.write)));
      await tester.pump();
      final field = find.byType(TextField);
      await _scrollTo(tester, field);
      await tester.enterText(field, 'Новая запись');
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(notes.rows[key]!['body'], 'Исходная запись');
      expect(tester.widget<TextField>(field).controller!.text, 'Новая запись');
      await _scrollTo(tester, _dateButton, delta: -150);
      expect(tester.widget<OutlinedButton>(_dateButton).onPressed, isNull);
      final error = find.text('Не удалось сохранить. Попробуй ещё раз.');
      await _scrollTo(tester, error);
      expect(error, findsOneWidget);
      final saveButton = find.widgetWithText(FilledButton, 'Сохранить');
      await _scrollTo(tester, saveButton, delta: -150);
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
      await tester.tap(saveButton.hitTestable());
      await tester.pumpAndSettle();
      expect(notes.rows[key]!['body'], 'Новая запись');
      final success = find.text('Сохранено на устройстве');
      await _scrollTo(tester, success);
      expect(success, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Реальный автосейв откатывается при сбое записи метаданных',
        (tester) async {
      final day = dayKey(DateTime.now());
      await tester.pumpWidget(const MaterialApp(home: CalendarScreen()));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      await _scrollTo(tester, field);
      await tester.enterText(field, 'Первая версия');
      await tester.pumpAndSettle();
      Future<Map<String, Object?>> metadata() async =>
          (await db.query('note_metadata', where: 'day=?', whereArgs: [day]))
              .single;
      Future<String> body() async =>
          (await db.query('notes', where: 'day=?', whereArgs: [day]))
              .single['body'] as String;
      final original = await metadata();
      expect(await body(), 'Первая версия');
      expect(original['created_at'], isA<int>());
      expect(original['updated_at'], original['created_at']);

      await db.execute(
          "CREATE TRIGGER fail_note_metadata BEFORE UPDATE ON note_metadata "
          "BEGIN SELECT RAISE(ABORT, 'forced failure'); END");
      await tester.enterText(field, 'Вторая версия');
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(await body(), 'Первая версия');
      expect(await metadata(), original);
      expect(tester.widget<TextField>(field).controller!.text, 'Вторая версия');
      await _scrollTo(tester, _dateButton, delta: -150);
      expect(tester.widget<OutlinedButton>(_dateButton).onPressed, isNull);
      final error = find.text('Не удалось сохранить. Попробуй ещё раз.');
      await _scrollTo(tester, error);
      expect(error, findsOneWidget);

      await db.execute('DROP TRIGGER fail_note_metadata');
      final saveButton = find.widgetWithText(FilledButton, 'Сохранить');
      await _scrollTo(tester, saveButton, delta: -150);
      await tester.tap(saveButton.hitTestable());
      await tester.pumpAndSettle();
      expect(await body(), 'Вторая версия');
      final changed = await metadata();
      expect(changed['created_at'], original['created_at']);
      expect(changed['updated_at'],
          greaterThanOrEqualTo(original['updated_at'] as int));
      await _scrollTo(tester, find.text('Сохранено на устройстве'));
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets('Сетка не меняет день до сохранения черновика', (tester) async {
      final notes = _Notes();
      final today = DateUtils.dateOnly(DateTime.now());
      final other =
          DateTime(today.year, today.month, today.day == 1 ? 2 : today.day - 1);
      final first = dayKey(today), second = dayKey(other);
      notes.rows[first] = {'day': first, 'body': 'Первоначальная запись'};
      notes.rows[second] = {'day': second, 'body': 'Соседняя запись'};
      await tester.pumpWidget(MaterialApp(
          home: CalendarScreen(
              openNotes: () async => notes, writeNote: notes.write)));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      final otherCell = find.byKey(ValueKey(('calendar-day', second)));
      final todayCell = find.byKey(ValueKey(('calendar-day', first)));
      await _scrollTo(tester, field);
      await tester.enterText(field, 'Новый черновик');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await _scrollTo(tester, otherCell, delta: -150);
      expect(tester.widget<Semantics>(otherCell).properties.enabled, isFalse);
      await tester.tap(otherCell, warnIfMissed: false);
      await tester.pump();
      expect(notes.rows[first]!['body'], 'Первоначальная запись');
      await _scrollTo(tester, field);
      expect(
          tester.widget<TextField>(field).controller!.text, 'Новый черновик');

      notes.allowWrite.complete();
      await tester.pumpAndSettle();
      expect(notes.rows[first]!['body'], 'Новый черновик');
      await _scrollTo(tester, otherCell, delta: -150);
      expect(tester.widget<Semantics>(otherCell).properties.enabled, isTrue);
      await tester.tap(otherCell.hitTestable());
      await tester.pumpAndSettle();
      await _scrollTo(tester, field);
      expect(
          tester.widget<TextField>(field).controller!.text, 'Соседняя запись');

      await _scrollTo(tester, todayCell, delta: -150);
      await tester.tap(todayCell.hitTestable());
      await tester.pumpAndSettle();
      await _scrollTo(tester, field);
      expect(
          tester.widget<TextField>(field).controller!.text, 'Новый черновик');
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('Заметки дат и отдельные времена записи остаются после переоткрытия',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('app21-notes-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    var opened = db;
    addTearDown(() async {
      await opened.close();
      await dir.delete(recursive: true);
    });

    final created = DateTime.utc(2027, 2, 5, 12, 34);
    final changed = DateTime.utc(2027, 2, 6, 8, 15);
    final secondCreated = DateTime.utc(2027, 2, 7);
    const firstDay = '2026-12-31';
    const secondDay = '2027-01-01';
    const oldDay = '2026-12-30';
    await saveNote(db, firstDay, 'Последний день года', now: created);
    await saveNote(db, firstDay, 'Исправленный текст', now: changed);
    await saveNote(db, firstDay, 'Исправленный текст', now: secondCreated);
    await saveNote(db, secondDay, 'Первый день года', now: secondCreated);
    await db.insert('notes', {'day': oldDay, 'body': 'Старая запись'});
    await db.insert('note_metadata', {'day': oldDay});
    await saveNote(db, oldDay, 'Правка старой записи', now: changed);
    await db.close();
    opened = await openJournal();
    final rows = await opened.query('notes', orderBy: 'day');
    expect({
      for (final row in rows) row['day']: row['body']
    }, {
      oldDay: 'Правка старой записи',
      firstDay: 'Исправленный текст',
      secondDay: 'Первый день года',
    });
    final metadata = await opened.query('note_metadata', orderBy: 'day');
    expect(metadata, [
      {
        'day': oldDay,
        'created_at': null,
        'updated_at': changed.millisecondsSinceEpoch,
      },
      {
        'day': firstDay,
        'created_at': created.millisecondsSinceEpoch,
        'updated_at': changed.millisecondsSinceEpoch,
      },
      {
        'day': secondDay,
        'created_at': secondCreated.millisecondsSinceEpoch,
        'updated_at': secondCreated.millisecondsSinceEpoch,
      },
    ]);
  });
}
