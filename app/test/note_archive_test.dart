import 'dart:io';
import 'dart:ui' as ui;
import 'package:app21/journal.dart';
import 'package:app21/note_archive.dart';
import 'package:app21/note_archive_page.dart';
import 'package:app21/note_extras_page.dart';
import 'package:app21/note_extras_store.dart';
import 'package:app21/note_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late Database db;
  final at = DateTime(2028, 6, 12, 14);
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-note-archive-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  test('Кириллический поиск, точные тег/категория и годы читаются без записи',
      () async {
    const first = '2024-12-31', second = '2026-03-15', third = '2028-05-01';
    await saveNote(db, first, 'ТЕХНИКА ПАМЯТИ', now: at);
    await saveNote(db, second, 'Другая запись памяти', now: at);
    await saveNote(db, third, 'Память', now: at);
    await addNoteLabel(db, first, 'tag', 'Учёба', at: at);
    await addNoteLabel(db, first, 'category', 'Работа', at: at);
    await addNoteLabel(db, second, 'tag', 'Учёба', at: at);
    await addNoteLabel(db, second, 'category', 'Личное', at: at);
    await addNoteLabel(db, third, 'tag', 'Другое', at: at);
    await addNoteLabel(db, third, 'category', 'Работа', at: at);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 2, 3),
        ui.Paint()..color = const ui.Color(0xff336699));
    final picture = recorder.endRecording(),
        rendered = await picture.toImage(2, 3);
    try {
      final data = (await rendered.toByteData(format: ui.ImageByteFormat.png))!;
      await importNoteMedia(db, first,
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          mime: 'image/png', durationMs: null, label: 'Фото записи', at: at);
    } finally {
      rendered.dispose();
      picture.dispose();
    }
    final tracked = [
      'notes',
      'note_metadata',
      'note_labels',
      'note_attachments',
      'media_assets'
    ];
    final before = {for (final table in tracked) table: await db.query(table)};
    final page = await readNoteArchivePage(
        db,
        NoteArchiveFilter(
            fromDay: first,
            throughDay: third,
            query: 'памяти',
            tag: '  УЧЁБА  ',
            category: 'РАБОТА'));
    expect(page.entries.map((n) => n.day), [first]);
    expect(page.entries.single.excerpt, 'ТЕХНИКА ПАМЯТИ');
    expect(page.entries.single.attachmentCount, 1);
    expect(page.entries.single.labels.map((l) => l.label),
        containsAll(['Учёба', 'Работа']));
    final tags = await readNoteArchivePage(
        db, NoteArchiveFilter(query: 'учё', kind: NoteArchiveLabelKind.tag));
    expect(tags.entries.map((n) => n.day), [second, first]);
    final years = await readNoteArchivePage(
        db, NoteArchiveFilter(fromDay: first, throughDay: second));
    expect(years.entries.map((n) => n.day), [second, first]);
    expect(await readArchivedNoteBody(db, '2030-01-01'), isNull);
    expect(
        (await readNoteArchivePage(
                db, NoteArchiveFilter(fromDay: '2030-01-01')))
            .entries,
        isEmpty);
    for (final table in tracked) {
      expect(await db.query(table), before[table], reason: 'read-only $table');
    }
  });

  test(
      'Курсор продолжает редкий поиск после пустой порции и не теряет совпадения',
      () async {
    await db.insert('notes', {'day': '2020-01-01', 'body': 'Редкая ТЕМА'});
    for (var i = 1; i <= 12; i++) {
      await db.insert('notes',
          {'day': dayKey(DateTime(2027, 1, i)), 'body': 'Обычная запись'});
    }
    final filter = NoteArchiveFilter(query: 'редкая тема');
    final empty = await readNoteArchivePage(db, filter, limit: 2);
    expect(empty.entries, isEmpty);
    expect(empty.nextDay, isNotNull);
    final found = await readNoteArchivePage(db, filter,
        beforeDay: empty.nextDay, limit: 2);
    expect(found.entries.single.day, '2020-01-01');
    expect(found.nextDay, isNull);

    for (var i = 1; i <= 5; i++) {
      await db.insert(
          'notes', {'day': dayKey(DateTime(2028, 2, i)), 'body': 'Совпадение'});
    }
    final f = NoteArchiveFilter(query: 'СОВПАДЕНИЕ');
    final p1 = await readNoteArchivePage(db, f, limit: 2);
    final p2 =
        await readNoteArchivePage(db, f, limit: 2, beforeDay: p1.nextDay);
    final p3 =
        await readNoteArchivePage(db, f, limit: 2, beforeDay: p2.nextDay);
    expect([...p1.entries, ...p2.entries, ...p3.entries].map((e) => e.day),
        ['2028-02-05', '2028-02-04', '2028-02-03', '2028-02-02', '2028-02-01']);
    // Remaining older nonmatching dates can legitimately need another scan.
    if (p3.nextDay != null) {
      final rest =
          await readNoteArchivePage(db, f, limit: 100, beforeDay: p3.nextDay);
      expect(rest.entries, isEmpty);
      expect(rest.nextDay, isNull);
    }
  });

  testWidgets(
      '375 px: поиск и явное открытие существующей записи, без создания заметок',
      (tester) async {
    await saveNote(db, '2025-03-15', 'МОЯ ЗАМЕТКА О ПАМЯТИ', now: at);
    await saveNote(db, '2027-01-01', 'Другая запись', now: at);
    await addNoteLabel(db, '2025-03-15', 'tag', 'Учёба', at: at);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Future<void> settle() => tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 10));
    await tester.pumpWidget(const MaterialApp(home: NoteArchivePage()));
    await settle();
    await tester.enterText(find.byType(TextField).first, 'памяти');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
    await tester.ensureVisible(find.text('Найти'));
    await tester.pump();
    await tester.tap(find.text('Найти'));
    await settle();
    final result = find.textContaining('МОЯ ЗАМЕТКА О ПАМЯТИ');
    expect(result, findsOneWidget);
    expect(find.textContaining('Другая запись'), findsNothing);
    await tester.ensureVisible(result);
    await tester.pump();
    await tester.tap(result);
    await settle();
    expect(find.byType(NoteExtrasPage), findsOneWidget);
    final rows = await tester.runAsync(() => db.query('notes'));
    expect(rows, hasLength(2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
