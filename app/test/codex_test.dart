import 'dart:io';
import 'dart:ui' as ui;
import 'package:app21/character_cycle_service.dart';
import 'package:app21/codex_page.dart';
import 'package:app21/daily_event_service.dart';
import 'package:app21/collection.dart' show collectionItems;
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:app21/real_items.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late Database db;
  final at = DateTime(2028, 6, 12, 14), day = '2028-06-12';
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-codex-readonly-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  Future<MediaAssetInfo> image(ui.Color color, String label) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
        const ui.Rect.fromLTWH(0, 0, 2, 3), ui.Paint()..color = color);
    final picture = recorder.endRecording(),
        rendered = await picture.toImage(2, 3);
    try {
      final data = (await rendered.toByteData(format: ui.ImageByteFormat.png))!;
      final bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      return await db.transaction((tx) => saveMediaAssetIn(tx, bytes,
          mime: 'image/png', durationMs: null, label: label, at: at));
    } finally {
      rendered.dispose();
      picture.dispose();
    }
  }

  test('Кодекс читает только действующие сохранённые факты и назначенные обои',
      () async {
    final initial = await readCharacterState(at: at);
    final cycle = await startNewCharacter(
        expectedCycleId: initial.expectedCycleId,
        previewToken: initial.previewToken,
        baselines: {
          for (final t in initial.baselineChoices) t.tagId: t.priorBaseline
        },
        at: at);
    final earned = collectionItems.keys.first,
        revoked = collectionItems.keys.elementAt(1);
    Future<void> ledger(String key, int delta, String asset, String reason,
        {bool purchase = false}) async {
      await db.insert('reward_ledger', {
        'cycle_id': cycle,
        'grant_key': key,
        'source_id': null,
        'effective_day': day,
        'recorded_at': at.millisecondsSinceEpoch,
        'asset': asset,
        'target_tag_id': null,
        'delta': delta,
        'entry_type': purchase ? 'purchase' : 'award',
        'reason': reason
      });
    }

    await ledger('achievement/$earned', 1, 'isotret', earned);
    await ledger('achievement/$revoked', 1, 'isotret', revoked);
    await ledger('achievement/$revoked', -1, 'isotret', revoked);
    await ledger('weekly/test', 1, 'isotret', 'Не трофей');
    await db.insert('cycle_purchases', {
      'cycle_id': cycle,
      'item': 'fixture-receipt',
      'day': day,
      'price': 1500,
      'purchased_at': at.millisecondsSinceEpoch
    });
    await ledger('purchase/$cycle/fixture-receipt', -1500, 'peseta',
        'Название из сохранённого чека',
        purchase: true);
    await db.insert('cycle_room',
        {'cycle_id': cycle, 'slot': 1, 'item': 'fixture-receipt'});
    final wallpaper =
        await image(const ui.Color(0xff336699), 'Мои назначенные обои');
    final object = await image(const ui.Color(0xff995522), 'Частное фото вещи');
    await db.insert('wallpaper_choices',
        {'scope_key': 'calendar', 'asset_id': wallpaper.id});
    await db.insert('wallpaper_choices',
        {'scope_key': 'profile', 'asset_id': wallpaper.id});
    await saveRealItem(db,
        title: 'Блокнот', description: '', imageAssetId: object.id, at: at);
    final tracked = [
      'reward_ledger',
      'cycle_purchases',
      'cycle_room',
      'character_cycles',
      'wallpaper_choices',
      'wallpaper_settings',
      'media_assets',
      'real_items'
    ];
    final before = {for (final table in tracked) table: await db.query(table)};
    final result = await readCodexData(db);
    expect(result.cycleId, cycle);
    expect(result.achievements, {earned: day});
    expect(
        result.items.map((item) => item.title),
        unorderedEquals(
            [collectionItems[earned]!.$1, 'Название из сохранённого чека']));
    expect(
        result.items.singleWhere((item) => item.key == 'fixture-receipt').price,
        1500);
    expect(
        result.items
            .singleWhere((item) => item.key == 'fixture-receipt')
            .rarity,
        isNull);
    expect(result.room.single.knownTitle, 'Название из сохранённого чека');
    expect(result.wallpapers.map((asset) => asset.id), [wallpaper.id]);
    expect(result.wallpapers.single.label, 'Мои назначенные обои');
    for (final table in tracked) {
      expect(await db.query(table), before[table], reason: 'read-only $table');
    }
  });

  testWidgets(
      '375 px: каталог, рамки и события честно отмечены, без выдачи персонажа',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
        home: CodexPage(
            approvedEventLabels: dailyEventDefinitions.values
                .map((event) => event.title)
                .toList(growable: false))));
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
    expect(find.text('Отонаши Аяна · не получена · условие открытия не задано'),
        findsOneWidget);
    expect(find.text('Новый персонаж ещё не создан'), findsOneWidget);
    expect(find.text('Варианты обоев не назначены'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Рамки'), 160,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Ассортимент и условия открытия не заданы'), findsWidgets);
    for (final event in dailyEventDefinitions.values) {
      await tester.scrollUntilVisible(find.text(event.title), 150,
          scrollable: find.byType(Scrollable).first);
      expect(find.text(event.title), findsOneWidget);
    }
    expect(find.text('Награды и коллекционные предметы событий не заданы'),
        findsOneWidget);
    expect(find.text('Сценарии пока не подключены к кодексу'), findsNothing);
    expect(
        (await tester.runAsync(() => db.query('daily_event_rolls')))!, isEmpty);
    expect(find.text('Получить'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
