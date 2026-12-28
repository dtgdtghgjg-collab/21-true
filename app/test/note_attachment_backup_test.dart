import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _newTables = ['note_attachments', 'note_labels'];
Uint8List _signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

Future<Uint8List> _png() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 2, 3),
      ui.Paint()..color = const ui.Color(0xff508080));
  final picture = recorder.endRecording(), image = await picture.toImage(2, 3);
  try {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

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
  final at = DateTime(2026, 12, 28, 21),
      day = '2026-12-28',
      earlier = '2026-12-27',
      stamp = at.millisecondsSinceEpoch;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-note-attachments-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
    await db.insert('notes', {'day': day, 'body': 'Existing fact'});
    await db.insert('notes', {'day': earlier, 'body': 'Earlier fact'});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<MediaAssetInfo> image() async {
    final data = await _png();
    return db.transaction((tx) => saveMediaAssetIn(tx, data,
        mime: 'image/png', durationMs: null, at: at));
  }

  Future<MediaAssetInfo> audio() =>
      db.transaction((tx) => saveMediaAssetIn(tx, _silentWav(),
          mime: 'audio/wav', durationMs: 10, at: at));

  test(
      'v25→26 keeps existing media and notes without inventing label or attachment',
      () async {
    final a = await image();
    for (final table in _newTables.reversed) {
      await db.execute('DROP TABLE $table');
    }
    await db.execute('PRAGMA user_version=25');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    expect(await db.query('note_attachments'), isEmpty);
    expect(await db.query('note_labels'), isEmpty);
    expect(await db.query('notes'), hasLength(2));
    expect((await readMediaAssets(db)).single.id, a.id);
  });

  test(
      'v18 attachments and labels are exact, referenced media protected, old portable17/local25 compatible',
      () async {
    final photo = await image(), sound = await audio();
    await db.insert('note_attachments',
        {'note_day': day, 'asset_id': photo.id, 'created_at': stamp});
    await db.insert('note_attachments',
        {'note_day': day, 'asset_id': sound.id, 'created_at': stamp});
    await db.insert('note_attachments',
        {'note_day': earlier, 'asset_id': photo.id, 'created_at': stamp});
    await db.insert('note_labels', {
      'note_day': day,
      'kind': 'tag',
      'label': 'Моя Учёба',
      'canonical_label': 'моя учёба',
      'created_at': stamp
    });
    await db.insert('note_labels', {
      'note_day': day,
      'kind': 'category',
      'label': 'Дневник',
      'canonical_label': 'дневник',
      'created_at': stamp
    });
    await expectLater(
        db.insert('note_labels', {
          'note_day': day,
          'kind': 'tag',
          'label': 'МОЯ   УЧЁБА',
          'canonical_label': 'моя учёба',
          'created_at': stamp
        }),
        throwsA(isA<DatabaseException>()));
    await expectLater(db.transaction((tx) => deleteMediaAssetIn(tx, photo.id)),
        throwsA(isA<FormatException>()));
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    final tables = payload['tables'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    expect(await backupIfDue(at: at, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(archive.close);
    await db.delete('notes', where: 'day=?', whereArgs: [day]);
    expect(await db.query('note_labels'), isEmpty);
    expect(await db.query('note_attachments'), hasLength(1));
    expect(await readMediaAssets(db), hasLength(2));
    await copy.restore();
    expect(await db.query('note_attachments'), hasLength(3));
    expect(await db.query('note_labels'), hasLength(2));
    expect(await readMediaAssetBytes(db, sound.id), _silentWav());
    Future<void> reject(String table, Object rows) async {
      final bad = JournalBackup.read(_signed({
        ...payload,
        'tables': {...tables, table: rows}
      }));
      await expectLater(bad.restore(),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())));
      expect(await db.query('note_attachments'), hasLength(3));
      expect(await db.query('note_labels'), hasLength(2));
      expect(await db.query('notes'), hasLength(2));
    }

    await reject('note_labels', [
      {
        'note_day': day,
        'kind': 'tag',
        'label': 'Моя Учёба',
        'canonical_label': 'другая метка',
        'created_at': stamp
      }
    ]);
    await reject('note_labels', [
      {
        'note_day': day,
        'kind': 'automatic',
        'label': 'x',
        'canonical_label': 'x',
        'created_at': stamp
      }
    ]);
    await reject('note_attachments', [
      {'note_day': '2026-12-26', 'asset_id': photo.id, 'created_at': stamp}
    ]);
    await reject('note_attachments', [
      {
        'note_day': day,
        'asset_id': List.filled(64, '0').join(),
        'created_at': stamp
      }
    ]);
    await restoreBackup(at);
    expect(await db.query('note_attachments'), hasLength(3));
    // Removing only the attachment edges never deletes a media file.
    await db
        .delete('note_attachments', where: 'asset_id=?', whereArgs: [photo.id]);
    expect(await readMediaAssets(db), hasLength(2));
    expect(
        await db.transaction((tx) => deleteMediaAssetIn(tx, photo.id)), isTrue);
    await copy.restore();
    expect(await readMediaAssets(db), hasLength(2));

    final oldTables = Map<String, dynamic>.of(tables);
    for (final name in _newTables) {
      oldTables.remove(name);
    }
    final old = JournalBackup.read(
        _signed({...payload, 'version': 17, 'tables': oldTables}));
    await old.validate();
    await old.restore();
    expect(await db.query('note_attachments'), isEmpty);
    expect(await db.query('note_labels'), isEmpty);
    expect(await readMediaAssets(db), hasLength(2));
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 25, stamp]);
    for (final name in oldTables.keys) {
      final columns =
          (await archive.rawQuery('PRAGMA main.table_info(${name}_0)'))
              .map((c) => c['name'])
              .toList();
      append([name, columns]);
      final rows = await archive.rawQuery(
          'SELECT rowid AS __snapshot_rowid,* FROM main.${name}_0 ORDER BY rowid');
      final pageSize = name == 'media_assets' ? 1 : 256;
      for (var i = 0; i < rows.length; i += pageSize) {
        final page =
            rows.getRange(i, (i + pageSize).clamp(0, rows.length).toInt());
        append([
          for (final row in page)
            [row['__snapshot_rowid'], for (final c in columns) row[c]]
        ]);
      }
    }
    await archive.update(
        'copies',
        {
          'version': 25,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _newTables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(at);
    await restoreBackup(at);
    expect(await db.query('note_attachments'), isEmpty);
    expect(await db.query('note_labels'), isEmpty);
    expect(await db.query('notes'), hasLength(2));
    expect(await readMediaAssets(db), hasLength(2));
    expect(await db.query('reward_ledger'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
