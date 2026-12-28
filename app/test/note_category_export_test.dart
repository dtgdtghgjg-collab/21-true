import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:app21/category_export.dart';
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:app21/note_extras_store.dart';
import 'package:app21/note_storage.dart';
import 'package:app21/real_items.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> content(CategoryArchive archive) =>
    jsonDecode(utf8.decode(archive.bytes)) as Map<String, dynamic>;

Uint8List silentWav() {
  const dataLength = 32000;
  final bytes = Uint8List(44 + dataLength), d = ByteData.sublistView(bytes);
  void ascii(int offset, String value) =>
      bytes.setRange(offset, offset + value.length, value.codeUnits);
  ascii(0, 'RIFF');
  d.setUint32(4, 36 + dataLength, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  d.setUint32(16, 16, Endian.little);
  d.setUint16(20, 1, Endian.little);
  d.setUint16(22, 1, Endian.little);
  d.setUint32(24, 16000, Endian.little);
  d.setUint32(28, 32000, Endian.little);
  d.setUint16(32, 2, Endian.little);
  d.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  d.setUint32(40, dataLength, Endian.little);
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late Database db;
  final at = DateTime(2028, 6, 12, 14),
      inside = '2025-03-15',
      outside = '2027-01-01';
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-note-export-');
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
      return await db.transaction((tx) => saveMediaAssetIn(
          tx, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          mime: 'image/png', durationMs: null, label: label, at: at));
    } finally {
      rendered.dispose();
      picture.dispose();
    }
  }

  test(
      'Период заметок ограничивает текст, метки и только их медиа; общие файлы без дублей',
      () async {
    await saveNote(db, inside, 'Внутри периода', now: at);
    await saveNote(db, outside, 'Личная заметка вне периода', now: at);
    await addNoteLabel(db, inside, 'tag', 'Выбранный тег', at: at);
    await addNoteLabel(db, outside, 'category', 'Частная категория за периодом',
        at: at);
    final shared = await image(const ui.Color(0xff336699), 'Фото в периоде');
    final otherNote =
        await image(const ui.Color(0xff995522), 'Фото заметки вне периода');
    final objectOnly =
        await image(const ui.Color(0xff559944), 'Фото другой вещи');
    final audio = await db.transaction((tx) => saveMediaAssetIn(tx, silentWav(),
        mime: 'audio/wav',
        durationMs: 1000,
        label: 'Не выбранный звук',
        at: at));
    await attachExistingNoteMedia(db, inside, shared.id, at: at);
    await attachExistingNoteMedia(db, outside, otherNote.id, at: at);
    await saveRealItem(db,
        title: 'Общий файл', description: '', imageAssetId: shared.id, at: at);
    await saveRealItem(db,
        title: 'Другая вещь',
        description: '',
        imageAssetId: objectOnly.id,
        at: at);
    final beforeNotes = await db.query('notes'),
        beforeMedia = await db.query('media_assets');
    final selected = await prepareCategoryArchive(db, {ArchiveCategory.notes},
        at: at, noteFromDay: inside, noteThroughDay: inside);
    final selectedData = content(selected),
        tables = selectedData['tables'] as Map<String, dynamic>;
    expect(
        selectedData['noteRange'], {'fromDay': inside, 'throughDay': inside});
    expect((tables['notes'] as List).single['day'], inside);
    expect((tables['note_metadata'] as List).single['day'], inside);
    expect((tables['note_labels'] as List).single['note_day'], inside);
    expect((tables['note_attachments'] as List).single['note_day'], inside);
    expect((tables['media_assets'] as List).single['id'], shared.id);
    final text = utf8.decode(selected.bytes);
    expect(text, isNot(contains('Личная заметка вне периода')));
    expect(text, isNot(contains('Частная категория за периодом')));
    expect(text, isNot(contains(otherNote.id)));
    expect(text, isNot(contains(objectOnly.id)));
    expect(text, isNot(contains(audio.id)));
    expect(text, isNot(contains('Другая вещь')));

    final both = await prepareCategoryArchive(
        db, {ArchiveCategory.notes, ArchiveCategory.realThings},
        at: at, noteFromDay: inside, noteThroughDay: inside);
    final bothTables = content(both)['tables'] as Map<String, dynamic>;
    expect((bothTables['real_items'] as List), hasLength(2));
    expect((bothTables['notes'] as List), hasLength(1));
    expect((bothTables['media_assets'] as List).map((m) => m['id']),
        unorderedEquals([shared.id, objectOnly.id]));
    expect(both.tableRows,
        bothTables.values.fold<int>(0, (n, rows) => n + (rows as List).length));
    expect(utf8.decode(both.bytes), isNot(contains(audio.id)));
    expect(utf8.decode(both.bytes), isNot(contains(otherNote.id)));

    final realOnly = content(await prepareCategoryArchive(
        db, {ArchiveCategory.realThings},
        at: at, noteFromDay: inside, noteThroughDay: inside));
    expect(realOnly.containsKey('noteRange'), isFalse);
    expect((realOnly['tables'] as Map).containsKey('notes'), isFalse);
    expect((realOnly['tables'] as Map).containsKey('note_labels'), isFalse);
    expect(await db.query('notes'), beforeNotes);
    expect(await db.query('media_assets'), beforeMedia);
    await expectLater(
        prepareCategoryArchive(db, {ArchiveCategory.notes},
            noteFromDay: '2028-02-30'),
        throwsFormatException);
  });
}
