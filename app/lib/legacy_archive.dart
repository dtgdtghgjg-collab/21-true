import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'legacy_progress.dart';

// Capture the V1 content labels as they were shown before the balance reset.
// Later price, rank, skill or collection changes must not alter this archive.
const _legacyTrophies = <String, (String title, String rarity)>{
  'Первое выполненное дело': ('Карандаш хрониста', 'Обычный'),
  'Десять выполненных дел': ('Медная печать', 'Необычный'),
  'Сто выполненных дел': ('Атлас пути', 'Редкий'),
  'Первая цель по шагам': ('Карманный компас', 'Обычный'),
  'Первая фокус-сессия': ('Песочные часы', 'Обычный'),
  'Семь дней подряд': ('Семилучевая звезда', 'Редкий'),
};
const _legacyShopLabels = {
  'bookmark': 'Янтарная закладка',
  'lantern': 'Фонарь картографа',
  'ink': 'Серебряная чернильница',
};
const _legacyWinterStart = '2026-12-01';
const _legacyWinterEnd = '2027-02-28';
const _legacyWinterRewards = {
  3: 'Бирка полярной почты',
  7: 'Фонарь северной станции',
};

int _legacyTraitScore(int baseline, Map<String, int> history) {
  final earned = history.values.fold(0, (sum, xp) => sum + xp.clamp(0, 21));
  return (baseline + earned ~/ 21).clamp(0, 100);
}

String _legacySkillTier(int xp) => xp >= 63
    ? 'Мастер'
    : xp >= 21
        ? 'Практик'
        : 'Базовый';

List<Map<String, Object?>> _profileArchive(ActivityProgress p, bool skills) {
  final kind = skills ? 'skill' : 'trait';
  final field = skills ? 'skills' : 'traits';
  final configured = p.profile.where((row) => row['kind'] == kind);
  final names = {
    for (final row in configured) row['name'] as String,
    for (final key in p.tagHistory.keys)
      if (key.$1 == field) key.$2,
  };
  final result = <Map<String, Object?>>[];
  for (final name in names) {
    final row = configured.where((r) => r['name'] == name).firstOrNull;
    final history = p.tagHistory[(field, name)] ?? const <String, int>{};
    final xp = history.values.fold(0, (sum, value) => sum + value);
    final baseline = row?['baseline'] as int? ?? 0;
    result.add({
      'kind': kind,
      'name': name,
      'group': row?['group_name'] ?? 'Без группы',
      'parent': row?['parent_skill'],
      'configured': row != null,
      'baseline': baseline,
      'trainingXp': xp,
      if (skills) ...{
        'xp': xp,
        'tier': _legacySkillTier(xp),
      } else
        'displayedValue': _legacyTraitScore(baseline, history),
      'history': Map<String, int>.from(history),
    });
  }
  return result;
}

