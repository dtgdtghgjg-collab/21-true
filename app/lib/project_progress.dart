import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'boss_image.dart' show isValidBossImage;
import 'balance_rules.dart' show rankRewards, rankReward, xpReward;
import 'reward_sources.dart' show bindBossSource;
import 'reward_reconciliation.dart' show reconcileRewards;

// A live step has one source of truth. Won projects use their frozen snapshot.
const _steps = '''
SELECT s.id,s.project_id,s.title,
  CASE WHEN p.won_on IS NOT NULL OR l.step_id IS NULL THEN s.done
       WHEN c.day IS NOT NULL AND c.day<=?1 THEN 1 ELSE 0 END AS done,
  l.activity_id,l.day AS linked_day,
  CASE
    WHEN vn.activity_title IS NOT NULL THEN vn.activity_title
    WHEN p.won_on IS NOT NULL AND d.title IS NOT NULL AND EXISTS (
      SELECT 1 FROM completion_changes ch JOIN completion_change_details cd ON cd.change_id=ch.id
      WHERE ch.activity_id=l.activity_id AND (ch.old_day=l.day OR ch.new_day=l.day)
        AND cd.title<>d.title)
      THEN COALESCE(r.title,a.title) || ' (название в прошлом неизвестно)'
    WHEN d.title IS NOT NULL THEN d.title
    WHEN l.step_id IS NOT NULL AND p.won_on IS NOT NULL THEN COALESCE(
      (SELECT CASE WHEN COUNT(DISTINCT cd.title)=1 THEN MIN(cd.title) END
       FROM completion_changes ch JOIN completion_change_details cd ON cd.change_id=ch.id
       WHERE ch.activity_id=l.activity_id AND (ch.old_day=l.day OR ch.new_day=l.day)),
      COALESCE(r.title,a.title) || ' (название в прошлом неизвестно)')
    ELSE COALESCE(r.title,a.title)
  END AS activity_title,
  vn.provenance AS victory_name_provenance,
  CASE WHEN l.step_id IS NULL THEN h.day END AS manual_day
FROM project_steps s JOIN projects p ON p.id=s.project_id
LEFT JOIN project_step_links l ON l.step_id=s.id
LEFT JOIN project_step_history h ON h.step_id=s.id
LEFT JOIN activities a ON a.id=l.activity_id
LEFT JOIN completions c ON c.activity_id=l.activity_id AND c.day=l.day
LEFT JOIN completion_details d ON d.activity_id=l.activity_id AND d.day=l.day
LEFT JOIN project_step_victory_names vn ON vn.step_id=s.id
LEFT JOIN activity_revisions r ON r.id=(
  SELECT x.id FROM activity_revisions x WHERE x.activity_id=l.activity_id
    AND (x.effective_day IS NULL OR x.effective_day<=l.day)
  ORDER BY x.effective_day DESC,x.id DESC LIMIT 1)

''';

Future<List<Map<String, Object?>>> projectSteps(
        DatabaseExecutor db, DateTime at) =>
    db.rawQuery('$_steps ORDER BY s.project_id,s.id', [dayKey(at)]);

Future<List<Map<String, Object?>>> projectLinkChoices(
        DatabaseExecutor db, DateTime date) =>
    db.rawQuery(
        'SELECT id,title,done FROM ($activitiesForDay) '
        'WHERE habit=0 AND paused=0 ORDER BY title,id',
        [dayKey(date)]);

