import 'package:sqflite/sqflite.dart';

import 'balance_rules.dart' show skillThresholds;
import 'development.dart' show addProfileEntryIn;
import 'journal.dart' show openJournal;
import 'reward_sources.dart' show hasActiveSlowCycle;
import 'skill_catalog.dart';
import 'skill_template_links.dart';

/// Explicitly configure one approved catalog template. The persisted skill
/// and its stable global association are atomic, never inferred from names.
/// A replay returns the same existing tag even after a character cutover.
Future<int> addSkillTemplate(String templateId) async {
  final template = skillTemplateById(templateId);
  if (template == null) {
    throw const FormatException('Неизвестный шаблон навыка.');
  }
  final db = await openJournal();
  return db.transaction((tx) => _addSkillTemplateIn(tx, template));
}

Future<int> _addSkillTemplateIn(
    DatabaseExecutor tx, SkillTemplate template) async {
  final links = await readSkillTemplateLinks(tx);
  final existing = links[template.id];
  if (existing != null) {
    // Persisted configured children survive the reset of earned cycle XP.
    // Replaying is not a new unlock, nor an excuse to relink by title.
    await checkSkillTemplateLinksIn(tx);
    return existing;
  }

  final root = skillTemplateById(template.rootId);
  if (root == null || !root.isRoot || root.category != template.category) {
    throw const FormatException('Корень категории шаблона не найден.');
  }

  var group = root.name;
  String? parentSkill;
  if (!template.isRoot) {
    // Every non-root taxonomy node has the same actual category-root
    // prerequisite. The taxonomy's intermediate parent is descriptive only.
    if (!await hasActiveSlowCycle(tx)) {
      throw const FormatException(
          'Специализации шаблонов доступны новому персонажу после уровня Практик (400 XP).');
    }
    final rootTagId = links[root.id];
    if (rootTagId == null) {
      throw const FormatException(
          'Сначала добавь корневой шаблон этой категории.');
    }
    final rows = await tx.rawQuery('''
      SELECT t.id,p.name,p.group_name,
        COALESCE(SUM(l.delta),0) AS xp
      FROM progress_tags t
      JOIN profile_entries p ON p.kind=t.kind AND p.name=t.profile_name
      JOIN character_cycles c ON c.status='active' AND c.rule_version='slow_v2'
      LEFT JOIN reward_ledger l ON l.cycle_id=c.id AND l.target_tag_id=t.id
        AND l.asset='skill_xp'
      WHERE t.id=? AND t.kind='skill' AND p.parent_skill IS NULL
      GROUP BY t.id,p.name,p.group_name
    ''', [rootTagId]);
    if (rows.length != 1) {
      throw const FormatException('Связанный корневой навык не настроен.');
    }
    final actualRoot = rows.single;
    if ((actualRoot['xp'] as int) < skillThresholds[1]) {
      throw const FormatException(
          'Связанный корневой навык должен достичь уровня Практик (400 XP).');
    }
    parentSkill = actualRoot['name'] as String;
    group = actualRoot['group_name'] as String;
  }

  // Existing manually named skills are not automatically linked. The
  // ordinary configured-entry duplicate check rejects them and rolls back.
  final created = await addProfileEntryIn(tx, 'skill', group, template.name, 0,
      parentSkill: parentSkill);
  await linkSkillTemplateIn(tx, template.id, created.tagId);
  return created.tagId;
}