/// Build the sealed V1 character archive inside the caller's transaction.
/// The supplied cutoff is authoritative; no new cycle or reward is created here.
Future<Map<String, Object?>> buildLegacyArchiveSnapshot(
  DatabaseExecutor tx, {
  required int cycleId,
  required DateTime closedAt,
  DateTime? startedAt,
}) async {
  final localCutoff = closedAt.toLocal();
  final closedDay = dayKey(localCutoff);
  final p = await readLegacyProgressIn(tx, localCutoff, cutoffNow: closedAt);
  final traits = _profileArchive(p, false), skills = _profileArchive(p, true);
  final groups = <String, List<int>>{};
  for (final trait in traits) {
    final name = trait['group'] as String;
    if (name == 'Без группы') continue;
    (groups[name] ??= []).add(trait['displayedValue'] as int);
  }

  final activeDays = p.pesetaHistory.map((entry) => entry.day).toSet().toList()
    ..sort();
  final winterDays = activeDays
      .where((day) =>
          day.compareTo(_legacyWinterStart) >= 0 &&
          day.compareTo(_legacyWinterEnd) <= 0 &&
          day.compareTo(closedDay) <= 0)
      .toList();
  final inventory = <Map<String, Object?>>[
    for (final entry in _legacyTrophies.entries)
      if (p.milestones.containsKey(entry.key))
        {
          'itemKey': entry.key,
          'title': entry.value.$1,
          'rarity': entry.value.$2,
          'day': p.milestones[entry.key],
          'price': null,
          'kind': 'achievement',
        },
    for (final entry in _legacyWinterRewards.entries)
      if (winterDays.length >= entry.key)
        {
          'itemKey': 'winter2026/${entry.key}',
          'title': entry.value,
          'rarity': null,
          'day': winterDays[entry.key - 1],
          'price': null,
          'kind': 'seasonal',
        },
    for (final purchase in p.purchases)
      {
        'itemKey': purchase['item'],
        'title': _legacyShopLabels[purchase['item']] ?? purchase['item'],
        'rarity': null,
        'day': purchase['day'],
        'price': purchase['price'],
        'kind': 'purchase',
      },
  ];
  final room = await tx.query('room', orderBy: 'slot');
  final inventoryByKey = {
    for (final item in inventory) item['itemKey']: item,
  };
  final nextRank = p.nextRank;
  final earned = p.pesetaHistory.length;
  return {
    'format': '21-character-archive',
    'version': 1,
    'cycleId': cycleId,
    'ruleVersion': 1,
    'startedAt': startedAt?.millisecondsSinceEpoch,
    'closedAt': closedAt.millisecondsSinceEpoch,
    'closedDay': closedDay,
    'xp': p.xp,
    'level': p.level,
    'rank': p.rank,
    'levelXp': p.levelXp,
    'xpForNextLevel': ActivityProgress.xpPerLevel,
    'nextLevel': p.level + 1,
    'nextLevelXp': ActivityProgress.xpPerLevel - p.levelXp,
    'nextRank': nextRank == null
        ? null
        : {'name': nextRank.name, 'level': nextRank.level},
    'pesetasEarned': earned,
    'pesetasSpent': p.spent,
    'pesetasSpendable': p.pesetas,
    'pesetaDeficit': p.spent > earned ? p.spent - earned : 0,
    'isotretEarned': p.crystals,
    'isotretSpendable': p.crystals,
    'activities': p.activities,
    'goals': p.goals,
    'sessions': p.sessions,
    'streak': p.dailyStreakOn(localCutoff),
    'profile': p.profile,
    'traits': traits,
    'skills': skills,
    'traitGroups': [
      for (final g in groups.entries)
        {
          'name': g.key,
          'displayedValue': g.value.fold<int>(0, (a, b) => a + b) ~/ 5,
          'subtraits': g.value.length
        },
    ],
    'achievements': [
      for (final entry in p.milestones.entries)
        {'key': entry.key, 'title': entry.key, 'day': entry.value}
    ],
    'inventory': inventory,
    'room': [
      for (final row in room)
        {
          'slot': row['slot'],
          'itemKey': row['item'],
          'name': inventoryByKey[row['item']]?['title'],
        }
    ],
    // The displayed purchases are as-of cutoff, matching the previous screen.
    'purchases': p.purchases,
    'purchaseRecords': await tx.query('purchases', orderBy: 'day DESC,item'),
    'xpByDay': Map<String, int>.from(p.xpByDay),
    'tagHistory': [
      for (final entry in p.tagHistory.entries)
        {
          'field': entry.key.$1,
          'name': entry.key.$2,
          'history': Map<String, int>.from(entry.value)
        }
    ],
    'rewardHistory': [
      for (final row in p.rewardHistory)
        {
          'day': row.day,
          'reason': row.reason,
          'xp': row.xp,
          'isotret': row.crystals
        }
    ],
    'pesetaHistory': [
      for (final row in p.pesetaHistory)
        {'day': row.day, 'title': row.title, 'amount': 1}
    ],
    'activeDays': activeDays,
    'projectLinks': await tx.query('project_step_links', orderBy: 'step_id'),
    'projectStepHistory':
        await tx.query('project_step_history', orderBy: 'step_id'),
    'projects': await tx.query('projects', orderBy: 'id'),
    'projectSteps': await tx.query('project_steps', orderBy: 'id'),
    'projectBosses': await tx.query('project_boss', orderBy: 'project_id'),
  };
}
