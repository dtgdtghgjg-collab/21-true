import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _tables = [
  'media_assets',
  'sound_packs',
  'sound_pack_rules',
  'sound_preferences',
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

Uint8List _wav(int frames, {int marker = 0}) {
  // PCM16 mono 8 kHz. No musical material: silent fixture with an optional
  // tiny single sample solely to distinguish content hashes.
  final bytes = Uint8List(44 + frames * 2);
  final data = ByteData.sublistView(bytes);
  void text(int offset, String s) =>
      bytes.setRange(offset, offset + 4, ascii.encode(s));
  text(0, 'RIFF');
  data.setUint32(4, bytes.length - 8, Endian.little);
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
  data.setUint32(40, frames * 2, Endian.little);
  if (frames > 0) data.setInt16(44, marker, Endian.little);
  return bytes;
}

int _ms(int frames) => (frames * 1000 + 7999) ~/ 8000;
Uint8List _signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

void main() {
  late Database db;
  late Directory dir;
  final now = DateTime(2026, 12, 28, 15);
  final day = dayKey(now), stamp = now.millisecondsSinceEpoch;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-media-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
    await db.insert('notes', {'day': day, 'body': 'Existing journal'});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<MediaAssetInfo> save(Uint8List bytes, int duration) =>
      db.transaction((tx) => saveMediaAssetIn(tx, bytes,
          mime: 'audio/wav',
          durationMs: duration,
          label: 'Local sound',
          at: now));

  test('v19→20 leaves no invented media or preferences and keeps journal',
      () async {
    await db.execute('DROP TABLE daily_event_open_guard');
    await db.execute('DROP TRIGGER real_item_use_keeps_note_links');
    for (final table in _tables.reversed) {
      await db.execute('DROP TABLE $table');
    }
    await db.execute('PRAGMA user_version=19');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    for (final table in _tables) {
      expect(await db.query(table), isEmpty);
    }
    expect((await db.query('notes')).single['body'], 'Existing journal');
  });

  test(
      'content-addressed audio dedup, references, portable12 and local20; malformed and older copies',
      () async {
    final audio = _wav(80), asset = await save(audio, _ms(80));
    final repeated = await save(audio, _ms(80));
    expect(repeated.id, asset.id);
    expect(asset.id, sha256.convert(audio).toString());
    expect(await readMediaAssetBytes(db, asset.id), audio);
    expect(await readMediaAssets(db, kind: 'audio'), hasLength(1));
    final pack = await db.insert('sound_packs',
        {'name': 'Personal', 'created_at': stamp, 'updated_at': stamp});
    await db.insert('sound_pack_rules', {
      'pack_id': pack,
      'slot': 'tap',
      'asset_id': asset.id,
      'enabled': 1,
      'volume': 24
    });
    await db.insert('sound_pack_rules', {
      'pack_id': pack,
      'slot': 'notification',
      'asset_id': asset.id,
      'enabled': 1
    });
    await db.insert('sound_preferences',
        {'id': 1, 'active_pack_id': pack, 'effects_enabled': 1});
    await checkMediaSettingsIn(db);
    await expectLater(db.transaction((tx) => deleteMediaAssetIn(tx, asset.id)),
        throwsA(isA<FormatException>()));
    await expectLater(
        db.update('media_assets', {'duration_ms': 500},
            where: 'id=?', whereArgs: [asset.id]),
        throwsA(isA<DatabaseException>()));
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    final tables = payload['tables'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    await assertPortableBudgetIn(db, limit: bytes.length + 3);
    await expectLater(assertPortableBudgetIn(db, limit: bytes.length - 1),
        throwsA(isA<FormatException>()));
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    expect(await backupIfDue(at: now, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(archive.close);
    await db.update('sound_pack_rules', {'volume': 9},
        where: 'slot=?', whereArgs: ['tap']);
    await copy.restore();
    expect(
        (await db
                .query('sound_pack_rules', where: 'slot=?', whereArgs: ['tap']))
            .single['volume'],
        24);

    Future<void> reject(String table, Object rows) async {
      final bad = JournalBackup.read(_signed({
        ...payload,
        'tables': {...tables, table: rows}
      }));
      await expectLater(bad.restore(),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())));
      expect(await readMediaAssetBytes(db, asset.id), audio);
      expect((await db.query('notes')).single['body'], 'Existing journal');
    }

    final row = Map<String, dynamic>.from(
        (tables['media_assets'] as List).single as Map);
    await reject('media_assets', [
      {...row, 'id': List.filled(64, '0').join()}
    ]);
    await reject('media_assets', [
      {...row, 'duration_ms': 999}
    ]);
    final invalid = Uint8List.fromList(audio)..[0] = 0;
    await reject('media_assets', [
      {
        ...row,
        'id': sha256.convert(invalid).toString(),
        'data_base64': base64Encode(invalid)
      }
    ]);
    final rule = Map<String, dynamic>.from(
        (tables['sound_pack_rules'] as List).first as Map);
    await reject('sound_pack_rules', [
      {...rule, 'trim_end_ms': 5000}
    ]);
    await reject('sound_pack_rules', [
      {...rule, 'slot': 'arbitrary'}
    ]);
    await db.delete('sound_packs', where: 'id=?', whereArgs: [pack]);
    expect(
        await db.transaction((tx) => deleteMediaAssetIn(tx, asset.id)), isTrue);
    await restoreBackup(now);
    expect(await readMediaAssetBytes(db, asset.id), audio);

    final oldTables = Map<String, dynamic>.of(tables);
    for (final table in _tables) {
      oldTables.remove(table);
    }
    final old = JournalBackup.read(
        _signed({...payload, 'version': 11, 'tables': oldTables}));
    await old.validate();
    await old.restore();
    expect(await db.query('media_assets'), isEmpty);
    expect(await db.query('sound_preferences'), isEmpty);
    expect((await db.query('notes')).single['body'], 'Existing journal');
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 19, stamp]);
    for (final name in oldTables.keys) {
      final columns =
          (await archive.rawQuery('PRAGMA main.table_info(${name}_0)'))
              .map((c) => c['name'])
              .toList();
      append([name, columns]);
      final rows = await archive.rawQuery(
          'SELECT rowid AS __snapshot_rowid,* FROM main.${name}_0 ORDER BY rowid');
      if (rows.isNotEmpty) {
        append([
          for (final r in rows)
            [r['__snapshot_rowid'], for (final c in columns) r[c]]
        ]);
      }
    }
    await archive.update(
        'copies',
        {
          'version': 19,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _tables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(now);
    await restoreBackup(now);
    expect(await db.query('media_assets'), isEmpty);
    expect(await db.query('sound_pack_rules'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'per-asset, aggregate and prospective backup limits are explicit and never block notes or deletion',
      () async {
    await expectLater(save(Uint8List(maxMediaAssetRawBytes + 1), 1),
        throwsA(isA<FormatException>()));
    await expectLater(db.transaction((tx) async {
      await saveMediaAssetIn(tx, _wav(80),
          mime: 'audio/wav', durationMs: 10, at: now);
      await assertPortableBudgetIn(tx, limit: 100);
    }), throwsA(isA<FormatException>()));
    expect(await db.query('media_assets'), isEmpty);
    expect((await db.query('notes')).single['body'], 'Existing journal');
    final frames = (maxMediaAssetRawBytes - 44) ~/ 2;
    for (var marker = 0; marker < 4; marker++) {
      final audio = _wav(frames, marker: marker);
      // Direct storage fixtures avoid a redundant prospective full-copy
      // scan four times. The service/SQL quota sees actual byte sizes.
      await db.insert('media_assets', {
        'id': sha256.convert(audio).toString(),
        'kind': 'audio',
        'mime': 'audio/wav',
        'byte_length': audio.length,
        'data_base64': base64Encode(audio),
        'duration_ms': _ms(frames),
        'created_at': stamp,
        'label': 'Quota fixture'
      });
    }
    expect(maxMediaTotalRawBytes, 4 * maxMediaAssetRawBytes);
    await expectLater(save(_wav(80), 10), throwsA(isA<FormatException>()));
    await db.update('notes', {'body': 'Can still write'});
    final list = await readMediaAssets(db);
    expect(list, hasLength(4));
    expect(await db.transaction((tx) => deleteMediaAssetIn(tx, list.first.id)),
        isTrue);
    expect((await db.query('notes')).single['body'], 'Can still write');
    expect(await readMediaAssets(db), hasLength(3));
  });
}
