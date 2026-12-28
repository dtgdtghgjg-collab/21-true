import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:app21/backups.dart';
import 'package:app21/journal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _newTables = [
  'project_boss_images',
  'project_victory_details',
  'project_step_victory_names',
  'workout_metadata',
  'workout_fields',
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

Future<Uint8List> _png() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 2, 3),
      ui.Paint()..color = const ui.Color(0xff008888));
  final picture = recorder.endRecording();
  final image = await picture.toImage(2, 3);
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory dir;
  final at = DateTime(2026, 12, 28, 11, 30);
  final day = dayKey(at);

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('app21-stage-three-evidence-');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<int> workout() => db.insert('workout_entries',
      {'day': day, 'exercise': 'Row', 'sets': 3, 'reps': 8, 'weight_kg': 10.5});

  Future<(int, int)> project() async {
    final activity = await db.insert('activities',
        {'title': 'Read', 'habit': 0, 'start_day': day, 'interval_days': 1});
    final id = await db
        .insert('projects', {'title': 'Book', 'deadline': day, 'won_on': day});
    final step = await db.insert(
        'project_steps', {'project_id': id, 'title': 'Finish', 'done': 1});
    await db.insert('project_step_links',
        {'step_id': step, 'activity_id': activity, 'day': day});
    return (id, step);
  }

  test(
      'v17 journal migration keeps only known legacy facts and null workout timestamps',
      () async {
    final w = await workout();
    final (p, _) = await project();
    await db.execute('DROP TABLE daily_event_open_guard');
    await db.execute('DROP TRIGGER real_item_use_keeps_note_links');
    for (final table in _newTables.reversed) {
      await db.execute('DROP TABLE $table');
    }
    await db.execute('PRAGMA user_version=17');
    await db.close();
    db = await openJournal();
    expect(await db.getVersion(), 26);
    expect((await db.query('workout_entries')).single['weight_kg'], 10.5);
    expect((await db.query('workout_metadata')).single,
        {'entry_id': w, 'created_at': null, 'updated_at': null});
    expect(await db.query('workout_fields'), isEmpty);
    expect(
        (await db.query('projects', where: 'id=?', whereArgs: [p]))
            .single['won_on'],
        day);
    expect(await db.query('project_boss_images'), isEmpty);
    expect(await db.query('project_victory_details'), isEmpty);
    expect(await db.query('project_step_victory_names'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'v10 portable and v18 local preserve evidence; malicious image/field import is rejected before replacement; v9/v17 old backups still restore',
      () async {
    final w = await workout(), timestamp = at.millisecondsSinceEpoch;
    final (p, s) = await project();
    final image = await _png(), encoded = base64Encode(image);
    await db.insert('workout_metadata',
        {'entry_id': w, 'created_at': timestamp, 'updated_at': timestamp - 1});
    await db
        .insert('workout_fields', {'entry_id': w, 'name': 'RPE', 'value': '7'});
    await db.insert(
        'project_boss_images', {'project_id': p, 'image_base64': encoded});
    await db.insert('project_victory_details',
        {'project_id': p, 'confirmed_at': timestamp});
    await db.insert('project_step_victory_names',
        {'step_id': s, 'activity_title': 'Read', 'provenance': 'captured'});
    await expectLater(db.update('project_boss_images', {'image_base64': 'bad'}),
        throwsA(isA<DatabaseException>()));
    await expectLater(db.update('project_victory_details', {'confirmed_at': 0}),
        throwsA(isA<DatabaseException>()));
    await expectLater(
        db.update('project_step_victory_names', {'activity_title': 'Other'}),
        throwsA(isA<DatabaseException>()));
    final bytes = await exportJournal();
    final payload =
        jsonDecode(utf8.decode(bytes))['payload'] as Map<String, dynamic>;
    expect(payload['version'], 18);
    final tables = payload['tables'] as Map<String, dynamic>;
    final copy = JournalBackup.read(bytes);
    await copy.validate();
    expect(await backupIfDue(at: at, manual: true), isTrue);
    final archive = await openDatabase('app21-backups.db');
    addTearDown(archive.close);
    await db.update('workout_fields', {'value': '8'});
    await copy.restore();
    expect((await db.query('project_boss_images')).single['image_base64'],
        encoded);
    expect((await db.query('workout_fields')).single['value'], '7');
    expect(
        (await db.query('project_step_victory_names')).single['activity_title'],
        'Read');
    expect((await db.query('workout_metadata')).single['updated_at'],
        timestamp - 1);
    Map<String, dynamic> withTable(String name, Object data) => {
          ...payload,
          'tables': {...tables, name: data}
        };
    final badImage =
        JournalBackup.read(_signed(withTable('project_boss_images', [
      {'project_id': p, 'image_base64': base64Encode(image.sublist(0, 33))}
    ])));
    await expectLater(badImage.restore(), throwsA(isA<FormatException>()));
    final badFields = JournalBackup.read(_signed(withTable('workout_fields', [
      {'entry_id': w, 'name': 'RPE', 'value': '7'},
      {'entry_id': w, 'name': 'rpe ', 'value': '8'}
    ])));
    await expectLater(badFields.restore(), throwsA(isA<FormatException>()));
    expect((await db.query('project_boss_images')).single['image_base64'],
        encoded);
    expect((await db.query('workout_fields')).single['value'], '7');
    await db.update('workout_fields', {'value': '9'});
    await restoreBackup(at);
    expect((await db.query('workout_fields')).single['value'], '7');
    final legacy = Map<String, dynamic>.of(tables);
    for (final name in _newTables) {
      legacy.remove(name);
    }
    final older = JournalBackup.read(
        _signed({...payload, 'version': 9, 'tables': legacy}));
    await older.validate();
    await older.restore();
    expect(await db.query('project_victory_details'), isEmpty);
    expect((await db.query('workout_metadata')).single['created_at'], isNull);
    expect(await db.query('workout_fields'), isEmpty);
    // Genuine v17 digest covers only its original table set.
    final buffer = StringBuffer();
    void append(Object value) => buffer.writeln(jsonEncode(value));
    append([0, 17, timestamp]);
    for (final name in legacy.keys) {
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
          'version': 17,
          'sha256': sha256.convert(utf8.encode(buffer.toString())).toString()
        },
        where: 'slot=0');
    for (final name in _newTables) {
      await archive.execute('DROP TABLE main.${name}_0');
    }
    await validateLocalBackup(at);
    await restoreBackup(at);
    expect(await db.query('project_boss_images'), isEmpty);
    expect(await db.query('project_step_victory_names'), isEmpty);
    expect((await db.query('workout_metadata')).single['updated_at'], isNull);
    expect((await db.query('workout_entries')).single['weight_kg'], 10.5);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
