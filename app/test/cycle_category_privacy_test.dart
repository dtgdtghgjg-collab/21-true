import 'dart:convert';
import 'dart:io';

import 'package:app21/category_export.dart';
import 'package:app21/character_cycle_service.dart';
import 'package:app21/journal.dart';
import 'package:app21/project_progress.dart';
import 'package:app21/projects.dart' show createProject;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
      'Полный снимок прошлого персонажа только по отдельному явному выбору категории',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final folder = await Directory.systemTemp
        .createTemp('app21-archive-category-privacy-');
    await databaseFactory.setDatabasesPath(folder.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final at = DateTime.now(), day = dayKey(at);
    await db.insert('user_profile', {'id': 1, 'first_name': 'Частное имя'});
    await db.insert('notes', {'day': day, 'body': 'Частная заметка'});
    final task = await createActivity(
        db,
        {
          'title': 'Архивный источник',
          'habit': 0,
          'start_day': day,
          'interval_days': 1
        },
        at: at);
    await setCompletion(db, task, day, true);
    final previous = await readCharacterState(at: at);
    expect(previous.willArchiveCurrent, isTrue);
    final cycle = await startNewCharacter(
        expectedCycleId: previous.expectedCycleId,
        previewToken: previous.previewToken,
        baselines: {},
        at: at);
    final boss =
        await createProject(db, 'Текущий босс', at, ['Этап'], rank: 'F');
    final step = (await db
            .query('project_steps', where: 'project_id=?', whereArgs: [boss]))
        .single['id'] as int;
    await markManualProjectStep(db, step, true, at);
    expect(
        await finishProject(db, boss, at, 'Готово',
            expectedRank: 'F', expectedCycleId: cycle),
        isTrue);

    Future<Map<String, dynamic>> exported(
            Set<ArchiveCategory> selected) async =>
        jsonDecode(utf8.decode(
                (await prepareCategoryArchive(db, selected, at: at)).bytes))
            as Map<String, dynamic>;
    final profile = await exported({ArchiveCategory.profile});
    final profileTables = profile['tables'] as Map<String, dynamic>;
    expect(profileTables['user_profile'], isNotEmpty);
    expect(profileTables.containsKey('character_archive'), isFalse);
    expect(profileTables.containsKey('reward_ledger'), isFalse);
    expect(jsonEncode(profile), isNot(contains('Архивный источник')));
    expect(jsonEncode(profile), isNot(contains('Частная заметка')));

    final ledger = await exported({ArchiveCategory.gameProgress});
    final ledgerTables = ledger['tables'] as Map<String, dynamic>;
    expect(ledgerTables['reward_ledger'], isNotEmpty);
    expect(ledgerTables.containsKey('character_archive'), isFalse);
    expect(ledgerTables.containsKey('user_profile'), isFalse);
    expect(jsonEncode(ledger), contains('Текущий босс'));
    expect(jsonEncode(ledger), isNot(contains('Частное имя')));
    expect(jsonEncode(ledger), isNot(contains('Частная заметка')));

    final archived = await exported({ArchiveCategory.characterArchive});
    final archivedTables = archived['tables'] as Map<String, dynamic>;
    expect(archivedTables.keys, ['character_archive']);
    final sealed = (archivedTables['character_archive'] as List).single as Map;
    expect(sealed['snapshot_json'], contains('Архивный источник'));
    expect(jsonEncode(archived), isNot(contains('Текущий босс')));
    expect(jsonEncode(archived), isNot(contains('Частное имя')));
    expect(jsonEncode(archived), isNot(contains('Частная заметка')));
    expect((archived['references'] as Map).keys, ['selected_cycle_names']);
  });
}
