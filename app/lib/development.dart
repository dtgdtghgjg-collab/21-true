import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'balance_rules.dart';
import 'character_cycle_service.dart' show registerProfileTagIn;
import 'reward_sources.dart' show hasActiveSlowCycle;

typedef ProfileEntryCreation = ({
  Map<String, Object?> entry,
  int tagId,
  bool activeSlow,
});

({String group, String name}) _validateProfileEntry(
    String kind, String group, String name, int baseline) {
  group = group.trim();
  name = name.trim();
  if (!['trait', 'skill'].contains(kind) ||
      group.isEmpty ||
      name.isEmpty ||
      name.contains(',') ||
      baseline < 0 ||
      baseline > 100) {
    throw const FormatException(
        'Проверь название, группу и начальное значение.');
  }
  return (group: group, name: name);
}

// Public manual-entry API stays unchanged, including the legacy return shape.
Future<Map<String, Object?>> addProfileEntry(
    String kind, String group, String name, int baseline,
    {String? parentSkill}) async {
  _validateProfileEntry(kind, group, name, baseline);
  final db = await openJournal();
  final result = await db.transaction((tx) => addProfileEntryIn(
      tx, kind, group, name, baseline,
      parentSkill: parentSkill));
  return result.activeSlow
      ? {...result.entry, 'tag_id': result.tagId}
      : result.entry;
}

/// Create and register an actual configured entry in the caller's existing
/// transaction. Its tag ID is available in every cycle without starting a
/// nested transaction or changing the manual API.
Future<ProfileEntryCreation> addProfileEntryIn(
    DatabaseExecutor tx, String kind, String group, String name, int baseline,
    {String? parentSkill}) async {
  final normalized = _validateProfileEntry(kind, group, name, baseline);
  group = normalized.group;
  name = normalized.name;
  final rows =
      await tx.query('profile_entries', where: 'kind=?', whereArgs: [kind]);
  if (rows
      .any((r) => (r['name'] as String).toLowerCase() == name.toLowerCase())) {
    throw const FormatException('Это название уже есть в профиле.');
  }
  final members = rows.where(
      (r) => (r['group_name'] as String).toLowerCase() == group.toLowerCase());
  if (parentSkill != null &&
      (kind != 'skill' ||
          !rows.any(
              (r) => r['name'] == parentSkill && r['parent_skill'] == null))) {
    throw const FormatException('Выбери основной навык из профиля.');
  }
  final activeSlow = await hasActiveSlowCycle(tx);
  if (activeSlow && parentSkill != null) {
    final earned = (await tx.rawQuery('''
      SELECT coalesce(sum(l.delta),0) AS xp
      FROM reward_ledger l JOIN character_cycles c ON c.id=l.cycle_id
      JOIN progress_tags t ON t.id=l.target_tag_id
      WHERE c.status='active' AND c.rule_version='slow_v2'
        AND l.asset='skill_xp' AND t.kind='skill' AND t.profile_name=?
    ''', [parentSkill])).single['xp'] as int;
    if (earned < skillThresholds[1]) {
      throw const FormatException(
          'Специализация доступна с уровня Практик (400 XP).');
    }
  }
  if (kind == 'trait' && members.length >= 5) {
    throw const FormatException('У характеристики уже пять составляющих.');
  }
  final entry = {
    'kind': kind,
    'name': name,
    'group_name': members.firstOrNull?['group_name'] ?? group,
    'baseline': kind == 'trait' ? baseline : 0,
    'parent_skill': parentSkill
  };
  await tx.insert('profile_entries', entry);
  final tagId = await registerProfileTagIn(tx, kind, name, baseline);
  return (entry: entry, tagId: tagId, activeSlow: activeSlow);
}

int traitScore(int baseline, Map<String, int> history) {
  final earned = history.values.fold(0, (sum, xp) => sum + xp.clamp(0, 21));
  return (baseline + earned ~/ 21).clamp(0, 100);
}

String skillTier(int xp) => xp >= 63
    ? 'Мастер'
    : xp >= 21
        ? 'Практик'
        : 'Базовый';
