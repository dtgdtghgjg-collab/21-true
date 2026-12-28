import 'dart:io';

import 'package:app21/character_cycle_service.dart';
import 'package:app21/development.dart';
import 'package:app21/journal.dart';
import 'package:app21/skill_catalog.dart';
import 'package:app21/skill_template_links.dart';
import 'package:app21/skill_template_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _root = 'skill-a01-01',
    _leaf = 'skill-a01-06',
    _otherLeaf = 'skill-a01-07';

void main() {
  late Database db;
  late Directory folder;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder =
        await Directory.systemTemp.createTemp('app21-skill-template-create-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });

  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  Future<Map<String, Object?>> profileFor(int tag) async =>
      (await db.rawQuery('''
        SELECT p.* FROM profile_entries p JOIN progress_tags t
          ON t.kind=p.kind AND t.profile_name=p.name
        WHERE t.id=?
      ''', [tag])).single;

  Future<int> skillXp(int cycle, int tag) async => (await db.rawQuery('''
        SELECT COALESCE(SUM(delta),0) AS xp FROM reward_ledger
        WHERE cycle_id=? AND asset='skill_xp' AND target_tag_id=?
      ''', [cycle, tag])).single['xp'] as int;

  test(
      'Root template creates a stable global skill before cycle; replay and unknown are safe',
      () async {
    final beforeCycles = await db.query('character_cycles');
    await expectLater(
        addSkillTemplate('unknown-template'), throwsFormatException);
    expect(await readSkillTemplateLinks(db), isEmpty);
    final root = await addSkillTemplate(_root);
    expect(await addSkillTemplate(_root), root);
    expect(await readSkillTemplateLinks(db), {_root: root});
    expect(await db.query('profile_entries'), hasLength(1));
    expect((await profileFor(root))['name'], skillTemplateById(_root)!.name);
    expect((await profileFor(root))['parent_skill'], isNull);
    expect((await profileFor(root))['baseline'], 0);
    await expectLater(addSkillTemplate(_leaf), throwsFormatException);
    expect(await db.query('profile_entries'), hasLength(1));
    expect(await db.query('character_cycles'), beforeCycles);
    expect(await db.query('reward_ledger'), isEmpty);
  });

  test('Manual same-name skill is not auto-linked or overwritten', () async {
    final name = skillTemplateById(_root)!.name;
    await addProfileEntry('skill', 'Своя группа', name, 0);
    final beforeProfile = await db.query('profile_entries');
    final beforeTags = await db.query('progress_tags');
    await expectLater(addSkillTemplate(_root), throwsFormatException);
    expect(await readSkillTemplateLinks(db), isEmpty);
    expect(await db.query('profile_entries'), beforeProfile);
    expect(await db.query('progress_tags'), beforeTags);
    expect(await db.query('reward_ledger'), isEmpty);
  });

  test('A binding failure rolls back the new configured skill and stable tag',
      () async {
    final beforeProfile = await db.query('profile_entries');
    final beforeTags = await db.query('progress_tags');
    await db.execute("""
      CREATE TRIGGER test_template_binding_failure BEFORE INSERT ON skill_template_links
      BEGIN SELECT RAISE(ABORT,'fixture association failure'); END
    """);
    await expectLater(
        addSkillTemplate(_root), throwsA(isA<DatabaseException>()));
    expect(await db.query('profile_entries'), beforeProfile);
    expect(await db.query('progress_tags'), beforeTags);
    expect(await readSkillTemplateLinks(db), isEmpty);
    expect(await db.query('reward_ledger'), isEmpty);
  });

  test(
      'Actual associated root at 400 XP unlocks a leaf only; old cycle progress cannot unlock a new one',
      () async {
    final root = await addSkillTemplate(_root);
    final rootName = (await profileFor(root))['name'] as String;
    final now = DateTime.now();
    final first = DateTime(now.year, now.month, now.day - 2);
    final second = DateTime(now.year, now.month, now.day - 1);
    final third = DateTime(now.year, now.month, now.day);
    final preview = await readCharacterState(at: first);
    final active = await startNewCharacter(
        expectedCycleId: preview.expectedCycleId,
        previewToken: preview.previewToken,
        baselines: {},
        at: first);
    expect(await readSkillTemplateLinks(db), {_root: root});
    expect(await skillXp(active, root), 0);
    final unrelated =
        await addProfileEntry('skill', 'Своя группа', 'Несвязанный навык', 0);
    final otherTag = unrelated['tag_id'] as int;
    final otherName = unrelated['name'] as String;

    Future<void> practice(
        DateTime date, String title, int xp, String skill) async {
      final day = dayKey(date);
      final activity = await createActivity(
          db,
          {
            'title': title,
            'habit': 1,
            'start_day': day,
            'interval_days': 1,
            'rank': 'F',
            'reward': xp,
            'reward_mode': 'manual',
            'skills': skill,
          },
          at: date);
      await setCompletion(db, activity, day, true, eventMinute: 0);
    }

    // Only actual ordinary habits in different civil days, no fake ledger
    // grants. No daily streak or cap is reached above the full-rate 150.
    await practice(first, 'Практика первая', 150, rootName);
    await practice(second, 'Практика вторая', 150, rootName);
    await practice(third, 'Практика третья', 99, rootName);
    await practice(third, 'Другая практика', 1, otherName);
    expect(await skillXp(active, root), 399);
    expect(await skillXp(active, otherTag), 1);
    await expectLater(addSkillTemplate(_leaf), throwsFormatException);
    expect(await readSkillTemplateLinks(db), {_root: root});

    await practice(third, 'Последняя практика', 1, rootName);
    expect(await skillXp(active, root), 400);
    final earnedBefore = await db.query('reward_ledger', orderBy: 'id');
    final leaf = await addSkillTemplate(_leaf);
    expect(await addSkillTemplate(_leaf), leaf);
    expect(skillTemplateById(_leaf)!.parentId, isNot(_root));
    expect((await profileFor(leaf))['parent_skill'], rootName);
    expect((await profileFor(leaf))['baseline'], 0);
    expect(await readSkillTemplateLinks(db), {_root: root, _leaf: leaf});
    expect(await db.query('reward_ledger', orderBy: 'id'), earnedBefore);
    await checkSkillTemplateLinksIn(db);

    // Synthetic future reset fixture only. Production still has no repeat
    // slow-cycle reset. Existing configured skills/links outlive the cycle.
    final next = await db.transaction((tx) async {
      await tx.update(
          'character_cycles',
          {
            'status': 'archived',
            'closed_at': now.millisecondsSinceEpoch,
            'closed_day': dayKey(now),
          },
          where: 'id=?',
          whereArgs: [active]);
      final id = await tx.insert('character_cycles', {
        'rule_version': 'slow_v2',
        'status': 'active',
        'started_at': now.millisecondsSinceEpoch,
        'start_day': dayKey(now),
      });
      await tx.insert('cycle_cutoffs',
          {'cycle_id': id, 'start_minute': now.hour * 60 + now.minute});
      return id;
    });
    expect(await skillXp(next, root), 0);
    expect(await skillXp(active, root), 400);
    expect(await addSkillTemplate(_leaf), leaf);
    expect(await addSkillTemplate(_root), root);
    await expectLater(addSkillTemplate(_otherLeaf), throwsFormatException);
    expect(await readSkillTemplateLinks(db), {_root: root, _leaf: leaf});
    expect(await db.query('reward_ledger', orderBy: 'id'), earnedBefore);
    await checkSkillTemplateLinksIn(db);
  });
}
