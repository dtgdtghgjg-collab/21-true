import 'package:sqflite/sqflite.dart';

import 'skill_catalog.dart';

Future<Map<String, int>> readSkillTemplateLinks(DatabaseExecutor db,
        {String schema = 'main'}) async =>
    Map.unmodifiable({
      for (final row in await db.rawQuery(
          'SELECT template_id,tag_id FROM $schema.skill_template_links ORDER BY template_id'))
        row['template_id'] as String: row['tag_id'] as int
    });

Future<List<Map<String, Object?>>> _linkedSkills(
        DatabaseExecutor db, String schema) =>
    db.rawQuery('''
    SELECT l.template_id,l.tag_id,t.kind,t.profile_name,p.name AS configured_name,p.parent_skill
    FROM $schema.skill_template_links l
    LEFT JOIN $schema.progress_tags t ON t.id=l.tag_id
    LEFT JOIN $schema.profile_entries p ON p.kind=t.kind AND p.name=t.profile_name
    ORDER BY l.template_id
  ''');

void _validateLinks(List<Map<String, Object?>> rows) {
  final byTemplate = <String, Map<String, Object?>>{};
  final tags = <int>{};
  for (final row in rows) {
    final id = row['template_id'];
    final tag = row['tag_id'];
    if (id is! String ||
        skillTemplateById(id) == null ||
        tag is! int ||
        !tags.add(tag) ||
        byTemplate.containsKey(id) ||
        row['kind'] != 'skill' ||
        row['configured_name'] == null ||
        row['profile_name'] != row['configured_name']) {
      throw const FormatException(
          'Неизвестный либо неподходящий навык в связи шаблона.');
    }
    byTemplate[id] = row;
  }
  for (final entry in byTemplate.entries) {
    final template = skillTemplateById(entry.key)!;
    final row = entry.value;
    if (template.isRoot) {
      if (row['parent_skill'] != null) {
        throw const FormatException(
            'Корневой шаблон должен быть корневым навыком.');
      }
    } else {
      final root = byTemplate[template.rootId];
      if (root == null ||
          root['parent_skill'] != null ||
          row['parent_skill'] != root['profile_name']) {
        throw const FormatException(
            'Ветка шаблона должна быть связана с выбранным корнем категории.');
      }
    }
  }
}

/// Validate identities and exact configured parent relationships, not
/// current XP. A legitimately stored child may outlive a character cycle.
Future<void> checkSkillTemplateLinksIn(DatabaseExecutor db,
        {String schema = 'main'}) async =>
    _validateLinks(await _linkedSkills(db, schema));

/// Called only after an explicitly chosen template creates its configured
/// skill and stable tag in the caller's transaction. No manual/legacy
/// name matching, no XP or reward writes.
Future<void> linkSkillTemplateIn(
    DatabaseExecutor tx, String templateId, int tagId) async {
  if (skillTemplateById(templateId) == null) {
    throw const FormatException('Неизвестный шаблон навыка.');
  }
  final existing = await _linkedSkills(tx, 'main');
  if (existing
      .any((r) => r['template_id'] == templateId || r['tag_id'] == tagId)) {
    throw const FormatException('Шаблон или навык уже связан.');
  }
  final candidate = await tx.rawQuery('''
    SELECT t.id AS tag_id,t.kind,t.profile_name,p.name AS configured_name,p.parent_skill
    FROM progress_tags t LEFT JOIN profile_entries p ON p.kind=t.kind AND p.name=t.profile_name
    WHERE t.id=?
  ''', [tagId]);
  if (candidate.length != 1) {
    throw const FormatException('Настроенный навык не найден.');
  }
  // Validate before the insert, so a failed binding cannot leave a
  // dangling association even if validation is reused by future callers.
  _validateLinks([
    ...existing,
    {...candidate.single, 'template_id': templateId}
  ]);
  await tx.insert(
      'skill_template_links', {'template_id': templateId, 'tag_id': tagId});
}
