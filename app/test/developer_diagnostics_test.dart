import 'dart:io';
import 'dart:ui' as ui;

import 'package:app21/character_cycle_service.dart';
import 'package:app21/developer_diagnostics.dart';
import 'package:app21/developer_diagnostics_page.dart';
import 'package:app21/development.dart';
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory folder;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-developer-readonly-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });

  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  Future<String> oneMediaAsset(DateTime at) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 2, 2),
        ui.Paint()..color = const ui.Color(0xff556677));
    final picture = recorder.endRecording();
    final rendered = await picture.toImage(2, 2);
    try {
      final data = (await rendered.toByteData(format: ui.ImageByteFormat.png))!;
      final asset = await db.transaction((tx) => saveMediaAssetIn(
          tx, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          mime: 'image/png',
          durationMs: null,
          label: 'Private fixture label',
          at: at));
      return asset.id;
    } finally {
      rendered.dispose();
      picture.dispose();
    }
  }

  test('Developer session always starts off, never stored', () {
    final session = DeveloperModeSession();
    expect(session.enabled, isFalse);
    session.setEnabled(true);
    expect(session.enabled, isTrue);
    expect(DeveloperModeSession().enabled, isFalse);
    session.setEnabled(false);
    expect(session.enabled, isFalse);
  });

  test('Real row counts and schema version; no reconciliation or record writes',
      () async {
    final at = DateTime.now(), day = dayKey(at);
    final preview = await readCharacterState(at: at);
    await startNewCharacter(
        expectedCycleId: preview.expectedCycleId,
        previewToken: preview.previewToken,
        baselines: {},
        at: at);
    await db.insert('notes', {'day': day, 'body': 'Sensitive note content'});
    final task = await createActivity(
        db,
        {
          'title': 'Sensitive task',
          'habit': 0,
          'start_day': day,
          'interval_days': 1,
          'rank': 'F',
          'reward': 5,
          'reward_mode': 'rank',
        },
        at: at);
    await setCompletion(db, task, day, true);
    await createActivity(
        db,
        {
          'title': 'Sensitive habit',
          'habit': 1,
          'start_day': day,
          'interval_days': 1,
          'rank': 'F',
          'reward': 5,
          'reward_mode': 'rank',
        },
        at: at);
    await db.insert('projects', {
      'title': 'Sensitive project',
      'deadline': day,
      'memory': '',
    });
    await addProfileEntry('skill', 'Group', 'Sensitive skill', 0);
    final assetId = await oneMediaAsset(at);
    await db.insert('note_attachments', {
      'note_day': day,
      'asset_id': assetId,
      'created_at': at.millisecondsSinceEpoch
    });
    await db.insert('note_labels', {
      'note_day': day,
      'kind': 'tag',
      'label': 'Private fixture tag',
      'canonical_label': 'private fixture tag',
      'created_at': at.millisecondsSinceEpoch
    });

    final tables = [
      'notes',
      'note_attachments',
      'note_labels',
      'activities',
      'completions',
      'projects',
      'profile_entries',
      'progress_tags',
      'media_assets',
      'reward_ledger',
      'reward_sources',
      'character_cycles',
      'skill_template_links',
    ];
    final before = {for (final table in tables) table: await db.query(table)};
    expect(before['reward_ledger'], isNotEmpty);
    final result = await readDeveloperDiagnostics(db);
    expect(result.schemaVersion, await db.getVersion());
    expect(result.counts[DiagnosticMetric.notes], 1);
    expect(result.counts[DiagnosticMetric.noteAttachments], 1);
    expect(result.counts[DiagnosticMetric.noteLabels], 1);
    expect(result.counts[DiagnosticMetric.dailies], 1);
    expect(result.counts[DiagnosticMetric.habits], 1);
    expect(result.counts[DiagnosticMetric.completions], 1);
    expect(result.counts[DiagnosticMetric.projects], 1);
    expect(result.counts[DiagnosticMetric.skills], 1);
    expect(result.counts[DiagnosticMetric.media], 1);
    expect(result.counts[DiagnosticMetric.ledger],
        before['reward_ledger']!.length);
    expect(await readForeignKeyViolationCount(db), 0);
    for (final table in tables) {
      expect(await db.query(table), before[table], reason: 'Read-only $table');
    }
  });

  test(
      'FK check reports actual count, not a hardcoded success, and repairs nothing',
      () async {
    // Temporary test database only: make one deliberately broken reference.
    await db.execute('PRAGMA foreign_keys=OFF');
    await db.insert('completions', {
      'activity_id': 999999,
      'day': '2026-01-01',
    });
    await db.execute('PRAGMA foreign_keys=ON');
    final before = await db.query('completions');
    expect(await readForeignKeyViolationCount(db), 1);
    expect(await db.query('completions'), before);
    expect(
        (await db.rawQuery('PRAGMA foreign_keys')).single['foreign_keys'], 1);
  });

  testWidgets(
      '375 px: OFF by default, explicit refresh/FK, no sensitive contents',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() => db.insert('notes', {
          'day': dayKey(DateTime.now()),
          'body': 'Private note never displayed',
        }));
    final session = DeveloperModeSession();
    var opens = 0;
    Future<Database> open() async {
      opens++;
      return db;
    }

    await tester.pumpWidget(MaterialApp(
        home: DeveloperDiagnosticsPage(session: session, openDb: open)));
    expect(find.text('Диагностика выключена'), findsOneWidget);
    expect(find.text('Обновить диагностику'), findsNothing);
    expect(opens, 0);
    await tester.tap(find.text('Режим разработчика'));
    await tester.pump();
    expect(session.enabled, isTrue);
    expect(opens, 0);
    expect(find.text('Версия схемы SQLite (user_version)'), findsNothing);
    await tester.tap(find.text('Обновить диагностику'));
    await tester.pumpAndSettle();
    expect(opens, 1);
    expect(find.text('Версия схемы SQLite (user_version)'), findsOneWidget);
    final notes = find.widgetWithText(ListTile, 'Заметки');
    expect(
        find.descendant(of: notes, matching: find.text('1')), findsOneWidget);
    expect(find.text('Private note never displayed'), findsNothing);
    expect(find.text('Нарушений внешних ключей: 0'), findsNothing);
    await tester.tap(find.text('Проверить внешние ключи'));
    await tester.pumpAndSettle();
    expect(opens, 2);
    expect(find.text('Нарушений внешних ключей: 0'), findsOneWidget);
    await tester.tap(find.text('Режим разработчика'));
    await tester.pump();
    expect(session.enabled, isFalse);
    expect(find.text('Версия схемы SQLite (user_version)'), findsNothing);
    expect(find.text('Нарушений внешних ключей: 0'), findsNothing);
    expect(opens, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(
        home: DeveloperDiagnosticsPage(
            session: DeveloperModeSession(), openDb: open)));
    expect(find.text('Диагностика выключена'), findsOneWidget);
    expect(opens, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'An unavailable database shows truthful generic error, no fake result',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: DeveloperDiagnosticsPage(
            session: DeveloperModeSession(),
            openDb: () async => throw StateError('Private fixture path'))));
    await tester.tap(find.text('Режим разработчика'));
    await tester.pump();
    await tester.tap(find.text('Обновить диагностику'));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось прочитать диагностику. Повтори загрузку.'),
        findsOneWidget);
    expect(find.text('Версия схемы SQLite (user_version)'), findsNothing);
    expect(find.text('Private fixture path'), findsNothing);
    await tester.tap(find.text('Проверить внешние ключи'));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось выполнить проверку внешних ключей.'),
        findsOneWidget);
    expect(find.textContaining('Нарушений внешних ключей:'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
