import 'dart:io';
import 'package:app21/chronicle.dart';

import 'package:app21/focus.dart';
import 'package:app21/journal.dart';
import 'package:app21/measures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
      'Подсказка предлагает последнюю пропущенную дату отслеживаемого показателя',
      () {
    final now = DateTime(2027, 1, 7);
    final records = <Map<String, Object?>>[
      {'kind': 'water', 'day': '2027-01-07', 'amount': 0},
      {'kind': 'steps', 'day': '2026-12-31'},
    ];
    expect(journalHint('2027-01-07', records, now),
        (kind: Measure.steps, day: '2027-01-07', count: 7));
    expect(journalHint('2027-01-07', [], now), isNull);
    expect(
        journalHint(
            '2027-01-07',
            [
              for (var d = 1; d <= 7; d++)
                {'kind': 'steps', 'day': '2027-01-0$d'}
            ],
            now),
        isNull);
  });
  test('Пропуски сна исключают текущую ночь, будущие даты и заполненные дни',
      () {
    final gaps = missingMeasureDays(
        '2027-01-03',
        Measure.sleep,
        [
          {'day': '2026-12-31', 'amount': 0}
        ],
        DateTime(2027, 1, 2));
    expect(gaps, ['2027-01-01', '2026-12-30', '2026-12-29', '2026-12-28']);
  });
  testWidgets(
      'Дневные показатели и возобновление таймера сохраняются в журнале',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-tracking-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = (await tester.runAsync(openJournal))!;
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    for (final kind in Measure.values) {
      await tester.pumpWidget(MaterialApp(
          home: MeasurePage(kind, DateTime(2027, 1, 1),
              clock: () => DateTime(2027, 1, 1, 12), key: ValueKey(kind))));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '123');
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      final row =
          (await db.query('measures', where: 'kind=?', whereArgs: [kind.name]))
              .single;
      expect(row['day'], kind == Measure.sleep ? '2026-12-31' : '2027-01-01');
      expect(row['amount'], 123);
    }
    await tester.pumpWidget(
        const MaterialApp(home: FocusPage(task: 'Глава', minutes: 1)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать сессию'));
    await tester.pumpAndSettle();
    expect(find.text('Прервать сессию'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    final end = DateTime.now().millisecondsSinceEpoch - 1;
    await db.update('focus', {'started': end - 60000, 'ends': end});
    await tester.pumpWidget(const MaterialApp(home: FocusPage()));
    await tester.pumpAndSettle();
    expect(find.text('Всего минут: 1 · XP: 1'), findsOneWidget);
    expect((await db.query('focus')).single['active'], 0);
    await tester.pumpWidget(const MaterialApp(home: Chronicle('2027-01-01')));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-26 — 2027-01-01'), findsOneWidget);
    await tester.tap(find.byTooltip('Предыдущая неделя'));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-19 — 2026-12-25'), findsOneWidget);
    await tester.tap(find.byTooltip('Следующая неделя'));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-26 — 2027-01-01'), findsOneWidget);
  });
}
