import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/calendar_month.dart';
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:app21/note_extras_page.dart';
import 'package:app21/note_extras_store.dart';
import 'package:app21/note_storage.dart';
import 'package:app21/wallpaper_image.dart';
import 'package:app21/wallpaper_import.dart';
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

Uint8List _png(int marker) => Uint8List.fromList([
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
      ..._chunk('IHDR', [..._u32(1), ..._u32(1), 8, 6, 0, 0, 0]),
      ..._chunk('IDAT', zlib.encode([0, marker, 20, 30, 255])),
      ..._chunk('IEND', []),
    ]);

// Silent, nonmusical PCM fixture only; no protected source audio.
Uint8List _silentWav() {
  final out = Uint8List(204), data = ByteData.sublistView(out);
  void text(int offset, String value) =>
      out.setRange(offset, offset + 4, ascii.encode(value));
  text(0, 'RIFF');
  data.setUint32(4, 196, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 8000, Endian.little);
  data.setUint32(28, 16000, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, 160, Endian.little);
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory dir;
  const day = '2026-12-28';
  const other = '2026-12-29';
  final first = DateTime.utc(2027, 1, 2, 10);
  final second = first.add(const Duration(hours: 1));
  final third = second.add(const Duration(hours: 1));

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('app21-note-extras-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<Map<String, Object?>> metadata(String date) async =>
      (await db.query('note_metadata', where: 'day=?', whereArgs: [date]))
          .single;
  Future<int> count(String table) async =>
      (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).single['n']
          as int;

  test(
      'browse does not create, label creates real blank note, canonical duplicates and no-op',
      () async {
    expect((await readNoteExtras(db, day)).noteExists, isFalse);
    expect(await count('notes'), 0);
    expect(await count('note_metadata'), 0);
    expect((await readCalendarMonthMarkers(db, DateTime(2026, 12))).notes,
        isEmpty);
    expect(await addNoteLabel(db, day, 'tag', '  Моя   тема  ', at: first),
        isTrue);
    var snapshot = await readNoteExtras(db, day);
    expect(snapshot.noteExists, isTrue);
    expect(snapshot.body, '');
    expect(snapshot.labels.single.label, 'Моя тема');
    expect(snapshot.labels.single.canonicalLabel, 'моя тема');
    expect(
        (await readCalendarMonthMarkers(db, DateTime(2026, 12))).notes, {day});
    expect((await metadata(day))['created_at'], first.millisecondsSinceEpoch);
    expect((await metadata(day))['updated_at'], first.millisecondsSinceEpoch);
    expect(await addNoteLabel(db, day, 'tag', 'МОЯ ТЕМА', at: second), isFalse);
    expect(
        await removeNoteLabel(db, day, 'tag', 'другое', at: second), isFalse);
    expect((await metadata(day))['updated_at'], first.millisecondsSinceEpoch);
    expect(await addNoteLabel(db, day, 'category', 'Моя тема', at: second),
        isTrue);
    snapshot = await readNoteExtras(db, day);
    expect(snapshot.labels.map((l) => l.kind).toSet(), {'tag', 'category'});
    expect((await metadata(day))['created_at'], first.millisecondsSinceEpoch);
    expect((await metadata(day))['updated_at'], second.millisecondsSinceEpoch);
    await saveNote(db, day, 'Текст остаётся', now: third);
    expect(
        await removeNoteLabel(db, day, 'tag', 'моя тема', at: third), isTrue);
    expect((await readNoteExtras(db, day)).body, 'Текст остаётся');
    expect((await metadata(day))['created_at'], first.millisecondsSinceEpoch);
    expect((await metadata(day))['updated_at'], third.millisecondsSinceEpoch);
    expect((await readNoteExtras(db, day)).labels.single.kind, 'category');
    expect(await count('reward_ledger'), 0);
  });

  test(
      'new/imported and legacy note dates share asset; detach does not delete media or body',
      () async {
    await db.insert('notes', {'day': day, 'body': 'Старая запись'});
    await db.insert(
        'note_metadata', {'day': day, 'created_at': null, 'updated_at': null});
    final bytes = _png(33);
    expect(
        await importNoteMedia(db, day, bytes,
            mime: 'image/png', durationMs: null, label: 'Снимок', at: first),
        isTrue);
    final old = await readNoteExtras(db, day);
    expect(old.body, 'Старая запись');
    final asset = old.attachments.single.asset;
    expect(asset.kind, 'image');
    expect((await metadata(day))['created_at'], isNull);
    expect((await metadata(day))['updated_at'], first.millisecondsSinceEpoch);
    expect(
        await importNoteMedia(db, day, bytes,
            mime: 'image/png', durationMs: null, label: 'Повтор', at: second),
        isFalse);
    expect((await metadata(day))['updated_at'], first.millisecondsSinceEpoch);
    expect(
        await attachExistingNoteMedia(db, other, asset.id, at: second), isTrue);
    expect(
        (await metadata(other))['created_at'], second.millisecondsSinceEpoch);
    expect((await readNoteExtras(db, other)).attachments.single.asset.id,
        asset.id);
    expect((await readCalendarMonthMarkers(db, DateTime(2026, 12))).notes,
        {day, other});
    expect(await readMediaAssets(db), hasLength(1));
    expect(await readMediaAssetBytes(db, asset.id), bytes);
    await expectLater(db.transaction((tx) => deleteMediaAssetIn(tx, asset.id)),
        throwsFormatException);
    expect(await removeNoteAttachment(db, day, asset.id, at: third), isTrue);
    expect(await removeNoteAttachment(db, day, asset.id, at: third), isFalse);
    expect((await readNoteExtras(db, day)).body, 'Старая запись');
    expect((await readNoteExtras(db, other)).attachments, hasLength(1));
    expect(await readMediaAssets(db), hasLength(1));
    expect((await metadata(day))['created_at'], isNull);
    expect((await metadata(day))['updated_at'], third.millisecondsSinceEpoch);
    await db.close();
    db = await openJournal();
    expect((await readNoteExtras(db, other)).attachments.single.asset.id,
        asset.id);
    expect((await readNoteExtras(db, day)).attachments, isEmpty);
    await addNoteLabel(db, other, 'tag', 'пометка', at: third);
    await db.delete('notes', where: 'day=?', whereArgs: [other]);
    expect((await readNoteExtras(db, other)).noteExists, isFalse);
    expect((await readNoteExtras(db, other)).labels, isEmpty);
    expect((await readNoteExtras(db, other)).attachments, isEmpty);
    expect(await readMediaAssets(db), hasLength(1));
  });

  test(
      'audio attaches atomically; failed media or failed link leaves no false note or asset',
      () async {
    await expectLater(
        importNoteMedia(db, day, Uint8List.fromList([1, 2, 3]),
            mime: 'image/png', durationMs: null, at: first),
        throwsFormatException);
    expect(await count('notes'), 0);
    expect(await count('note_metadata'), 0);
    expect(await count('media_assets'), 0);
    await db.execute("""
CREATE TRIGGER test_fail_note_link BEFORE INSERT ON note_attachments
WHEN NEW.note_day='$day' BEGIN SELECT RAISE(ABORT,'test rollback'); END
""");
    await expectLater(
        importNoteMedia(db, day, _png(88),
            mime: 'image/png', durationMs: null, at: first),
        throwsA(isA<DatabaseException>()));
    expect(await count('notes'), 0);
    expect(await count('note_metadata'), 0);
    expect(await count('media_assets'), 0);
    await db.execute('DROP TRIGGER test_fail_note_link');
    final wave = _silentWav();
    expect(
        await importNoteMedia(db, day, wave,
            mime: 'audio/wav', durationMs: 10, label: 'Мой звук', at: first),
        isTrue);
    var snapshot = await readNoteExtras(db, day);
    expect(snapshot.attachments.single.asset.kind, 'audio');
    expect(snapshot.attachments.single.asset.durationMs, 10);
    expect(
        (await readCalendarMonthMarkers(db, DateTime(2026, 12))).notes, {day});
    final id = snapshot.attachments.single.asset.id;
    await removeNoteAttachment(db, day, id, at: second);
    snapshot = await readNoteExtras(db, day);
    expect(snapshot.noteExists, isTrue);
    expect(snapshot.body, '');
    expect(snapshot.attachments, isEmpty);
    expect((await readCalendarMonthMarkers(db, DateTime(2026, 12))).notes,
        isEmpty);
    expect(await readMediaAssets(db), hasLength(1));
    expect((await metadata(day))['updated_at'], second.millisecondsSinceEpoch);
    expect(await count('reward_ledger'), 0);
  });

  testWidgets(
      '375px explicit browse/cancel, label, import, detach, no body overwrite',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var changed = 0;
    var cancel = true;
    final bytes = _png(43);
    final PreparedWallpaperImage prepared = (
      bytes: bytes,
      mime: 'image/png',
      info: inspectWallpaperImage(bytes, 'image/png'),
      label: 'Фото заметки',
    );
    await tester.pumpWidget(MaterialApp(
        home: NoteExtrasPage(
      day: DateTime(2026, 12, 28),
      open: () async => db,
      pickImage: () async => cancel ? null : prepared,
      onChanged: () => changed++,
    )));
    // No isolate DB fixture; flush asynchronous queries while bounded.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Заметки пока нет. Она появится только после явного добавления.'),
        findsOneWidget);
    expect(await tester.runAsync(() => count('notes')), 0);
    final addImage = find.byKey(const ValueKey('note-add-image'));
    await tester.ensureVisible(addImage);
    await tester.tap(addImage);
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => count('notes')), 0);
    expect(changed, 0);
    final addLabel = find.byKey(const ValueKey('note-add-label'));
    await tester.ensureVisible(addLabel);
    await tester.tap(addLabel);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('note-label-text')), 'План');
    await tester.tap(find.widgetWithText(FilledButton, 'Добавить'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(
        (await tester.runAsync(() => readNoteExtras(db, day)))!
            .labels
            .single
            .label,
        'План');
    expect(changed, 1);
    cancel = false;
    await tester.ensureVisible(addImage);
    await tester.tap(addImage);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect((await tester.runAsync(() => readNoteExtras(db, day)))!.attachments,
        hasLength(1));
    expect(changed, 2);
    final remove = find.byTooltip('Убрать вложение');
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Удалить'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    final snapshot = (await tester.runAsync(() => readNoteExtras(db, day)))!;
    expect(snapshot.body, '');
    expect(snapshot.attachments, isEmpty);
    expect(snapshot.labels.single.label, 'План');
    expect(changed, 3);
    expect(await tester.runAsync(() => count('media_assets')), 1);
    expect(tester.takeException(), isNull);
  });
}
