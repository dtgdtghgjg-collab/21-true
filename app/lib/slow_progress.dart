import 'package:sqflite/sqflite.dart';

import 'balance_rules.dart';
import 'journal.dart' show activityStreak, dayKey, openJournal;
import 'legacy_progress.dart';
import 'reward_reconciliation.dart';

class ActiveLedgerEntry {
  ActiveLedgerEntry(Map<String, Object?> row)
      : id = row['id'] as int,
        grantKey = row['grant_key'] as String,
        sourceId = row['source_id'] as int?,
        day = row['effective_day'] as String,
        recordedAt = row['recorded_at'] as int,
        asset = row['asset'] as String,
        targetTagId = row['target_tag_id'] as int?,
        delta = row['delta'] as int,
        entryType = row['entry_type'] as String,
        reason = row['reason'] as String;
  final int id, recordedAt, delta;
  final int? sourceId, targetTagId;
  final String grantKey, day, asset, entryType, reason;
}

const slowSkillTierNames = [
  'Базовый',
  'Ученик',
  'Практик',
  'Специалист',
  'Мастер'
];

String skillTierNameV2(int xp) => slowSkillTierNames[skillTierV2(xp)];

class ActiveTagProgress {
  ActiveTagProgress({
    required this.id,
    required this.kind,
    required this.name,
    required this.group,
    required this.parent,
    required this.configured,
    required this.baseline,
    required Map<String, int> history,
  }) : history = Map.unmodifiable(history);
  final int id, baseline;
  final RewardTagKind kind;
  final String name, group;
  final String? parent;
  final bool configured;
  final Map<String, int> history;
  int get xp => history.values.fold(0, (sum, amount) => sum + amount);
  int get displayedValue =>
      kind == RewardTagKind.trait ? traitScoreV2(baseline, xp) : xp;
  int get tier => skillTierV2(xp);
}

class SlowCharacterProgress extends ActivityProgress {
  SlowCharacterProgress({
    required this.cycleId,
    required this.startedAt,
    required this.startDay,
    required this.asOf,
  });
  final int cycleId, startedAt;
  final String startDay, asOf;
  final operations = <ActiveLedgerEntry>[];
  final tags = <ActiveTagProgress>[];
  final activeDays = <String>{}, dailyDays = <String>{};
  int earnedPesetaAmount = 0, spentPesetaAmount = 0, isotretAmount = 0;
  int get signedPesetas => earnedPesetaAmount - spentPesetaAmount;

  @override
  int get level => levelForXp(xp);
  @override
  int get levelXp => xp - xpAtLevel(level);
  @override
  String get rank => rankForLevel(level);
  @override
  ({String name, int level})? get nextRank {
    final index = rankRewards.keys.toList().indexOf(rank) + 1;
    return index >= rankRewards.length
        ? null
        : (name: rankRewards.keys.elementAt(index), level: 1 + index * 5);
  }

  @override
  int get pesetas => spendablePesetas(signedPesetas);
  @override
  int get spent => spentPesetaAmount;
  @override
  int get crystals => isotretAmount < 0 ? 0 : isotretAmount;
  @override
  int dailyStreakOn(DateTime day) => activityStreak(dailyDays, day, 1);
}

extension CharacterProgressView on ActivityProgress {
  SlowCharacterProgress? get slowProgress =>
      this is SlowCharacterProgress ? this as SlowCharacterProgress : null;
  bool get slowRules => slowProgress != null;
  int get levelCostXp =>
      slowRules ? xpForNextLevel(level) : ActivityProgress.xpPerLevel;
  int get earnedPesetas =>
      slowProgress?.earnedPesetaAmount ?? pesetaHistory.length;
  int get signedPesetaBalance =>
      slowProgress?.signedPesetas ?? earnedPesetas - spent;
  Iterable<String> get activityDays =>
      slowProgress?.activeDays ?? pesetaHistory.map((entry) => entry.day);
}