Future<bool> setProjectLink(
        Database db, int step, int? activity, DateTime date, DateTime at) =>
    db.transaction((tx) async {
      final today = dayKey(at), key = dayKey(date);
      final projects = await tx.rawQuery(
          'SELECT p.id,p.deadline FROM projects p JOIN project_steps s '
          'ON s.project_id=p.id WHERE s.id=? AND p.won_on IS NULL AND p.deadline>=?',
          [step, today]);
      if (projects.isEmpty) return false;
      if (activity == null) {
        await tx.delete('project_step_links',
            where: 'step_id=?', whereArgs: [step]);
        return true;
      }
      if (key.compareTo(projects.single['deadline'] as String) > 0) {
        return false;
      }
      final choices = await projectLinkChoices(tx, date);
      if (!choices.any((row) => row['id'] == activity)) return false;
      final duplicates = await tx.rawQuery(
          'SELECT 1 FROM project_step_links l JOIN project_steps s ON s.id=l.step_id '
          'WHERE s.project_id=? AND l.step_id<>? AND l.activity_id=? AND l.day=? LIMIT 1',
          [projects.single['id'], step, activity, key]);
      if (duplicates.isNotEmpty) return false;
      await tx.insert('project_step_links',
          {'step_id': step, 'activity_id': activity, 'day': key},
          conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    });

Future<bool> markManualProjectStep(
        Database db, int step, bool checked, DateTime at) =>
    db.transaction((tx) async {
      final day = dayKey(at);
      final changed = await tx.rawUpdate('''
    UPDATE project_steps SET done=? WHERE id=? AND done<>?
      AND NOT EXISTS(SELECT 1 FROM project_step_links l WHERE l.step_id=project_steps.id)
      AND EXISTS(SELECT 1 FROM projects p WHERE p.id=project_steps.project_id
        AND p.won_on IS NULL AND p.deadline>=?)
    ''', [checked ? 1 : 0, step, checked ? 1 : 0, day]);
      if (changed != 1) return false;
      if (checked) {
        await tx.insert('project_step_history', {'step_id': step, 'day': day},
            conflictAlgorithm: ConflictAlgorithm.replace);
      } else {
        await tx.delete('project_step_history',
            where: 'step_id=?', whereArgs: [step]);
      }
      return true;
    });

Future<Map<String, Object?>?> activeSlowProjectCycle(
        DatabaseExecutor db) async =>
    (await db.query('character_cycles',
            where: "status='active' AND rule_version='slow_v2'"))
        .singleOrNull;

Future<bool> setProjectRank(
    Database db, int id, String rank, DateTime at) async {
  if (!rankRewards.containsKey(rank)) {
    throw const FormatException('Выбери ранг F–R.');
  }
  return db.transaction((tx) async {
    if (await activeSlowProjectCycle(tx) == null) return false;
    final eligible = await tx.query('projects',
        columns: ['id'],
        where: 'id=? AND won_on IS NULL AND deadline>=?',
        whereArgs: [id, dayKey(at)]);
    if (eligible.isEmpty) return false;
    await tx.insert('project_reward_ranks', {'project_id': id, 'rank': rank},
        conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  });
}

Future<bool> finishProject(Database db, int id, DateTime date, String memory,
        {String? expectedRank, int? expectedCycleId}) =>
    db.transaction((tx) async {
      final day = dayKey(date);
      final slow = await activeSlowProjectCycle(tx);
      final rank = (await tx.query('project_reward_ranks',
              columns: ['rank'], where: 'project_id=?', whereArgs: [id]))
          .singleOrNull?['rank'] as String?;
      if (expectedCycleId != null && slow?['id'] != expectedCycleId) {
        return false;
      }
      if (expectedRank != null && rank != expectedRank) return false;
      if (slow != null &&
          (rank == null || day.compareTo(slow['start_day'] as String) < 0)) {
        return false;
      }
      final result = await tx.rawQuery(
          'SELECT COUNT(*) AS total, '
          'COALESCE(SUM(done),0) AS checked FROM ($_steps) WHERE project_id=?2',
          [day, id]);
      if (result.single['total'] == 0 ||
          result.single['checked'] != result.single['total']) {
        return false;
      }
      final evidence = await tx.rawQuery('''
        SELECT l.step_id,d.title AS activity_title,d.provenance
        FROM project_step_links l JOIN project_steps s ON s.id=l.step_id
        JOIN completion_details d ON d.activity_id=l.activity_id AND d.day=l.day
        WHERE s.project_id=?
      ''', [id]);
      final changed = await tx.rawUpdate(
          'UPDATE projects SET won_on=?,memory=? WHERE id=? AND won_on IS NULL AND deadline>=?',
          [day, memory.trim(), id, day]);
      if (changed != 1) return false;
      await tx.rawInsert('''
    INSERT OR REPLACE INTO project_step_history(step_id,day)
    SELECT l.step_id,l.day FROM project_step_links l JOIN project_steps s
      ON s.id=l.step_id WHERE s.project_id=?
    ''', [id]);
      await tx.update('project_steps', {'done': 1},
          where: 'project_id=?', whereArgs: [id]);
      await tx.insert('project_victory_details',
          {'project_id': id, 'confirmed_at': date.millisecondsSinceEpoch});
      for (final row in evidence) {
        final title = row['activity_title'] as String?;
        if (title != null && title.trim().isNotEmpty) {
          await tx.insert('project_step_victory_names', {
            'step_id': row['step_id'],
            'activity_title': title,
            'provenance': row['provenance']
          });
        }
      }
      if (slow != null) {
        final selectedRank = rank!;
        final source = await bindBossSource(tx, id, selectedRank, at: date);
        await reconcileRewards(tx, at: date);
        final totals = (await tx.rawQuery('''
          SELECT COALESCE(SUM(CASE WHEN asset='xp' THEN delta ELSE 0 END),0) AS xp,
            COALESCE(SUM(CASE WHEN asset='peseta' THEN delta ELSE 0 END),0) AS pesetas
          FROM reward_ledger WHERE source_id=? AND entry_type='award' AND cycle_id=?
        ''', [source, slow['id']])).single;
        final expected = xpReward(rankReward(selectedRank));
        if (totals['xp'] != expected.xp ||
            totals['pesetas'] != expected.pesetas) {
          throw StateError('Награда босса не записалась');
        }
      }
      return true;
    });

Future<bool> setProjectBossImage(
    Database db, int projectId, String? image, DateTime at) async {
  if (image != null && !await isValidBossImage(image)) {
    throw const FormatException('Не удалось проверить изображение босса.');
  }
  return db.transaction((tx) async {
    final eligible = await tx.query('projects',
        columns: ['id'],
        where: 'id=? AND won_on IS NULL AND deadline>=?',
        whereArgs: [projectId, dayKey(at)]);
    if (eligible.isEmpty) return false;
    if (image == null) {
      await tx.delete('project_boss_images',
          where: 'project_id=?', whereArgs: [projectId]);
    } else {
      await tx.insert('project_boss_images',
          {'project_id': projectId, 'image_base64': image},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    return true;
  });
}

int projectHp(int total, int remaining, bool bonus, bool won) =>
    won ? 0 : (remaining + 1 - (bonus ? 2 : 0)).clamp(1, total + 1);

// Only events with an actual stored date appear here. Legacy manual steps have
// no date; never invent one. The progress shown is explicitly the current one.
Future<List<Map<String, Object?>>> calendarProjects(
    DatabaseExecutor db, DateTime date, DateTime at) async {
  final day = dayKey(date);
  return db.rawQuery('''
    WITH steps AS ($_steps)
    SELECT p.id,p.title,p.deadline,p.won_on,p.memory,
      COUNT(s.id) AS total,COALESCE(SUM(1-s.done),0) AS remaining,
      COALESCE(b.done,0) AS bonus_done
    FROM projects p LEFT JOIN steps s ON s.project_id=p.id
    LEFT JOIN project_boss b ON b.project_id=p.id
    WHERE p.deadline=?2 OR p.won_on=?2 OR EXISTS (
      SELECT 1 FROM project_steps x JOIN project_step_links l ON l.step_id=x.id
      WHERE x.project_id=p.id AND l.day=?2) OR EXISTS (
      SELECT 1 FROM steps x WHERE x.project_id=p.id AND x.manual_day=?2)
    GROUP BY p.id ORDER BY p.title,p.id
    ''', [dayKey(at), day]);
}

Future<List<Map<String, Object?>>> calendarProjectSteps(
        DatabaseExecutor db, DateTime date, DateTime at) =>
    db.rawQuery(
        'SELECT * FROM ($_steps) WHERE linked_day=?2 OR manual_day=?2 ORDER BY project_id,id',
        [dayKey(at), dayKey(date)]);
