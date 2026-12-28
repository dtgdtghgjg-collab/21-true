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

const _newTables = [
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
Future<Uint8List> _image() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 2, 3),
      ui.Paint()..color = const ui.Color(0xff408080));
  final picture = recorder.endRecording(), image = await picture.toImage(2, 3);
  try {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory dir;
  final at = DateTime(2026, 12, 28, 17), day = '2026-12-28';
  final stamp = at.millisecondsSinceEpoch;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-real-items-backup-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
    await db.insert('notes', {'day': day, 'body': 'Real journal'});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<MediaAssetInfo> image() async {
    final bytes = await _image();
    return db.transaction((tx) => saveMediaAssetIn(tx, bytes,
        mime: 'image/png', durationMs: null, at: at));
  }

  test('v21→22 preserves media and real journal without invented items',
      () async {
    final a = await image();
    await db.execute('DROP TABLE daily_event_open_guard');
    await db.execute('DROP TRIGGER real_item_use_keeps_note_links');
    for (final table in _newTables.reversed) {
      await db.execute('DROP TABLE $table');
    }
    await db.execute('PRAGMA user_version=21');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    expect((await readMediaAssets(db)).single.id, a.id);
    expect(await db.query('real_items'), isEmpty);
    expect(await db.query('real_item_uses'), isEmpty);
    expect((await db.query('notes')).single['body'], 'Real journal');
  });
  test(
      'v14 real item/usage image references and dates are complete; older v13/local21 compatible',
      () async {
    final asset = await image();
    final item = await db.insert('real_items', {
      'title': 'Notebook',
      'description': 'User-owned object',
      'image_asset_id': asset.id,
      'created_at': stamp,
      'updated_at': stamp - 1,
      'archived_at': null
    });
    final event = await db.insert('calendar_events',
        {'day': day, 'kind': 'personal', 'title': 'Use notebook'});
    await db.insert('real_item_uses', {
      'item_id': item,
      'start_day': day,
      'end_day': '2026-12-29',
      'event_id': event,
      'details': 'Actual user-entered details',
      'created_at': stamp,
      'updated_at': stamp
    });
    // Calendar edits change the linked event, not the recorded use dates.
    await db.update('calendar_events', {'day': '2027-01-01'},
        where: 'id=?', whereArgs: [event]);
    await expectLater(db.transaction((tx) => deleteMediaAssetIn(tx, asset.id)),
        throwsA(isA<FormatException>()));
    await db.update('real_items', {'archived_at': stamp},
        where: 'id=?', whereArgs: [item]);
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
    await db.delete('calendar_events', where: 'id=?', whereArgs: [event]);
    final unlinked = (await db.query('real_item_uses')).single;
    expect(unlinked['event_id'], isNull);
    expect(unlinked['start_day'], day);
    expect(unlinked['end_day'], '2026-12-29');
    await copy.restore();
    expect((await db.query('real_item_uses')).single['event_id'], event);
    expect((await db.query('real_items')).single['archived_at'], stamp);
    expect((await db.query('calendar_events')).single['day'], '2027-01-01');
    final real =
        Map<String, dynamic>.from((tables['real_items'] as List).single as Map);
    final use = Map<String, dynamic>.from(
        (tables['real_item_uses'] as List).single as Map);
    Future<void> reject(String table, Object rows) async {
      final bad = JournalBackup.read(_signed({
        ...payload,
        'tables': {...tables, table: rows}
      }));
      await expectLater(bad.restore(),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())));
      expect(await db.query('real_items'), hasLength(1));
      expect(await db.query('real_item_uses'), hasLength(1));
      expect((await db.query('notes')).single['body'], 'Real journal');
    }

    await reject('real_items', [
      {...real, 'title': '\u00a0'}
    ]);
    await reject('real_item_uses', [
      {...use, 'end_day': '2027-02-30'}
    ]);
    await reject('real_item_uses', [
      {...use, 'end_day': '2026-12-27'}
    ]);
    // Explicit deletion cascades only own uses, not media/event.
    await db.delete('real_items', where: 'id=?', whereArgs: [item]);
    expect(await db.query('real_item_uses'), isEmpty);
    expect(await readMediaAssets(db), hasLength(1));
    expect(await db.query('calendar_events'), hasLength(1));
    await restoreBackup(at);
    expect(await db.query('real_item_uses'), hasLength(1));
    expect(await db.query('reward_ledger'), isEmpty);
    final oldTables = Map<String, dynamic>.of(tables);
    for (final name in _newTables) {
      oldTables.remove(name);
    }
    final old = JournalBackup.read(
        _signed({...payload, 'version': 13, 'tables': oldTables}));
    await old.validate();
    await old.restore();
    expect(await db.query('real_items'), isEmpty);
    expect((await readMediaAssets(db)).single.id, asset.id);
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 21, stamp]);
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
          'version': 21,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _newTables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(at);
    await restoreBackup(at);
    expect(await db.query('real_items'), isEmpty);
    expect(await db.query('real_item_uses'), isEmpty);
    expect((await readMediaAssets(db)).single.id, asset.id);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