Future<SlowCharacterProgress> readSlowProgressIn(
    DatabaseExecutor tx, ActiveRewardFacts facts, DateTime day) async {
  final key = dayKey(day);
  final progress = SlowCharacterProgress(
      cycleId: facts.cycleId,
      startedAt: facts.startedAt,
      startDay: facts.startDay,
      asOf: key);
  final args = [facts.cycleId, key];
  final rows = await tx.query('reward_ledger',
      where: 'cycle_id=? AND effective_day<=?',
      whereArgs: args,
      orderBy: 'recorded_at DESC,id DESC');
  for (final row in rows) {
    progress.operations.add(ActiveLedgerEntry(row));
  }
  final byTag = <int, Map<String, int>>{};
  final achievements = <(String, String), int>{};
  for (final entry in progress.operations) {
    switch (entry.asset) {
      case 'xp':
        progress.xp += entry.delta;
        progress.xpByDay.update(entry.day, (xp) => xp + entry.delta,
            ifAbsent: () => entry.delta);
        progress.rewardHistory.add((
          day: entry.day,
          reason: entry.reason,
          xp: entry.delta,
          crystals: 0
        ));
      case 'peseta':
        if (entry.entryType == 'purchase') {
          progress.spentPesetaAmount -= entry.delta;
        } else {
          progress.earnedPesetaAmount += entry.delta;
          if (entry.delta > 0) {
            progress.pesetaHistory.add((day: entry.day, title: entry.reason));
          }
        }
      case 'isotret':
        progress.isotretAmount += entry.delta;
        progress.rewardHistory.add((
          day: entry.day,
          reason: entry.reason,
          xp: 0,
          crystals: entry.delta
        ));
        if (entry.grantKey.startsWith('achievement/')) {
          final name = entry.grantKey.substring('achievement/'.length);
          achievements.update((name, entry.day), (value) => value + entry.delta,
              ifAbsent: () => entry.delta);
        }
      case 'trait_xp':
      case 'skill_xp':
        final history = byTag.putIfAbsent(entry.targetTagId!, () => {});
        history.update(entry.day, (xp) => xp + entry.delta,
            ifAbsent: () => entry.delta);
    }
  }
  final unlocked = achievements.entries
      .where((entry) => entry.value > 0)
      .toList()
    ..sort((a, b) => a.key.$2.compareTo(b.key.$2));
  for (final entry in unlocked) {
    progress.milestones.putIfAbsent(entry.key.$1, () => entry.key.$2);
  }
  progress.purchases = await tx.query('cycle_purchases',
      where: 'cycle_id=? AND day<=?',
      whereArgs: args,
      orderBy: 'day DESC,item');

  for (final source
      in facts.ordinary.where((source) => source.day.compareTo(key) <= 0)) {
    progress.activities++;
    progress.activeDays.add(source.day);
    if (!source.habit) progress.dailyDays.add(source.day);
  }
  progress.goals = facts.goals
      .where((goal) => goal.reached && goal.day.compareTo(key) <= 0)
      .length;
  progress.sessions =
      facts.focus.where((source) => source.day.compareTo(key) <= 0).length;

  final tags = await tx.rawQuery('''
    SELECT t.id,t.kind,t.display_name,t.profile_name,p.name AS configured_name,
           p.group_name,p.parent_skill,b.value AS cycle_baseline
    FROM progress_tags t
    LEFT JOIN profile_entries p ON p.kind=t.kind AND p.name=t.profile_name
    LEFT JOIN character_baselines b ON b.cycle_id=? AND b.tag_id=t.id
    WHERE p.name IS NOT NULL OR t.id IN (
      SELECT target_tag_id FROM reward_ledger l
      WHERE l.cycle_id=? AND l.effective_day<=? AND l.target_tag_id IS NOT NULL
    )
    ORDER BY p.group_name,t.display_name,t.id
  ''', [facts.cycleId, facts.cycleId, key]);
  for (final row in tags) {
    final id = row['id'] as int;
    final kind = RewardTagKind.values.byName(row['kind'] as String);
    final configured = row['configured_name'] != null;
    final name = (row['configured_name'] ?? row['display_name']) as String;
    final group = row['group_name'] as String? ?? 'Без группы';
    final baseline = row['cycle_baseline'] as int?;
    if (kind == RewardTagKind.trait && configured && baseline == null) {
      throw StateError(
          'Отсутствует выбранное начальное значение характеристики');
    }
    final history = byTag[id] ?? const <String, int>{};
    final tag = ActiveTagProgress(
        id: id,
        kind: kind,
        name: name,
        group: group,
        parent: row['parent_skill'] as String?,
        configured: configured,
        baseline: baseline ?? 0,
        history: history);
    progress.tags.add(tag);
    if (configured) {
      progress.profile.add({
        'tag_id': id,
        'kind': kind.name,
        'name': name,
        'group_name': group,
        'parent_skill': tag.parent,
        'baseline': tag.baseline,
      });
    }
    // Compatibility for older links; the active development view uses IDs.
    final field = kind == RewardTagKind.trait ? 'traits' : 'skills';
    final totals =
        kind == RewardTagKind.trait ? progress.traits : progress.skills;
    totals.update(name, (xp) => xp + tag.xp, ifAbsent: () => tag.xp);
    final combined = progress.tagHistory.putIfAbsent((field, name), () => {});
    for (final entry in history.entries) {
      combined.update(entry.key, (xp) => xp + entry.value,
          ifAbsent: () => entry.value);
    }
  }
  return progress;
}

