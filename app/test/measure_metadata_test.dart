import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/measures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final eventDay = DateTime(2026, 12, 31);
  final created = DateTime.utc(2027, 1, 1, 8);
  final corrected = DateTime.utc(2027, 1, 2, 10);

  Future<Database> fresh() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-measure-meta-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    return db;
  }

  test('Создание и коррекция каждого показателя хранят момент отдельно от дня',
      () async {
    final db = await fresh();
    for (final kind in Measure.values) {
      expect(
          await saveMeasure(db, kind, eventDay, 0, kind.initialGoal,
              at: created),
          isTrue);
      var row = (await readMeasureHistory(db, kind, eventDay)).single;
      expect(row['day'], '2026-12-31');
      expect(row['created_at'], created.millisecondsSinceEpoch);
      expect(row['updated_at'], created.millisecondsSinceEpoch);
      expect(
          await saveMeasure(db, kind, eventDay, 0, kind.initialGoal,
              at: corrected),
          isFalse);
      row = (await readMeasureHistory(db, kind, eventDay)).single;
      expect(row['updated_at'], created.millisecondsSinceEpoch);
      expect(
          await saveMeasure(db, kind, eventDay, 123, kind.initialGoal + 1,
              at: corrected),
          isTrue);
      row = (await readMeasureHistory(db, kind, eventDay)).single;
      expect(row['amount'], 123);
      expect(row['goal'], kind.initialGoal + 1);
      expect(row['created_at'], created.millisecondsSinceEpoch);
      expect(row['updated_at'], corrected.millisecondsSinceEpoch);
    }
    expect(await db.query('measures'), hasLength(3));
    expect(await db.query('measure_metadata'), hasLength(3));
  });

  test('Legacy creation остаётся неизвестным и допускает реальный откат часов',
      () async {
    final db = await fresh();
    for (final kind in [Measure.water, Measure.steps]) {
      await db.insert('measures',
          {'kind': kind.name, 'day': '2026-12-31', 'amount': 2, 'goal': 5});
      if (kind == Measure.water) {
        await db.insert('measure_metadata', {
          'kind': kind.name,
          'day': '2026-12-31',
          'created_at': null,
          'updated_at': null
        });
      }
      expect(await saveMeasure(db, kind, eventDay, 2, 5, at: created), isFalse);
      var row = (await readMeasureHistory(db, kind, eventDay)).single;
      expect(row['created_at'], isNull);
      expect(row['updated_at'], isNull);
      expect(
          await saveMeasure(db, kind, eventDay, 3, 5, at: corrected), isTrue);
      row = (await readMeasureHistory(db, kind, eventDay)).single;
      expect(row['created_at'], isNull);
      expect(row['updated_at'], corrected.millisecondsSinceEpoch);
    }
    await saveMeasure(db, Measure.sleep, eventDay, 480, 480, at: created);
    final clockRollback = DateTime.utc(2026, 12, 30, 8);
    expect(
        await saveMeasure(db, Measure.sleep, eventDay, 460, 480,
            at: clockRollback),
        isTrue);
    final row = (await readMeasureHistory(db, Measure.sleep, eventDay)).single;
    expect(row['created_at'], created.millisecondsSinceEpoch);
    expect(row['updated_at'], clockRollback.millisecondsSinceEpoch);
  });

  testWidgets('Сон за вчера; только известные timestamps показаны в истории',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(750, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = (await tester.runAsync(fresh))!;
    await tester.runAsync(() async {
      await db.insert('measures',
          {'kind': 'sleep', 'day': '2026-12-30', 'amount': 400, 'goal': 480});
      await db.insert('measure_metadata', {
        'kind': 'sleep',
        'day': '2026-12-30',
        'created_at': null,
        'updated_at': null
      });
      await saveMeasure(db, Measure.sleep, eventDay, 480, 480, at: created);
      await saveMeasure(db, Measure.sleep, eventDay, 470, 480, at: corrected);
    });
    await tester.pumpWidget(
        MaterialApp(home: MeasurePage(Measure.sleep, DateTime(2027, 1, 1))));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-31'), findsWidgets);
    expect(find.text('2026-12-30'), findsOneWidget);
    expect(find.textContaining('Внесено:'), findsOneWidget);
    expect(find.textContaining('Изменено:'), findsOneWidget);
    expect(find.text('470 / 480 мин'), findsOneWidget);
  });
}
