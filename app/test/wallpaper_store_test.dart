import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:app21/tab_motion.dart';
import 'package:app21/wallpaper_controller.dart';
import 'package:app21/wallpaper_image.dart';
import 'package:app21/wallpaper_import.dart';
import 'package:app21/wallpaper_settings_page.dart';
import 'package:app21/wallpaper_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

int _crc(List<int> data) {
  var crc = 0xffffffff;
  for (final byte in data) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

List<int> _u32(int value) => [
      (value >> 24) & 255,
      (value >> 16) & 255,
      (value >> 8) & 255,
      value & 255,
    ];
List<int> _chunk(String type, List<int> data) {
  final body = [...ascii.encode(type), ...data];
  return [..._u32(data.length), ...body, ..._u32(_crc(body))];
}

Uint8List _png({int marker = 10, int filter = 0}) => Uint8List.fromList([
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
      ..._chunk('IHDR', [..._u32(1), ..._u32(1), 8, 6, 0, 0, 0]),
      ..._chunk('IDAT', zlib.encode([filter, marker, 20, 30, 255])),
      ..._chunk('IEND', []),
    ]);

Uint8List _gif({int frames = 1, int delay = 2, int code = 0x44}) =>
    Uint8List.fromList([
      ...ascii.encode('GIF89a'),
      1,
      0,
      1,
      0,
      0x80,
      0,
      0,
      0,
      0,
      0,
      255,
      255,
      255,
      for (var i = 0; i < frames; i++) ...[
        0x21,
        0xf9,
        4,
        0,
        delay & 255,
        (delay >> 8) & 255,
        0,
        0,
        0x2c,
        0,
        0,
        0,
        0,
        1,
        0,
        1,
        0,
        0,
        2,
        2,
        code,
        1,
        0,
      ],
      0x3b,
    ]);

PreparedWallpaperImage _prepared(int marker) {
  final bytes = _png(marker: marker);
  return (
    bytes: bytes,
    mime: 'image/png',
    info: inspectWallpaperImage(bytes, 'image/png'),
    label: 'Обои $marker',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bounded image inspection validates PNG pixels and GIF frame data', () {
    final png = _png();
    expect(inspectWallpaperImage(png, 'image/png'),
        (width: 1, height: 1, frameCount: 1, durationMs: null));
    expect(() => inspectWallpaperImage(_png(filter: 5), 'image/png'),
        throwsFormatException);
    final corrupt = Uint8List.fromList(png);
    corrupt[30] ^= 1;
    expect(() => inspectWallpaperImage(corrupt, 'image/png'),
        throwsFormatException);
    expect(inspectWallpaperImage(_gif(), 'image/gif').frameCount, 1);
    expect(inspectWallpaperImage(_gif(frames: 2), 'image/gif').durationMs, 40);
    expect(() => inspectWallpaperImage(_gif(frames: 2, delay: 1), 'image/gif'),
        throwsFormatException);
    expect(() => inspectWallpaperImage(_gif(frames: 121), 'image/gif'),
        throwsFormatException);
    expect(() => inspectWallpaperImage(_gif(code: 0xff), 'image/gif'),
        throwsFormatException);
    final truncated = _gif();
    expect(
        () => inspectWallpaperImage(
            Uint8List.sublistView(truncated, 0, truncated.length - 1),
            'image/gif'),
        throwsFormatException);
  });

  test(
      'resolve wallpaper by scope, midnight, explicit dates, override, launch order',
      () {
    const choices = [
      WallpaperChoice(
          id: 1,
          scope: 'calendar',
          assetId: 'a',
          transform: defaultWallpaperTransform,
          order: 0),
      WallpaperChoice(
          id: 2,
          scope: 'calendar',
          assetId: 'b',
          transform: defaultWallpaperTransform,
          order: 1),
      WallpaperChoice(
          id: 3,
          scope: 'calendar',
          assetId: 'c',
          transform: defaultWallpaperTransform,
          order: 2),
    ];
    const rules = [
      WallpaperRule(
          scope: 'calendar',
          choice: 2,
          kind: 'time',
          startMinute: 1320,
          endMinute: 360),
      WallpaperRule(
          scope: 'calendar',
          choice: 3,
          kind: 'holiday',
          firstDay: '2027-01-01',
          lastDay: '2027-01-02'),
      WallpaperRule(scope: 'calendar', choice: 2, kind: 'open'),
      WallpaperRule(scope: 'calendar', choice: 3, kind: 'open'),
    ];
    WallpaperConfig config(String mode,
            {int? override, int? previous, bool enabled = true}) =>
        WallpaperConfig(
            choices: choices,
            settings: {
              'calendar': WallpaperSetting(
                  scope: 'calendar',
                  enabled: enabled,
                  mode: mode,
                  baseChoice: 1,
                  overrideChoice: override,
                  lastOpenChoice: previous)
            },
            rules: rules);
    expect(
        resolveWallpaper(config('time'), 'calendar', DateTime(2026, 12, 28, 22))
            ?.id,
        2);
    expect(
        resolveWallpaper(
                config('time'), 'calendar', DateTime(2026, 12, 29, 5, 59))
            ?.id,
        2);
    expect(
        resolveWallpaper(config('time'), 'calendar', DateTime(2026, 12, 29, 6))
            ?.id,
        1);
    expect(
        resolveWallpaper(
                config('holiday'), 'calendar', DateTime(2027, 1, 2, 23))
            ?.id,
        3);
    expect(
        resolveWallpaper(config('holiday'), 'calendar', DateTime(2027, 1, 3))
            ?.id,
        1);
    expect(
        resolveWallpaper(config('time', override: 3), 'calendar',
                DateTime(2026, 12, 29, 6))
            ?.id,
        3);
    expect(
        resolveWallpaper(config('time', enabled: false), 'calendar',
            DateTime(2026, 12, 29, 6)),
        isNull);
    expect(
        resolveWallpaper(config('time'), 'profile', DateTime(2026, 12, 29, 6)),
        isNull);
    expect(
        nextOpenChoice(config('open', previous: 2), 'calendar', Random(1)), 3);
    expect(
        nextOpenChoice(config('open', previous: 3), 'calendar', Random(1)), 2);
    expect(
        nextWallpaperBoundary(
            config('time'), 'calendar', DateTime(2026, 12, 28, 23)),
        DateTime(2026, 12, 29, 6));
  });

  group('real wallpaper storage', () {
    late Database db;
    late Directory dir;
    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      dir = await Directory.systemTemp.createTemp('app21-wallpaper-');
      await databaseFactory.setDatabasesPath(dir.path);
      db = await openJournal();
    });
    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    test(
        'transactional choices, dedupe, order, rule overlap rollback, safe removal',
        () async {
      final one = await addImportedWallpaper(db, 'calendar', _prepared(10));
      final two = await addImportedWallpaper(db, 'calendar', _prepared(20));
      final mirror = await addImportedWallpaper(db, 'profile', _prepared(10));
      expect(await readMediaAssets(db, kind: 'image'), hasLength(2));
      await updateWallpaperSetting(db, 'calendar', {
        'enabled': 1,
        'base_choice_id': one,
        'mode': 'time',
      });
      await saveWallpaperRule(
          db,
          WallpaperRule(
              scope: 'calendar',
              choice: two,
              kind: 'time',
              startMinute: 1320,
              endMinute: 360));
      await expectLater(
          saveWallpaperRule(
              db,
              WallpaperRule(
                  scope: 'calendar',
                  choice: one,
                  kind: 'time',
                  startMinute: 300,
                  endMinute: 400)),
          throwsFormatException);
      var config = await readWallpaperConfig(db);
      expect(config.rules, hasLength(1));
      expect(config.setting('profile').enabled, isFalse);
      expect(
          resolveWallpaper(config, 'calendar', DateTime(2026, 12, 28, 23))?.id,
          two);
      await updateWallpaperSetting(db, 'calendar', {'override_choice_id': one});
      await reorderWallpapers(db, 'calendar', [two, one]);
      await updateVisualPreferences(
          db, {'animate_transitions': 1, 'motion_saving': 1});
      await db.close();
      db = await openJournal();
      config = await readWallpaperConfig(db);
      expect(config.forScope('calendar').map((c) => c.id), [two, one]);
      expect(config.preferences.motionSaving, isTrue);
      expect(
          resolveWallpaper(config, 'calendar', DateTime(2026, 12, 28, 23))?.id,
          one);
      await removeWallpaperChoice(db, config.byId('calendar', one)!);
      config = await readWallpaperConfig(db);
      expect(config.setting('calendar').baseChoice, isNull);
      expect(config.setting('calendar').overrideChoice, isNull);
      expect(config.byId('profile', mirror), isNotNull);
      expect(await readMediaAssets(db, kind: 'image'), hasLength(2));
      expect(
          resolveWallpaper(config, 'calendar', DateTime(2026, 12, 28, 23))?.id,
          two);
      expect(await db.query('reward_ledger'), isEmpty);
    });

    test(
        'one rotation on start, no rotation on tab switching and manual override',
        () async {
      final one = await addImportedWallpaper(db, 'calendar', _prepared(10));
      final two = await addImportedWallpaper(db, 'calendar', _prepared(20));
      await saveWallpaperRule(
          db, WallpaperRule(scope: 'calendar', choice: one, kind: 'open'));
      await saveWallpaperRule(
          db, WallpaperRule(scope: 'calendar', choice: two, kind: 'open'));
      await updateWallpaperSetting(
          db, 'calendar', {'enabled': 1, 'mode': 'open'});
      final coordinator =
          WallpaperCoordinator(open: () async => db, random: Random(1));
      addTearDown(coordinator.dispose);
      await coordinator.start('calendar');
      expect(coordinator.choice?.id, one);
      expect(coordinator.bytes, isNotNull);
      await coordinator.selectTab('profile');
      expect(coordinator.choice, isNull);
      await coordinator.selectTab('calendar');
      expect(coordinator.choice?.id, one);
      await updateWallpaperSetting(db, 'calendar', {'override_choice_id': two});
      await coordinator.refreshSettings();
      expect(coordinator.choice?.id, two);
      coordinator.setForeground(false);
      expect(coordinator.bytes, isNull);
      expect((await readWallpaperConfig(db)).setting('calendar').lastOpenChoice,
          one);
    });

    testWidgets(
        '375px settings import preview cancel, then explicit choice and enable',
        (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = WallpaperCoordinator(open: () async => db);
      addTearDown(controller.dispose);
      await tester.runAsync(() => controller.start('calendar'));
      await tester.pumpWidget(MaterialApp(
          home: WallpaperSettingsPage(
        controller: controller,
        open: () async => db,
        pickImage: () async => _prepared(10),
      )));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pumpAndSettle();
      final importButton = find.byKey(const ValueKey('import-wallpaper'));
      expect(importButton, findsOneWidget);
      await tester.ensureVisible(importButton);
      await tester.tap(importButton);
      await tester.pumpAndSettle();
      expect(find.text('Предпросмотр'), findsOneWidget);
      await tester.tap(find.text('Отмена').last);
      await tester.pumpAndSettle();
      expect(await db.query('wallpaper_choices'), isEmpty);
      await tester.ensureVisible(importButton);
      await tester.pumpAndSettle();
      expect(importButton.hitTestable(), findsOneWidget);
      await tester.tap(importButton);
      await tester.pumpAndSettle();
      final save = find.text('Сохранить положение');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      final rows = await db.query('wallpaper_choices');
      expect(rows, hasLength(1));
      final id = rows.single['id'];
      expect(
          (await readWallpaperConfig(db)).setting('calendar').enabled, isFalse);
      final ordinary = find.byKey(const ValueKey('calendar/base_choice_id/0'));
      await tester.scrollUntilVisible(ordinary, 260,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(ordinary);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Обои 10').last.hitTestable());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pumpAndSettle();
      expect(
          (await readWallpaperConfig(db)).setting('calendar').baseChoice, id);
      final enabled =
          find.widgetWithText(SwitchListTile, 'Использовать обои этой вкладки');
      await tester.scrollUntilVisible(enabled, -260,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(enabled);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pumpAndSettle();
      expect(
          (await readWallpaperConfig(db)).setting('calendar').enabled, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('opt-in horizontal motion respects lock and bounds',
      (tester) async {
    final selected = <int>[];
    Future<void> shell({required int index, required bool locked}) =>
        tester.pumpWidget(MaterialApp(
            home: TabMotion(
          index: index,
          count: 5,
          onSelect: selected.add,
          swipeEnabled: true,
          transitionEnabled: false,
          locked: locked,
          child: const Center(child: Text('Содержимое')),
        )));
    await shell(index: 2, locked: true);
    await tester.drag(find.text('Содержимое'), const Offset(-200, 0));
    expect(selected, isEmpty);
    await shell(index: 2, locked: false);
    await tester.drag(find.text('Содержимое'), const Offset(-200, 0));
    expect(selected, [3]);
    await shell(index: 0, locked: false);
    await tester.drag(find.text('Содержимое'), const Offset(200, 0));
    expect(selected, [3]);
  });
}
