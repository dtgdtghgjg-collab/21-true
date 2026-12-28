import 'dart:io';
import 'dart:ui' as ui;
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:app21/real_items.dart';
import 'package:app21/real_items_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final at = DateTime(2028, 8, 4, 13),
      d1 = '2028-08-01',
      d2 = '2028-08-02',
      d3 = '2028-08-03';
  late Directory folder;
  late Database db;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-real-items-test-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });
  test('Вещь, даты, календарная связь и архив сохраняют остальные записи',
      () async {
    final id = await saveRealItem(db,
        title: '  Рюкзак  ', description: '  Мой  ', at: at);
    final created = (await readRealItemIn(db, id))!;
    expect(created.title, 'Рюкзак');
    expect(created.description, 'Мой');
    expect(created.createdAt, at.millisecondsSinceEpoch);
    await expectLater(saveRealItem(db, title: '   ', description: ''),
        throwsA(isA<RealItemProblem>()));
    await expectLater(
        saveRealItem(db,
            title: 'Без фото', description: '', imageAssetId: 'missing'),
        throwsA(isA<RealItemProblem>()));
    final event = await db.insert(
        'calendar_events', {'day': d2, 'kind': 'personal', 'title': 'Поездка'});
    final unrelated = await db.insert('calendar_events',
        {'day': d1, 'kind': 'personal', 'title': 'Другое событие'});
    await db.insert('notes', {'day': d1, 'body': 'Не менять'});
    await expectLater(
        saveRealItemUse(db,
            itemId: id,
            startDay: '2028-02-30',
            endDay: null,
            eventId: null,
            details: ''),
        throwsA(isA<RealItemProblem>()));
    await expectLater(
        saveRealItemUse(db,
            itemId: id, startDay: d3, endDay: d1, eventId: null, details: ''),
        throwsA(isA<RealItemProblem>()));
    await expectLater(
        saveRealItemUse(db,
            itemId: id, startDay: d3, endDay: d3, eventId: event, details: ''),
        throwsA(isA<RealItemProblem>()));
    final useId = await saveRealItemUse(db,
        itemId: id,
        startDay: d1,
        endDay: d3,
        eventId: event,
        details: 'Взял в поездку',
        at: at);
    expect((await readRealItemUsesOnDay(db, d1)).items.single.id, useId);
    expect((await readRealItemUsesOnDay(db, d3)).items.single.id, useId);
    expect((await readRealItemUsesOnDay(db, '2028-08-04')).items, isEmpty);
    var use = (await readRealItemUses(db, id)).items.single;
    expect(use.eventTitle, 'Поездка');
    await db.update('calendar_events', {'day': '2028-08-10'},
        where: 'id=?', whereArgs: [event]);
    use = (await readRealItemUses(db, id)).items.single;
    expect(use.eventOutsideInterval, isTrue);
    final edited = at.add(const Duration(seconds: 1));
    await saveRealItemUse(db,
        id: use.id,
        expectedUpdatedAt: use.updatedAt,
        itemId: id,
        startDay: d1,
        endDay: d3,
        eventId: event,
        details: 'Исправил заметку',
        at: edited);
    await db.delete('calendar_events', where: 'id=?', whereArgs: [event]);
    use = (await readRealItemUses(db, id)).items.single;
    expect(use.eventId, isNull);
    expect(use.startDay, d1);
    expect(use.endDay, d3);
    expect(use.details, 'Исправил заметку');
    await archiveRealItem(db, id,
        archive: true, expectedUpdatedAt: created.updatedAt, at: edited);
    final archived = (await readRealItemIn(db, id))!;
    expect(archived.archived, isTrue);
    expect((await readRealItems(db, archived: false)).items, isEmpty);
    expect((await readRealItems(db, archived: true)).items.single.id, id);
    expect((await readRealItemUsesOnDay(db, d2)).items.single.id, useId);
    await expectLater(
        saveRealItemUse(db,
            itemId: id, startDay: d3, endDay: null, eventId: null, details: ''),
        throwsA(isA<RealItemProblem>()));
    await expectLater(
        deleteArchivedRealItem(db, id,
            expectedUseCount: 0, expectedUpdatedAt: archived.updatedAt),
        throwsA(isA<RealItemProblem>()));
    await archiveRealItem(db, id,
        archive: false,
        expectedUpdatedAt: archived.updatedAt,
        at: edited.add(const Duration(seconds: 1)));
    final restored = (await readRealItemIn(db, id))!;
    expect(restored.archived, isFalse);
    await archiveRealItem(db, id,
        archive: true,
        expectedUpdatedAt: restored.updatedAt,
        at: edited.add(const Duration(seconds: 2)));
    final latest = (await readRealItemIn(db, id))!;
    await deleteArchivedRealItem(db, id,
        expectedUseCount: 1, expectedUpdatedAt: latest.updatedAt);
    expect(await readRealItemIn(db, id), isNull);
    expect(await db.query('real_item_uses'), isEmpty);
    expect((await db.query('calendar_events')).single['id'], unrelated);
    expect((await db.query('notes')).single['body'], 'Не менять');
  });
  test(
      'Фото и вещь сохраняются атомарно; отказ бюджета не оставляет лишних файлов',
      () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff123456), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(4, 3);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      Future<String> attach(DatabaseExecutor tx) async =>
          (await saveMediaAssetIn(tx, bytes,
                  mime: 'image/png', durationMs: null, label: 'Фото вещи'))
              .id;
      await expectLater(
          saveRealItem(db,
              title: 'Не сохранять',
              description: '',
              attachImage: attach,
              checkBudget: (_) async => throw const RealItemProblem('Лимит')),
          throwsA(isA<RealItemProblem>()));
      expect(await db.query('real_items'), isEmpty);
      expect(await readMediaAssets(db, kind: 'image'), isEmpty);
      final id = await saveRealItem(db,
          title: 'Вещь', description: '', attachImage: attach, at: at);
      final item = (await readRealItemIn(db, id))!;
      final assets = await readMediaAssets(db, kind: 'image');
      expect(assets.single.id, item.imageAssetId);
      expect(await readMediaAssetBytes(db, assets.single.id), bytes);
      await archiveRealItem(db, id,
          archive: true,
          expectedUpdatedAt: item.updatedAt,
          at: at.add(const Duration(seconds: 1)));
      final archived = (await readRealItemIn(db, id))!;
      await deleteArchivedRealItem(db, id,
          expectedUseCount: 0, expectedUpdatedAt: archived.updatedAt);
      expect((await readMediaAssets(db, kind: 'image')).single.id,
          assets.single.id);
    } finally {
      image.dispose();
      picture.dispose();
    }
  });
  testWidgets('375 px: создание, явное открытие и сохранение использования',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var opened = 0;
    Future<void> settle() => tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 10));
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await settle();
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target.hitTestable());
      await settle();
    }

    await tester.pumpWidget(MaterialApp(
        home: RealItemsPage(
            initialDay: DateTime(2028, 8, 2),
            prepareImage: null,
            onItemOpened: () => opened++)));
    await settle();
    await tap(find.text('Добавить вещь'));
    await tester.enterText(
        find.widgetWithText(TextField, 'Название'), 'Мой блокнот');
    await tester.enterText(
        find.widgetWithText(TextField, 'Описание (необязательно)'),
        'Для поездок');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
    await tap(find.text('Сохранить вещь'));
    expect(opened, 0);
    await tap(find.text('Мой блокнот'));
    expect(opened, 1);
    await tap(find.text('Указать период использования'));
    await tester.enterText(
        find.widgetWithText(
            TextField, 'Заметка об использовании (необязательно)'),
        'Новая запись');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
    await tap(find.text('Сохранить использование'));
    expect(find.text('Новая запись'), findsOneWidget);
    final rows = await tester.runAsync(() => db.query('real_item_uses'));
    expect(rows!.single['start_day'], d2);
    expect(rows.single['end_day'], isNull);
    expect(opened, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
