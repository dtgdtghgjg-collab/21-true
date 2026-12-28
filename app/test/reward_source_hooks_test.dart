import 'dart:io';

import 'package:app21/focus.dart';
import 'package:app21/journal.dart';
import 'package:app21/measures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> _db() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final dir = Directory.systemTemp.createTempSync('app21-reward-hooks-');
  await databaseFactory.setDatabasesPath(dir.path);
  final db = await openJournal();
  addTearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });
  return db;
}

void main() {
  final now = DateTime(2027, 1, 1, 12);
  test('Goal updates keep stable reward source; future fact rejected',
      () async {
    final db = await _db();
    expect(
        await saveMeasure(db, Measure.water, now, 100, 200, at: now), isTrue);
    final original = (await db.query('measure_source_links')).single;
    final id = original['source_id'] as int;
    expect(
        await saveMeasure(db, Measure.water, now, 200, 200, at: now), isTrue);
    expect((await db.query('measure_source_links')).single['source_id'], id);
    expect(
        await saveMeasure(db, Measure.water, now, 200, 200, at: now), isFalse);
    expect(await saveMeasure(db, Measure.water, now, 0, 200, at: now), isTrue);
    expect((await db.query('measure_source_links')).single['source_id'], id);
    expect(await db.query('reward_sources'), hasLength(1));
    await expectLater(
        saveMeasure(
            db, Measure.steps, now.add(const Duration(days: 1)), 8000, 8000,
            at: now),
        throwsArgumentError);
    expect(await db.query('measures'), hasLength(1));
    expect(await db.query('measure_source_links'), hasLength(1));
    expect(await db.query('reward_ledger'), isEmpty);
  });

  testWidgets('Interrupted timer source is deactivated; next timer gets new ID',
      (tester) async {
    final db = (await tester.runAsync(_db))!;
    final time = now;
    await tester.pumpWidget(
        MaterialApp(home: FocusPage(minutes: 25, clock: () => time)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать сессию'));
    await tester.pumpAndSettle();
    final first =
        (await db.query('focus_source_links')).single['source_id'] as int;
    expect(
        (await db.query('reward_sources', where: 'id=?', whereArgs: [first]))
            .single['active'],
        1);
    await tester.tap(find.text('Прервать сессию'));
    await tester.pumpAndSettle();
    expect(await db.query('focus'), isEmpty);
    expect(await db.query('focus_source_links'), isEmpty);
    expect(
        (await db.query('reward_sources', where: 'id=?', whereArgs: [first]))
            .single['active'],
        0);
    await tester.tap(find.text('Начать сессию'));
    await tester.pumpAndSettle();
    final next =
        (await db.query('focus_source_links')).single['source_id'] as int;
    expect(next, greaterThan(first));
    expect(await db.query('reward_ledger'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Existing future measure is viewable but actual save is disabled',
      (tester) async {
    final db = (await tester.runAsync(_db))!;
    final tomorrow = DateTime(2027, 1, 2);
    await tester.runAsync(() => db.insert('measures', {
          'kind': 'water',
          'day': '2027-01-02',
          'amount': 250,
          'goal': 2000,
        }));
    await tester.pumpWidget(MaterialApp(
        home: MeasurePage(Measure.water, tomorrow, clock: () => now)));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).at(1)).enabled,
        isFalse);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Сохранить'))
            .onPressed,
        isNull);
    expect(find.textContaining('Будущая дата:'), findsOneWidget);
    expect(await db.query('measures'), hasLength(1));
  });
}
