import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _newTables = [
  'calendar_moods',
  'calendar_mood_emotions',
  'calendar_events',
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
Uint8List _signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

void main() {
  late Database db;
  late Directory dir;
  final now = DateTime(2026, 12, 28, 14);
  final day = dayKey(now),
      earlier = dayKey(now.subtract(const Duration(days: 1))),
      future = dayKey(now.add(const Duration(days: 5)));
  final stamp = now.millisecondsSinceEpoch;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-calendar-facts-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('v18 → v19 preserves existing facts without inventing mood/events',
      () async {
    await db.insert('notes', {'day': day, 'body': 'Existing fact'});
    await db.insert('workout_entries',
        {'day': day, 'exercise': 'Walk', 'sets': 1, 'reps': 1});
    await db.execute('DROP TABLE daily_event_open_guard');
    await db.execute('DROP TRIGGER real_item_use_keeps_note_links');
    for (final table in _newTables.reversed) {
      await db.execute('DROP TABLE $table');
    }
    await db.execute('PRAGMA user_version=18');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    expect((await db.query('notes')).single['body'], 'Existing fact');
    expect((await db.query('workout_entries')).single['exercise'], 'Walk');
    for (final table in _newTables) {
      expect(await db.query(table), isEmpty);
    }
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'v11 and local v19 preserve optional factual mood and future dated event; invalid imports do not replace journal; v10/local18 read',
      () async {
    await db.insert('notes', {'day': day, 'body': 'Existing note'});
    await db.insert('calendar_moods', {
      'day': day,
      'level': 0,
      'custom_text': 'Custom feeling',
      'created_at': stamp,
      'updated_at': stamp - 1
    });
    await db.insert('calendar_moods', {
      'day': earlier,
      'level': null,
      'custom_text': 'Only a feeling',
      'created_at': null,
      'updated_at': null
    });
    await db.insert('calendar_mood_emotions', {'day': day, 'emotion': 'calm'});
    await db
        .insert('calendar_mood_emotions', {'day': day, 'emotion': 'tiredness'});
    final event = await db.insert('calendar_events', {
      'day': future,
      'kind': 'birthday',
      'title': 'A future birthday',
      'event_minute': 0,
      'details': 'Manual entry',
      'created_at': stamp,
      'updated_at': stamp
    });
    await db.insert('calendar_events', {
      'day': earlier,
      'kind': 'personal',
      'title': 'Date only',
      'event_minute': null
    });
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    final tables = payload['tables'] as Map<String, dynamic>;
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    expect(await backupIfDue(at: now, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(archive.close);
    // Child emotion removal must follow deletion of its actual mood.
    await db.delete('calendar_moods', where: 'day=?', whereArgs: [day]);
    expect(await db.query('calendar_mood_emotions'), isEmpty);
    await copy.restore();
    expect(await db.query('calendar_mood_emotions'), hasLength(2));
    expect(
        (await db.query('calendar_moods', where: 'day=?', whereArgs: [day]))
            .single['level'],
        0);
    expect(
        (await db.query('calendar_moods', where: 'day=?', whereArgs: [earlier]))
            .single['created_at'],
        isNull);
    final dated =
        (await db.query('calendar_events', where: 'id=?', whereArgs: [event]))
            .single;
    expect(dated['day'], future);
    expect(dated['event_minute'], 0);
    expect(await db.query('reward_ledger'), isEmpty);
    Future<void> reject(String table, List<Map<String, dynamic>> rows) async {
      final bad = JournalBackup.read(_signed({
        ...payload,
        'tables': {...tables, table: rows}
      }));
      await expectLater(bad.restore(),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())));
      expect((await db.query('notes')).single['body'], 'Existing note');
      expect(await db.query('calendar_moods'), hasLength(2));
      expect(await db.query('calendar_events'), hasLength(2));
    }

    final mood = Map<String, dynamic>.from(
        (tables['calendar_moods'] as List).last as Map);
    final entry = Map<String, dynamic>.from(
        (tables['calendar_events'] as List).first as Map);
    await reject('calendar_moods', [
      {...mood, 'level': 11}
    ]);
    await reject('calendar_moods', [
      {...mood, 'day': '2026-02-30'}
    ]);
    // Keep all FKs and the document checksum valid; only the optional
    // meaning of the earlier mood is empty, which live saving rejects.
    await reject('calendar_moods', [
      for (final raw in tables['calendar_moods'] as List)
        {
          ...Map<String, dynamic>.from(raw as Map),
          if (raw['day'] == earlier) ...{
            'level': null,
            'custom_text': ' \u00a0 '
          },
        }
    ]);
    await reject('calendar_mood_emotions', [
      {'day': day, 'emotion': 'invented-code'}
    ]);
    await reject('calendar_events', [
      {...entry, 'event_minute': 1440}
    ]);
    await reject('calendar_events', [
      {...entry, 'title': '\u00a0'}
    ]);
    await reject('calendar_events', [
      {...entry, 'kind': 'automatic'}
    ]);
    await db.update('calendar_events', {'title': 'Changed'},
        where: 'id=?', whereArgs: [event]);
    await restoreBackup(now);
    expect(
        (await db.query('calendar_events', where: 'id=?', whereArgs: [event]))
            .single['title'],
        'A future birthday');

    final oldTables = Map<String, dynamic>.of(tables);
    for (final name in _newTables) {
      oldTables.remove(name);
    }
    final older = JournalBackup.read(
        _signed({...payload, 'version': 10, 'tables': oldTables}));
    await older.validate();
    await older.restore();
    expect(await db.query('calendar_moods'), isEmpty);
    expect(await db.query('calendar_events'), isEmpty);
    expect((await db.query('notes')).single['body'], 'Existing note');

    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 18, stamp]);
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
          for (final row in rows)
            [row['__snapshot_rowid'], for (final c in columns) row[c]]
        ]);
      }
    }
    await archive.update(
        'copies',
        {
          'version': 18,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _newTables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(now);
    await restoreBackup(now);
    for (final name in _newTables) {
      expect(await db.query(name), isEmpty);
    }
    expect(await db.query('reward_ledger'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
