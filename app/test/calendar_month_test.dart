import 'dart:io';

import 'package:app21/calendar_data.dart';
import 'package:app21/calendar_month.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Finder _day(String day) => find.byKey(ValueKey(('calendar-day', day)));

void main() {
  test('Сетка с понедельника, високосный февраль и граница года', () {
    final leap = calendarMonthCells(DateTime(2028, 2, 20));
    expect(leap.length % 7, 0);
    expect(leap.whereType<DateTime>().length, 29);
    expect(leap[DateTime(2028, 2, 1).weekday - 1], DateTime(2028, 2, 1));
    expect(leap.whereType<DateTime>().last, DateTime(2028, 2, 29));
    expect(
        calendarMonthCells(DateTime(2027, 2)).whereType<DateTime>().length, 28);
    final december = calendarMonthStart(DateTime(2027, 12, 31));
    final january =
        calendarMonthStart(DateTime.utc(december.year, december.month + 1));
    expect(january, DateTime.utc(2028, 1, 1));
    expect(calendarMonthCells(january).whereType<DateTime>().first,
        DateTime(2028, 1, 1));
    expect(
        calendarMonthCells(january)
            .whereType<DateTime>()
            .every((day) => day.month == 1),
        isTrue);
  });

  test(
      'Отметки берутся только за месяц, без пустых заметок и выдуманных событий',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('app21-month-markers-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    for (final record in [
      (day: '2019-12-31', body: 'За пределами'),
      (day: '2020-01-01', body: 'Начало'),
      (day: '2020-01-02', body: ' \n\t '),
      (day: '2020-01-31', body: 'Конец'),
      (day: '2020-02-01', body: 'За пределами')
    ]) {
      await db.insert('notes', {'day': record.day, 'body': record.body});
    }
    for (final day in ['2020-01-05', '2020-02-01']) {
      await saveCalendarMood(db, DateTime.parse(day), 7, ['calm'], '',
          at: DateTime(2020, 2, 2, 12));
    }
    for (final event in [
      (day: '2020-01-10', title: 'Прогулка', kind: 'personal'),
      (day: '2020-01-10', title: 'Праздник', kind: 'holiday'),
      (day: '2020-02-01', title: 'За пределами', kind: 'personal')
    ]) {
      await saveCalendarEvent(db,
          day: DateTime.parse(event.day),
          kind: event.kind,
          title: event.title,
          at: DateTime(2020, 1, 1, 12));
    }
    await db.insert('projects', {
      'title': 'Проект A',
      'deadline': '2020-01-31',
      'won_on': '2020-01-20'
    });
    await db.insert('projects', {
      'title': 'Проект B',
      'deadline': '2020-01-31',
    });
    await db.insert('projects', {
      'title': 'Другой месяц',
      'deadline': '2020-02-01',
      'won_on': '2020-02-01'
    });
    final marks = await readCalendarMonthMarkers(db, DateTime(2020, 1, 18));
    expect(marks.notes, {'2020-01-01', '2020-01-31'});
    expect(marks.moods, {'2020-01-05'});
    expect(marks.events, {'2020-01-10': 2});
    expect(marks.deadlines, {'2020-01-31': 2});
    expect(marks.victories, {'2020-01-20': 1});
  });

  testWidgets('Листание месяца не меняет общий день; 375px и запрет выбора',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final folder = Directory.systemTemp.createTempSync('app21-month-widget-');
    await databaseFactory.setDatabasesPath(folder.path);
    final db = (await tester.runAsync(openJournal))!;
    addTearDown(() async {
      await db.close();
      folder.deleteSync(recursive: true);
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var selected = DateTime(2027, 12, 31);
    var enabled = true;
    var picked = 0;
    final now = DateTime(2028, 1, 1, 12);
    late StateSetter redraw;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(padding: const EdgeInsets.all(20), children: [
      StatefulBuilder(builder: (context, setState) {
        redraw = setState;
        return CalendarMonth(
            selectedDay: selected,
            selectionEnabled: enabled,
            clock: () => now,
            openDatabase: () async => db,
            onSelectDay: (day) async => setState(() {
                  selected = day;
                  picked++;
                }));
      })
    ]))));
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(_day('2027-12-31')).properties.selected,
        isTrue);
    await tester.tap(find.byKey(const ValueKey('calendar-next-month')));
    await tester.pumpAndSettle();
    expect(selected, DateTime(2027, 12, 31));
    expect(picked, 0);
    expect(tester.widget<Semantics>(_day('2028-01-01')).properties.label,
        contains('Сегодня'));
    await tester.tap(_day('2028-01-15').hitTestable());
    await tester.pumpAndSettle();
    expect(selected, DateTime(2028, 1, 15));
    expect(picked, 1);
    expect(tester.widget<Semantics>(_day('2028-01-15')).properties.selected,
        isTrue);

    redraw(() => enabled = false);
    await tester.pumpAndSettle();
    final disabled = _day('2028-01-16');
    expect(tester.widget<Semantics>(disabled).properties.enabled, isFalse);
    await tester.tap(disabled, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(picked, 1);
    await tester.tap(find.byKey(const ValueKey('calendar-next-month')));
    await tester.pumpAndSettle();
    expect(_day('2028-02-29'), findsOneWidget);
    expect(selected, DateTime(2028, 1, 15));
    await tester.tap(find.byKey(const ValueKey('calendar-prev-month')));
    await tester.pumpAndSettle();
    expect(_day('2028-01-15'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('calendar-next-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('calendar-today')));
    await tester.pumpAndSettle();
    expect(_day('2028-01-01'), findsOneWidget);
    expect(picked, 1);
    redraw(() => enabled = true);
    await tester.pumpAndSettle();
    await tester.tap(_day('2028-01-01').hitTestable());
    await tester.pumpAndSettle();
    expect(selected, DateTime(2028, 1, 1));
    expect(picked, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
