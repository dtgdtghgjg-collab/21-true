import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:app21/wallpaper_validation.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _newTables = [
  'wallpaper_choices',
  'wallpaper_settings',
  'wallpaper_rules',
  'visual_preferences',
  'real_items',
  'real_item_uses',
  'real_item_use_note_links',
  'daily_event_settings',
  'daily_event_rolls',
  'skill_template_links',
  'note_attachments',
  'note_labels'
];
Uint8List _signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

Future<Uint8List> _png() async {
  final pictureRecorder = ui.PictureRecorder();
  ui.Canvas(pictureRecorder).drawRect(const ui.Rect.fromLTWH(0, 0, 2, 3),
      ui.Paint()..color = const ui.Color(0xff408080));
  final picture = pictureRecorder.endRecording();
  final image = await picture.toImage(2, 3);
  try {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

// Tiny nonmusical PCM16 fixtures, different markers for distinct hashes.
Uint8List _wav(int marker) {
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
  data.setInt16(44, marker, Endian.little);
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory dir;
  final now = DateTime(2026, 12, 28, 16), day = '2026-12-28';
  final stamp = now.millisecondsSinceEpoch;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-wallpaper-backup-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
    await db.insert('notes', {'day': day, 'body': 'Existing note'});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<MediaAssetInfo> audio(int i) =>
      db.transaction((tx) => saveMediaAssetIn(tx, _wav(i),
          mime: 'audio/wav', durationMs: 10, at: now));

  test(
      'v21 image metadata and explicit wallpaper configuration roundtrip; reject invalid digest-valid settings',
      () async {
    final imageBytes = await _png();
    final asset = await db.transaction((tx) => saveMediaAssetIn(tx, imageBytes,
        mime: 'image/png', durationMs: null, at: now));
    expect(asset.kind, 'image');
    expect(asset.width, 2);
    expect(asset.height, 3);
    expect(asset.frameCount, 1);
    expect(asset.durationMs, isNull);
    expect(await readMediaAssetBytes(db, asset.id), imageBytes);
    final duplicate = await db.transaction((tx) => saveMediaAssetIn(
        tx, imageBytes,
        mime: 'image/png', durationMs: null, at: now));
    expect(duplicate.id, asset.id);
    expect(await readMediaAssets(db, kind: 'image'), hasLength(1));
    final sound = await audio(1);
    await expectLater(
        db.insert('wallpaper_choices',
            {'scope_key': 'calendar', 'asset_id': sound.id}),
        throwsA(isA<DatabaseException>()));
    final choice = await db.insert('wallpaper_choices',
        {'scope_key': 'calendar', 'asset_id': asset.id, 'zoom': 1.5});
    await expectLater(
        db.insert('wallpaper_settings',
            {'scope_key': 'profile', 'base_choice_id': choice}),
        throwsA(isA<DatabaseException>()));
    await db.insert('wallpaper_settings', {
      'scope_key': 'calendar',
      'enabled': 1,
      'mode': 'time',
      'base_choice_id': choice
    });
    await db.insert('wallpaper_rules', {
      'scope_key': 'calendar',
      'choice_id': choice,
      'kind': 'time',
      'start_minute': 1320,
      'end_minute': 360
    });
    await db.insert('wallpaper_rules', {
      'scope_key': 'calendar',
      'choice_id': choice,
      'kind': 'time',
      'start_minute': 360,
      'end_minute': 720
    });
    await db.insert('wallpaper_rules', {
      'scope_key': 'calendar',
      'choice_id': choice,
      'kind': 'holiday',
      'first_day': '2027-01-01',
      'last_day': '2027-01-02'
    });
    await checkWallpaperSettingsIn(db);
    final overlapping = await db.insert('wallpaper_rules', {
      'scope_key': 'calendar',
      'choice_id': choice,
      'kind': 'time',
      'start_minute': 300,
      'end_minute': 400
    });
    await expectLater(
        checkWallpaperSettingsIn(db), throwsA(isA<FormatException>()));
    await db.delete('wallpaper_rules', where: 'id=?', whereArgs: [overlapping]);
    await db.insert('visual_preferences',
        {'id': 1, 'animate_transitions': 1, 'motion_saving': 1});
    await expectLater(db.transaction((tx) => deleteMediaAssetIn(tx, asset.id)),
        throwsA(isA<FormatException>()));
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    final tables = payload['tables'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    Future<void> reject(String table, Object rows) async {
      final bad = JournalBackup.read(_signed({
        ...payload,
        'tables': {...tables, table: rows}
      }));
      await expectLater(bad.restore(),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())));
      expect(await db.query('wallpaper_choices'), hasLength(1));
      expect((await db.query('notes')).single['body'], 'Existing note');
    }

    await reject('media_assets', [
      for (final row in tables['media_assets'] as List)
        {
          ...Map<String, dynamic>.from(row as Map),
          if (row['id'] == asset.id) 'width': 3
        }
    ]);
    final ruleRows = (tables['wallpaper_rules'] as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    await reject('wallpaper_rules', [
      ...ruleRows,
      {
        'id': 900,
        'scope_key': 'calendar',
        'choice_id': choice,
        'kind': 'time',
        'start_minute': 300,
        'end_minute': 400,
        'first_day': null,
        'last_day': null
      }
    ]);
    await db.update('wallpaper_choices', {'zoom': 2.0});
    await copy.restore();
    expect((await db.query('wallpaper_choices')).single['zoom'], 1.5);
    expect(await readMediaAssetBytes(db, asset.id), imageBytes);
    expect(await db.query('reward_ledger'), isEmpty);
  });

  test(
      'v20 local media hash retains original multi-row grouping; older portable12 omits new choices',
      () async {
    final a = await audio(1), b = await audio(2);
    await db.execute('DROP TABLE daily_event_open_guard');
    await db.execute('DROP TRIGGER real_item_use_keeps_note_links');
    for (final table in _newTables.reversed) {
      await db.execute('DROP TABLE $table');
    }
    await db.execute('PRAGMA user_version=20');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    expect(await readMediaAssets(db), hasLength(2));
    expect(await db.query('wallpaper_choices'), isEmpty);
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    final tables =
        Map<String, dynamic>.of(payload['tables'] as Map<String, dynamic>);
    expect(await backupIfDue(at: now, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(archive.close);
    await validateLocalBackup(now);
    for (final name in _newTables) {
      tables.remove(name);
    }
    final old = JournalBackup.read(
        _signed({...payload, 'version': 12, 'tables': tables}));
    await old.validate();
    await old.restore();
    expect(await readMediaAssets(db), hasLength(2));
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 20, stamp]);
    for (final name in tables.keys) {
      final cols = (await archive.rawQuery('PRAGMA main.table_info(${name}_0)'))
          .map((r) => r['name'])
          .toList();
      append([name, cols]);
      final rows = await archive.rawQuery(
          'SELECT rowid AS __snapshot_rowid,* FROM main.${name}_0 ORDER BY rowid');
      // In v20 these two media rows were a single 256-row page.
      if (name == 'media_assets') {
        expect(rows, hasLength(2));
      }
      if (rows.isNotEmpty) {
        append([
          for (final row in rows)
            [row['__snapshot_rowid'], for (final col in cols) row[col]]
        ]);
      }
    }
    await archive.update(
        'copies',
        {
          'version': 20,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _newTables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(now);
    await restoreBackup(now);
    expect(await readMediaAssetBytes(db, a.id), _wav(1));
    expect(await readMediaAssetBytes(db, b.id), _wav(2));
    expect(await db.query('wallpaper_settings'), isEmpty);
    expect((await db.query('notes')).single['body'], 'Existing note');
  });
}
