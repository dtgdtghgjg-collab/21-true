import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _newTables = [
  'daily_event_settings',
  'daily_event_rolls',
  'skill_template_links',
  'note_attachments',
  'note_labels'
];
const _guard = 'daily_event_open_guard';
Uint8List _signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

void main() {
  late Database db;
  late Directory dir;
  final at = DateTime(2026, 12, 28, 19),
      day = '2026-12-28',
      earlier = '2026-12-27',
      older = '2026-12-26',
      next = '2026-12-29';
  final stamp = at.millisecondsSinceEpoch;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-daily-event-backup-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
    await db.insert('notes', {'day': day, 'body': 'Existing fact'});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('v23→24 never invents historical event rolls or settings', () async {
    await db.execute('DROP TABLE $_guard');
    for (final table in _newTables.reversed) {
      await db.execute('DROP TABLE $table');
    }
    await db.execute('PRAGMA user_version=23');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    for (final table in [..._newTables, _guard]) {
      expect(await db.query(table), isEmpty);
    }
    expect((await db.query('notes')).single['body'], 'Existing fact');
    expect(await db.query('reward_ledger'), isEmpty);
  });

  test(
      'portable16/local24 preserve real roll decisions, local guard survives old restores',
      () async {
    await db.insert('daily_event_settings', {'id': 1, 'enabled': 0});
    await db.insert('daily_event_rolls', {
      'day': earlier,
      'event_key': 'quiet_pause',
      'status': 'offered',
      'rolled_at': stamp - 86400000,
      'decided_at': null
    });
    await db.insert('daily_event_rolls', {
      'day': day,
      'event_key': 'letter_to_self',
      'status': 'accepted',
      'rolled_at': stamp,
      'decided_at': stamp - 1
    });
    await db.insert('daily_event_rolls', {
      'day': older,
      'event_key': null,
      'status': 'disabled',
      'rolled_at': stamp - 2 * 86400000,
      'decided_at': null
    });
    await db.insert(_guard, {'day': day, 'opened_at': stamp});
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    final tables = payload['tables'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    expect(tables.containsKey(_guard), isFalse);
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    expect(await backupIfDue(at: at, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(archive.close);
    // Guard is this installation's observation, not portable history.
    await db.insert(_guard, {'day': next, 'opened_at': stamp + 86400000});
    await db.update('daily_event_settings', {'enabled': 1});
    await db.delete('daily_event_rolls', where: 'day=?', whereArgs: [day]);
    await copy.restore();
    expect((await db.query('daily_event_settings')).single['enabled'], 0);
    final restored =
        (await db.query('daily_event_rolls', where: 'day=?', whereArgs: [day]))
            .single;
    expect(restored['status'], 'accepted');
    expect(restored['decided_at'], stamp - 1);
    expect(await db.query(_guard), hasLength(2));
    Future<void> reject(Object rows) async {
      final bad = JournalBackup.read(_signed({
        ...payload,
        'tables': {...tables, 'daily_event_rolls': rows}
      }));
      await expectLater(bad.restore(),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())));
      expect(await db.query('daily_event_rolls'), hasLength(3));
      expect(await db.query(_guard), hasLength(2));
      expect((await db.query('notes')).single['body'], 'Existing fact');
    }

    await reject([
      {
        'day': day,
        'event_key': null,
        'status': 'offered',
        'rolled_at': stamp,
        'decided_at': null
      }
    ]);
    await reject([
      {
        'day': day,
        'event_key': 'random_challenge',
        'status': 'not_offered',
        'rolled_at': stamp,
        'decided_at': null
      }
    ]);
    await reject([
      {
        'day': day,
        'event_key': 'unknown',
        'status': 'accepted',
        'rolled_at': stamp,
        'decided_at': stamp
      }
    ]);
    await reject([
      {
        'day': '2026-02-30',
        'event_key': null,
        'status': 'disabled',
        'rolled_at': stamp,
        'decided_at': null
      }
    ]);
    await reject([
      {
        'day': day,
        'event_key': 'small_discovery',
        'status': 'skipped',
        'rolled_at': stamp,
        'decided_at': null
      }
    ]);
    await restoreBackup(at);
    expect(await db.query('daily_event_rolls'), hasLength(3));
    expect(await db.query(_guard), hasLength(2));
    final oldTables = Map<String, dynamic>.of(tables);
    for (final name in _newTables) {
      oldTables.remove(name);
    }
    final old = JournalBackup.read(
        _signed({...payload, 'version': 15, 'tables': oldTables}));
    await old.validate();
    await old.restore();
    expect(await db.query('daily_event_rolls'), isEmpty);
    expect(await db.query('daily_event_settings'), isEmpty);
    expect(await db.query(_guard), hasLength(2));
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 23, stamp]);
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
          'version': 23,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _newTables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(at);
    await restoreBackup(at);
    expect(await db.query('daily_event_rolls'), isEmpty);
    expect(await db.query(_guard), hasLength(2));
    expect((await db.query('notes')).single['body'], 'Existing fact');
    expect(await db.query('reward_ledger'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
