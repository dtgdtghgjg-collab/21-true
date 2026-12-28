import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _table = 'real_item_use_note_links';
Uint8List _signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

void main() {
  late Database db;
  late Directory dir;
  final at = DateTime(2026, 12, 28, 18),
      day = '2026-12-28',
      next = '2026-12-29',
      outside = '2026-12-30';
  final stamp = at.millisecondsSinceEpoch;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-real-item-note-links-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<int> fixture() async {
    await db.insert('notes', {'day': day, 'body': 'Actual note'});
    await db.insert('notes', {'day': next, 'body': 'Second note'});
    await db.insert('notes', {'day': outside, 'body': 'Outside'});
    final item = await db.insert('real_items',
        {'title': 'Notebook', 'created_at': stamp, 'updated_at': stamp});
    return db.insert('real_item_uses', {
      'item_id': item,
      'start_day': day,
      'end_day': next,
      'created_at': stamp,
      'updated_at': stamp,
      'details': 'Actual use'
    });
  }

  test('v22→23 does not infer a link from matching calendar dates', () async {
    final use = await fixture();
    await db.execute('DROP TABLE daily_event_open_guard');
    await db.execute('DROP TRIGGER real_item_use_keeps_note_links');
    await db.execute('DROP TABLE note_labels');
    await db.execute('DROP TABLE note_attachments');
    await db.execute('DROP TABLE skill_template_links');
    await db.execute('DROP TABLE daily_event_rolls');
    await db.execute('DROP TABLE daily_event_settings');
    await db.execute('DROP TABLE $_table');
    await db.execute('PRAGMA user_version=22');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    expect(await db.query(_table), isEmpty);
    expect((await db.query('real_item_uses')).single['id'], use);
    expect(await db.query('notes'), hasLength(3));
  });

  test(
      'explicit note links survive copy and edits, range and FK protect real data',
      () async {
    final use = await fixture();
    await db.insert(_table, {'use_id': use, 'note_day': day});
    await db.insert(_table, {'use_id': use, 'note_day': next});
    await expectLater(db.insert(_table, {'use_id': use, 'note_day': outside}),
        throwsA(isA<DatabaseException>()));
    await expectLater(
        db.insert(_table, {'use_id': use, 'note_day': '2026-12-27'}),
        throwsA(isA<DatabaseException>()));
    await expectLater(
        db.update('real_item_uses', {'end_day': day},
            where: 'id=?', whereArgs: [use]),
        throwsA(isA<DatabaseException>()));
    expect(await db.query(_table), hasLength(2));
    await db.update('notes', {'body': 'Edited note'},
        where: 'day=?', whereArgs: [day]);
    expect(await db.query(_table), hasLength(2));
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
    await db.delete('notes', where: 'day=?', whereArgs: [next]);
    expect(await db.query(_table), hasLength(1));
    expect((await db.query('real_item_uses')).single['id'], use);
    await db.update('real_item_uses', {'end_day': day},
        where: 'id=?', whereArgs: [use]);
    await copy.restore();
    expect(await db.query(_table), hasLength(2));
    expect((await db.query('real_item_uses')).single['end_day'], next);
    expect(
        (await db.query('notes', where: 'day=?', whereArgs: [day]))
            .single['body'],
        'Edited note');
    final bad = JournalBackup.read(_signed({
      ...payload,
      'tables': {
        ...tables,
        _table: [
          {'use_id': use, 'note_day': outside}
        ]
      }
    }));
    await expectLater(bad.restore(),
        throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())));
    expect(await db.query(_table), hasLength(2));
    await db.delete('real_item_uses', where: 'id=?', whereArgs: [use]);
    expect(await db.query(_table), isEmpty);
    expect(await db.query('notes'), hasLength(3));
    await restoreBackup(at);
    expect(await db.query(_table), hasLength(2));
    final oldTables = Map<String, dynamic>.of(tables)
      ..remove(_table)
      ..remove('daily_event_settings')
      ..remove('daily_event_rolls')
      ..remove('skill_template_links')
      ..remove('note_attachments')
      ..remove('note_labels');
    final old = JournalBackup.read(
        _signed({...payload, 'version': 14, 'tables': oldTables}));
    await old.validate();
    await old.restore();
    expect(await db.query(_table), isEmpty);
    expect(await db.query('real_item_uses'), hasLength(1));
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 22, stamp]);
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
          'version': 22,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    await archive.execute('DROP TABLE main.note_labels_0');
    await archive.execute('DROP TABLE main.note_attachments_0');
    await archive.execute('DROP TABLE main.skill_template_links_0');
    await archive.execute('DROP TABLE main.daily_event_rolls_0');
    await archive.execute('DROP TABLE main.daily_event_settings_0');
    await archive.execute('DROP TABLE main.${_table}_0');
    await validateLocalBackup(at);
    await restoreBackup(at);
    expect(await db.query(_table), isEmpty);
    expect(await db.query('notes'), hasLength(3));
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect(await db.query('reward_ledger'), isEmpty);
  });
}
