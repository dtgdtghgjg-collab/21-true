import 'dart:io';
import 'package:app21/journal.dart';
import 'package:app21/real_items.dart';
import 'package:app21/real_item_note_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory folder;
  late Database db;
  final at = DateTime(2028, 8, 4, 13),
      d1 = '2028-08-01',
      d2 = '2028-08-02',
      d3 = '2028-08-03';
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder =
        await Directory.systemTemp.createTemp('app21-real-item-note-test-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
    await db.insert('notes', {'day': d1, 'body': 'Настоящая заметка'});
    await db.insert('notes', {'day': d2, 'body': ''});
    await db.insert('notes', {'day': d3, 'body': 'За периодом'});
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  test(
      'Связи только с существующими заметками, inclusive период и атомарное изменение',
      () async {
    final item =
        await saveRealItem(db, title: 'Блокнот', description: '', at: at);
    final choices = await readRealItemNoteChoices(db, d1, d2);
    expect(choices.notes.map((n) => n.day).toList(), [d2, d1]);
    expect(choices.notes.first.empty, isTrue);
    expect(
        (await readRealItemNoteChoices(db, d1, null)).notes.map((n) => n.day),
        [d3, d2, d1]);
    await expectLater(
        saveRealItemUse(db,
            itemId: item,
            startDay: d1,
            endDay: d2,
            eventId: null,
            details: '',
            noteDays: {d3},
            at: at),
        throwsA(isA<RealItemProblem>()));
    await expectLater(
        saveRealItemUse(db,
            itemId: item,
            startDay: d1,
            endDay: '2028-08-04',
            eventId: null,
            details: '',
            noteDays: {'2028-08-04'},
            at: at),
        throwsA(isA<RealItemProblem>()));
    expect(await db.query('real_item_uses'), isEmpty);

    final use = await saveRealItemUse(db,
        itemId: item,
        startDay: d1,
        endDay: d2,
        eventId: null,
        details: '',
        noteDays: {d1, d2},
        at: at);
    final original = (await readRealItemUses(db, item)).items.single;
    expect(original.noteCount, 2);
    expect(await readRealItemNoteDays(db, use), {d1, d2});
    expect(await readRealItemNoteBody(db, use, d1), 'Настоящая заметка');
    expect(await readRealItemNoteBody(db, use, d2), '');
    expect(await readRealItemNoteBody(db, use, d3), isNull);
    expect((await readLinkedRealItemNotes(db, use)).notes.map((n) => n.day),
        [d2, d1]);
    await expectLater(
        saveRealItemUse(db,
            id: use,
            expectedUpdatedAt: original.updatedAt,
            itemId: item,
            startDay: d1,
            endDay: d1,
            eventId: null,
            details: '',
            at: at.add(const Duration(seconds: 1))),
        throwsA(isA<RealItemProblem>()));
    expect((await readRealItemUses(db, item)).items.single.endDay, d2);
    expect(await readRealItemNoteDays(db, use), {d1, d2});

    final editedAt = at.add(const Duration(seconds: 2));
    await saveRealItemUse(db,
        id: use,
        expectedUpdatedAt: original.updatedAt,
        itemId: item,
        startDay: d1,
        endDay: d1,
        eventId: null,
        details: '',
        noteDays: {d1},
        at: editedAt);
    final shortened = (await readRealItemUses(db, item)).items.single;
    expect(shortened.endDay, d1);
    expect(shortened.noteCount, 1);
    expect(await readRealItemNoteDays(db, use), {d1});
    final later = editedAt.add(const Duration(seconds: 1));
    await saveRealItemUse(db,
        id: use,
        expectedUpdatedAt: shortened.updatedAt,
        itemId: item,
        startDay: d1,
        endDay: d1,
        eventId: null,
        details: '',
        noteDays: {},
        at: later);
    final unlinked = (await readRealItemUses(db, item)).items.single;
    expect(unlinked.noteCount, 0);
    expect(unlinked.updatedAt, later.millisecondsSinceEpoch);
    await saveRealItemUse(db,
        id: use,
        expectedUpdatedAt: unlinked.updatedAt,
        itemId: item,
        startDay: d1,
        endDay: d1,
        eventId: null,
        details: '',
        noteDays: {d1},
        at: later.add(const Duration(seconds: 1)));
    await db.delete('notes', where: 'day=?', whereArgs: [d1]);
    expect(await readRealItemNoteDays(db, use), isEmpty);
    expect((await readRealItemUses(db, item)).items.single.id, use);
    expect(await db.query('notes'), hasLength(2));
    expect(
        (await db.query('notes', where: 'day=?', whereArgs: [d2]))
            .single['body'],
        '');
  });

  testWidgets(
      '375 px: пользователь выбирает дату существующей заметки, черновик не создаёт строк',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Set<String>? selected;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      selected = await Navigator.push<Set<String>>(
                          c,
                          MaterialPageRoute(
                              builder: (_) => RealItemNoteLinksPicker(
                                  startDay: d1, endDay: d2, selected: {})));
                    },
                    child: const Text('Выбрать'))))));
    await tester.tap(find.text('Выбрать'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Пустая сохранённая заметка'));
    await tester.pumpAndSettle();
    expect(find.text('Применить связи (1)'), findsOneWidget);
    await tester.tap(find.text('Применить связи (1)'));
    await tester.pumpAndSettle();
    expect(selected, {d2});
    final links =
        await tester.runAsync(() => db.query('real_item_use_note_links'));
    expect(links, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