Future<SlowCharacterProgress?> readCurrentSlowProgress(DateTime day) async {
  final db = await openJournal();
  return db.transaction((tx) async {
    final facts = await reconcileRewardFactsIn(tx);
    return facts == null ? null : readSlowProgressIn(tx, facts, day);
  });
}

// Known present content labels only. The old archive has its own frozen labels.
const _trophyLabels = <String, (String, String)>{
  'Первое выполненное дело': ('Карандаш хрониста', 'Обычный'),
  'Десять выполненных дел': ('Медная печать', 'Необычный'),
  'Сто выполненных дел': ('Атлас пути', 'Редкий'),
  'Первая цель по шагам': ('Карманный компас', 'Обычный'),
  'Первая фокус-сессия': ('Песочные часы', 'Обычный'),
  'Семь дней подряд': ('Семилучевая звезда', 'Редкий'),
};
const _shopLabels = {
  'bookmark': 'Янтарная закладка',
  'lantern': 'Фонарь картографа',
  'ink': 'Серебряная чернильница',
};
const _winterRewards = {
  3: 'Бирка полярной почты',
  7: 'Фонарь северной станции'
};

/// An active-cycle preview inside the caller's transaction, not an archive
/// operation or an authorization to activate/reset a character.
Future<Map<String, Object?>> buildSlowCycleSnapshotIn(
  DatabaseExecutor tx, {
  required int cycleId,
  required DateTime at,
}) async {
  final facts = await reconcileRewardFactsIn(tx, at: at);
  if (facts == null || facts.cycleId != cycleId) {
    throw StateError('Not the active slow character');
  }
  final p = await readSlowProgressIn(tx, facts, at.toLocal());
  final days = p.activeDays.toList()..sort();
  final winter = days
      .where((day) =>
          day.compareTo('2026-12-01') >= 0 && day.compareTo('2027-02-28') <= 0)
      .toList();
  final inventory = <Map<String, Object?>>[
    for (final trophy in _trophyLabels.entries)
      if (p.milestones.containsKey(trophy.key))
        {
          'itemKey': trophy.key,
          'title': trophy.value.$1,
          'rarity': trophy.value.$2,
          'day': p.milestones[trophy.key],
          'price': null,
          'kind': 'achievement',
        },
    for (final reward in _winterRewards.entries)
      if (winter.length >= reward.key)
        {
          'itemKey': 'winter2026/${reward.key}',
          'title': reward.value,
          'rarity': null,
          'day': winter[reward.key - 1],
          'price': null,
          'kind': 'seasonal',
        },
    for (final purchase in p.purchases)
      {
        'itemKey': purchase['item'],
        'title': _shopLabels[purchase['item']] ?? purchase['item'],
        'rarity': null,
        'day': purchase['day'],
        'price': purchase['price'],
        'kind': 'purchase',
      }
  ];
  final room = await tx.query('cycle_room',
      where: 'cycle_id=?', whereArgs: [cycleId], orderBy: 'slot');
  final byKey = {for (final item in inventory) item['itemKey']: item};
  Map<String, Object?> tagRow(ActiveTagProgress tag) => {
        'tagId': tag.id,
        'kind': tag.kind.name,
        'name': tag.name,
        'group': tag.group,
        'parent': tag.parent,
        'configured': tag.configured,
        'baseline': tag.baseline,
        'trainingXp': tag.xp,
        if (tag.kind == RewardTagKind.trait)
          'displayedValue': tag.displayedValue
        else ...{
          'xp': tag.xp,
          'tierIndex': tag.tier,
          'tier': skillTierNameV2(tag.xp)
        },
        'history': tag.history,
      };
  final traits =
      p.tags.where((tag) => tag.kind == RewardTagKind.trait).toList();
  final skills =
      p.tags.where((tag) => tag.kind == RewardTagKind.skill).toList();
  final groups = <String, List<int>>{};
  for (final trait in traits) {
    if (trait.group != 'Без группы') {
      (groups[trait.group] ??= []).add(trait.displayedValue);
    }
  }
  final nextRank = p.nextRank;
  return {
    'format': '21-character-snapshot',
    'version': 1,
    'cycleId': cycleId,
    'ruleVersion': 'slow_v2',
    'startedAt': facts.startedAt,
    'startDay': facts.startDay,
    'closedAt': null,
    'closedDay': null,
    'xp': p.xp,
    'level': p.level,
    'rank': p.rank,
    'levelXp': p.levelXp,
    'xpForNextLevel': p.levelCostXp,
    'nextLevel': p.level + 1,
    'nextLevelXp': p.levelCostXp - p.levelXp,
    'nextRank': nextRank == null
        ? null
        : {'name': nextRank.name, 'level': nextRank.level},
    'pesetasEarned': p.earnedPesetaAmount,
    'pesetasSpent': p.spentPesetaAmount,
    'pesetasSpendable': p.pesetas,
    'pesetaDeficit': pesetaDeficit(p.signedPesetas),
    'isotretEarned': p.isotretAmount,
    'isotretSpendable': p.crystals,
    'activities': p.activities,
    'goals': p.goals,
    'sessions': p.sessions,
    'streak': p.dailyStreakOn(at.toLocal()),
    'profile': p.profile,
    'traits': traits.map(tagRow).toList(),
    'skills': skills.map(tagRow).toList(),
    'traitGroups': [
      for (final group in groups.entries)
        {
          'name': group.key,
          'displayedValue': group.value.fold<int>(0, (a, b) => a + b) ~/ 5,
          'subtraits': group.value.length
        }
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
          'name': byKey[row['item']]?['title']
        }
    ],
    'purchases': p.purchases,
    'purchaseRecords': p.purchases,
    'xpByDay': p.xpByDay,
    'tagHistory': [
      for (final tag in p.tags)
        {
          'tagId': tag.id,
          'field': tag.kind == RewardTagKind.trait ? 'traits' : 'skills',
          'name': tag.name,
          'history': tag.history
        }
    ],
    'rewardHistory': [
      for (final entry in p.operations)
        if (entry.asset == 'xp' || entry.asset == 'isotret')
          {
            'day': entry.day,
            'recordedAt': entry.recordedAt,
            'reason': entry.reason,
            'xp': entry.asset == 'xp' ? entry.delta : 0,
            'isotret': entry.asset == 'isotret' ? entry.delta : 0
          }
    ],
    'pesetaHistory': [
      for (final entry in p.operations)
        if (entry.asset == 'peseta')
          {
            'day': entry.day,
            'recordedAt': entry.recordedAt,
            'title': entry.reason,
            'amount': entry.delta,
            'entryType': entry.entryType
          }
    ],
    'activeDays': days,
  };
}
