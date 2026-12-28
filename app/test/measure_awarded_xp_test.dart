import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/measures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _start = DateTime(2027, 1, 4, 9);
final _now = DateTime(2027, 1, 4, 12);

Future<Database> _fixture() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final dir = Directory.systemTemp.createTempSync('app21-measure-xp-');
  await databaseFactory.setDatabasesPath(dir.path);
  final db = await openJournal();
  addTearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });
  return db;
}

// Only an isolated test fixture activates a cycle; the read model never does.
Future<void> _activateFixture(Database db) async {
  final id = (await db.query('character_cycles', where: "status='pending'"))
      .single['id'] as int;
  await db.transaction((tx) async {
    await tx.update(
        'character_cycles',
        {
          'status': 'active',
          'started_at': _start.millisecondsSinceEpoch,
          'start_day': dayKey(_start)
        },
        where: 'id=?',
        whereArgs: [id]);
    await tx.insert('cycle_cutoffs', {'cycle_id': id, 'start_minute': 9 * 60});
  });
}

void main() {
  test('Measure XP projection is read-only, signed, and scoped to lineage',
      () async {
    final db = await _fixture();
    await saveMeasure(db, Measure.water, _now, 2000, 2000, at: _now);
    expect(await readMeasureXp(db, Measure.water, _now, at: _now), isNull);
    await _activateFixture(db);
    final old = await readMeasureXp(db, Measure.water, _now, at: _now);
    expect(old?.scope, MeasureXpScope.historical);
    expect(old?.xp, 0);
    await saveMeasure(db, Measure.water, _now, 2100, 2000, at: _now);
    expect((await readMeasureXp(db, Measure.water, _now, at: _now))?.scope,
        MeasureXpScope.historical);

    expect(await readMeasureXp(db, Measure.steps, _now, at: _now),
        (scope: MeasureXpScope.currentCycle, xp: 0));
    await saveMeasure(db, Measure.steps, _now, 8000, 8000, at: _now);
    expect(await readMeasureXp(db, Measure.steps, _now, at: _now),
        (scope: MeasureXpScope.currentCycle, xp: 5));
    await saveMeasure(db, Measure.steps, _now, 7900, 8000, at: _now);
    final count = (await db.query('reward_ledger')).length;
    expect(await readMeasureXp(db, Measure.steps, _now, at: _now),
        (scope: MeasureXpScope.currentCycle, xp: 0));
    expect((await db.query('reward_ledger')).length, count);
    expect(
        (await readMeasureXp(db, Measure.sleep, DateTime(2027, 1, 3), at: _now))
            ?.scope,
        MeasureXpScope.beforeCycle);
    expect(
        (await readMeasureXp(db, Measure.steps, DateTime(2027, 1, 5), at: _now))
            ?.scope,
        MeasureXpScope.futureDate);
  });

  testWidgets('Confirmed current XP and archived measure labels are distinct',
      (tester) async {
    final db = (await tester.runAsync(_fixture))!;
    await tester.runAsync(() async {
      await saveMeasure(db, Measure.water, _now, 2000, 2000, at: _now);
      await _activateFixture(db);
      await saveMeasure(db, Measure.steps, _now, 8000, 8000, at: _now);
    });
    await tester.pumpWidget(MaterialApp(
        home: MeasurePage(Measure.steps, _now,
            clock: () => _now, key: const ValueKey('current'))));
    await tester.pumpAndSettle();
    expect(
        find.text('Подтверждено за сохранённые данные: 5 XP'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(
        home: MeasurePage(Measure.water, _now,
            clock: () => _now, key: const ValueKey('old'))));
    await tester.pumpAndSettle();
    expect(
        find.text('Историческая запись, без XP нового цикла'), findsOneWidget);
  });
}
