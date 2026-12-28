import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app21/backups.dart';
import 'package:app21/character_cycle_service.dart';
import 'package:app21/journal.dart';
import 'package:app21/skill_catalog.dart';
import 'package:app21/skill_template_links.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _table = 'skill_template_links';
const _root = 'skill-a01-01', _leaf = 'skill-a01-06';
Uint8List _signed(Map<String, dynamic> payload) => utf8.encode(jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString()
    }));

void main() {
  late Database db;
  late Directory dir;
  final at = DateTime(2026, 12, 28, 20),
      day = '2026-12-28',
      stamp = at.millisecondsSinceEpoch;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-template-link-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
    await db.insert('notes', {'day': day, 'body': 'Existing fact'});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<int> configured(String name,
          {String kind = 'skill', String? parent}) =>
      db.transaction((tx) async {
        await tx.insert('profile_entries', {
          'kind': kind,
          'name': name,
          'group_name': 'User group',
          'parent_skill': parent,
          'baseline': 0
        });
        return registerProfileTagIn(tx, kind, name, 0);
      });
  Future<void> link(String template, int tag) =>
      db.transaction((tx) => linkSkillTemplateIn(tx, template, tag));

  test(
      'v24→25 does not infer a template for an existing same-name manual skill',
      () async {
    final manual = await configured(skillTemplateById(_root)!.name);
    await db.execute('DROP TABLE note_labels');
    await db.execute('DROP TABLE note_attachments');
    await db.execute('DROP TABLE $_table');
    await db.execute('PRAGMA user_version=24');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    expect(await readSkillTemplateLinks(db), isEmpty);
    expect(
        (await db.query('progress_tags', where: 'id=?', whereArgs: [manual]))
            .single['kind'],
        'skill');
    expect(await db.query('reward_ledger'), isEmpty);
  });

  test(
      'explicit stable mappings require configured root, preserve rename and old backup without regrant',
      () async {
    final root = await configured('Actual root');
    final child = await configured('Actual child', parent: 'Actual root');
    final manual = await configured('Unrelated root');
    final wrong = await configured('Wrong child', parent: 'Unrelated root');
    final trait = await configured('Not a skill', kind: 'trait');
    await expectLater(link(_leaf, child), throwsA(isA<FormatException>()));
    await expectLater(
        link('unknown-template', manual), throwsA(isA<FormatException>()));
    await expectLater(link(_root, trait), throwsA(isA<FormatException>()));
    expect(await readSkillTemplateLinks(db), isEmpty);
    await link(_root, root);
    await expectLater(link(_leaf, wrong), throwsA(isA<FormatException>()));
    await link(_leaf, child);
    expect(await readSkillTemplateLinks(db), {_root: root, _leaf: child});
    // Explicit hypothetical future rename uses stable tag identity and
    // updates the stored exact actual parent names; no label inference.
    await db.transaction((tx) async {
      await tx.update('profile_entries', {'name': 'Renamed root'},
          where: "kind='skill' AND name='Actual root'");
      await tx.update('profile_entries', {'parent_skill': 'Renamed root'},
          where: "kind='skill' AND name='Actual child'");
      await checkSkillTemplateLinksIn(tx);
    });
    expect(
        (await db.query('progress_tags', where: 'id=?', whereArgs: [root]))
            .single['profile_name'],
        'Renamed root');
    expect(await readSkillTemplateLinks(db), {_root: root, _leaf: child});
    // Existing configured skills need no new threshold on restoration.
    expect(await db.query('reward_ledger'), isEmpty);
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
    await db.delete(_table);
    await copy.restore();
    expect(await readSkillTemplateLinks(db), {_root: root, _leaf: child});
    Future<void> reject(Object rows) async {
      final bad = JournalBackup.read(_signed({
        ...payload,
        'tables': {...tables, _table: rows}
      }));
      await expectLater(bad.restore(),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())));
      expect(await readSkillTemplateLinks(db), {_root: root, _leaf: child});
      expect((await db.query('notes')).single['body'], 'Existing fact');
    }

    await reject([
      {'template_id': 'unknown-template', 'tag_id': root}
    ]);
    await reject([
      {'template_id': _leaf, 'tag_id': child}
    ]);
    await reject([
      {'template_id': _root, 'tag_id': root},
      {'template_id': _leaf, 'tag_id': wrong}
    ]);
    await reject([
      {'template_id': _root, 'tag_id': trait}
    ]);
    await restoreBackup(at);
    expect(await readSkillTemplateLinks(db), {_root: root, _leaf: child});
    final oldTables = Map<String, dynamic>.of(tables)
      ..remove(_table)
      ..remove('note_attachments')
      ..remove('note_labels');
    final old = JournalBackup.read(
        _signed({...payload, 'version': 16, 'tables': oldTables}));
    await old.validate();
    await old.restore();
    expect(await readSkillTemplateLinks(db), isEmpty);
    expect(await db.query('profile_entries'), hasLength(5));
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 24, stamp]);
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
          'version': 24,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    await archive.execute('DROP TABLE main.note_labels_0');
    await archive.execute('DROP TABLE main.note_attachments_0');
    await archive.execute('DROP TABLE main.${_table}_0');
    await validateLocalBackup(at);
    await restoreBackup(at);
    expect(await readSkillTemplateLinks(db), isEmpty);
    expect(await db.query('profile_entries'), hasLength(5));
    expect(await db.query('reward_ledger'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
