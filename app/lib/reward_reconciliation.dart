import 'package:sqflite/sqflite.dart';

import 'balance_rules.dart';

typedef _GrantKey = ({
  String grantKey,
  int? sourceId,
  String day,
  String asset,
  int? targetTagId,
});

typedef _Grant = ({int amount, String reason});

String _dayKey(DateTime date) => date.toIso8601String().split('T').first;

class ActiveRewardFacts {
  ActiveRewardFacts({
    required this.cycleId,
    required this.startDay,
    required this.startedAt,
    required this.at,
    required List<OrdinaryRewardSource> ordinary,
    required List<FocusRewardSource> focus,
    required List<GoalRewardSource> goals,
    required List<BossRewardSource> bosses,
  })  : ordinary = List.unmodifiable(ordinary),
        focus = List.unmodifiable(focus),
        goals = List.unmodifiable(goals),
        bosses = List.unmodifiable(bosses);

  final int cycleId, startedAt;
  final String startDay;
  final DateTime at;
  final List<OrdinaryRewardSource> ordinary;
  final List<FocusRewardSource> focus;
  final List<GoalRewardSource> goals;
  final List<BossRewardSource> bosses;
}

/// Reconcile the active slow character inside the caller's database transaction.
/// The ledger is append-only: changes to a fact produce signed compensations,
/// never rewrites of earlier awards or purchases. Archived/pending cycles are
/// deliberately ignored.
Future<void> reconcileRewards(DatabaseExecutor tx, {DateTime? at}) async {
  await reconcileRewardFactsIn(tx, at: at);
}

// Read the exact fact eligibility used by reconciliation, not a second,
// potentially divergent set of queries for progress/achievement statistics.
Future<ActiveRewardFacts?> reconcileRewardFactsIn(DatabaseExecutor tx,
    {DateTime? at}) async {
  final time = at ?? DateTime.now();
  final today = _dayKey(time.toLocal());
  final cycles = await tx.query('character_cycles',
      where: "status='active' AND rule_version='slow_v2'");
  if (cycles.isEmpty) return null;
  final cycle = cycles.single, cycleId = cycle['id'] as int;
  final startDay = cycle['start_day'] as String;
  final startedAt = cycle['started_at'] as int;
  final cutoffs = await tx
      .query('cycle_cutoffs', where: 'cycle_id=?', whereArgs: [cycleId]);
  final cutoffMinute = cutoffs.singleOrNull?['start_minute'] as int?;

  final desired = <_GrantKey, _Grant>{};
  void add(String key, int? sourceId, String day, String asset, int? tagId,
      int amount, String reason) {
    if (amount == 0) return;
    if (amount < 0) throw StateError('Desired reward cannot be negative');
    final identity = (
      grantKey: key,
      sourceId: sourceId,
      day: day,
      asset: asset,
      targetTagId: tagId
    );
    if (desired.containsKey(identity)) {
      throw StateError('Duplicate desired grant');
    }
    desired[identity] = (amount: amount, reason: reason);
  }

  void addReward(String key, int? sourceId, String day, RewardAmounts amounts,
      String reason) {
    add(key, sourceId, day, 'xp', null, amounts.xp, reason);
    add(key, sourceId, day, 'peseta', null, amounts.pesetas, reason);
    add(key, sourceId, day, 'isotret', null, amounts.isotret, reason);
  }

  final tagsBySource = <int, List<RewardTag>>{};
  for (final tag in await tx.rawQuery('''
      SELECT st.source_id,st.tag_id,t.kind
      FROM source_tags st JOIN progress_tags t ON t.id=st.tag_id
      JOIN reward_sources s ON s.id=st.source_id
      WHERE s.cycle_id=? AND s.rule_version='slow_v2' AND s.active=1
    ''', [cycleId])) {
    final id = tag['source_id'] as int;
    (tagsBySource[id] ??= []).add(RewardTag(tag['tag_id'] as int,
        RewardTagKind.values.byName(tag['kind'] as String)));
  }

  final ordinary = <OrdinaryRewardSource>[];
  final activityTitles = <int, String>{};
  for (final row in await tx.rawQuery('''
      SELECT s.id AS source_id,s.event_day,d.family_key,d.title,d.habit,
        d.rank,d.base_xp,cmeta.event_minute
      FROM reward_sources s
      JOIN activity_source_details d ON d.source_id=s.id
      JOIN completion_source_links l ON l.source_id=s.id
      JOIN completions c ON c.activity_id=l.activity_id AND c.day=l.day
      JOIN activity_day_claims claim ON claim.activity_id=l.activity_id AND claim.day=l.day
      LEFT JOIN completion_details cmeta ON cmeta.activity_id=l.activity_id AND cmeta.day=l.day
      WHERE s.kind='activity' AND s.cycle_id=? AND s.rule_version='slow_v2'
        AND s.active=1 AND d.awardable=1 AND s.event_day=l.day
        AND d.activity_id=l.activity_id AND claim.owner_cycle_id=s.cycle_id
        AND claim.last_source_id=s.id AND s.event_day BETWEEN ? AND ?
    ''', [cycleId, startDay, today])) {
    final id = row['source_id'] as int, day = row['event_day'] as String;
    final eventMinute = row['event_minute'] as int?;
    // The reset day has a local minute boundary. An unknown old time is not
    // invented here; the permanent claim determines ownership.
    if (day == startDay &&
        cutoffMinute != null &&
        eventMinute != null &&
        eventMinute < cutoffMinute) {
      continue;
    }
    activityTitles[id] = row['title'] as String;
    ordinary.add(OrdinaryRewardSource(
        id: id,
        day: day,
        family: row['family_key'] as String,
        rank: row['rank'] as String,
        // Use the captured numerical base, even for rank-derived rules.
        manualXp: row['base_xp'] as int,
        habit: row['habit'] == 1,
        tags: tagsBySource[id] ?? const []));
  }

  final ordinaryAwards = calculateOrdinaryRewards(ordinary);
  for (final award in ordinaryAwards) {
    final key = 'activity/${award.sourceId}';
    final reason = activityTitles[award.sourceId]!;
    addReward(key, award.sourceId, award.day, award.reward, reason);
    for (final allocation in award.allocations) {
      add(
          key,
          award.sourceId,
          award.day,
          allocation.kind == RewardTagKind.trait ? 'trait_xp' : 'skill_xp',
          allocation.tagId,
          allocation.xp,
          reason);
    }
  }

  final focus = <FocusRewardSource>[];
  for (final row in await tx.rawQuery('''
      SELECT s.id AS source_id,s.event_day,f.started,f.ends
      FROM reward_sources s
      JOIN focus_source_links l ON l.source_id=s.id
      JOIN focus f ON f.id=l.focus_id
      WHERE s.kind='focus' AND s.cycle_id=? AND s.rule_version='slow_v2'
        AND s.active=1 AND s.event_day=f.day AND f.started>=?
        AND (f.active=0 OR f.ends<=?) AND s.event_day BETWEEN ? AND ?
    ''', [cycleId, startedAt, time.millisecondsSinceEpoch, startDay, today])) {
    focus.add(FocusRewardSource(
        id: row['source_id'] as int,
        day: row['event_day'] as String,
        duration: Duration(
            milliseconds: (row['ends'] as int) - (row['started'] as int))));
  }
  final focusAwards = calculateFocusRewards(focus);
  for (final award in focusAwards) {
    addReward('focus/${award.sourceId}', award.sourceId, award.day,
        award.reward, 'Фокус-сессии за день');
  }

  final goals = <GoalRewardSource>[];
  final goalSources = <(String, GoalKind), int>{};
  for (final row in await tx.rawQuery('''
      SELECT s.id AS source_id,s.event_day,m.kind,m.amount,m.goal
      FROM reward_sources s
      JOIN measure_source_links l ON l.source_id=s.id
      JOIN measures m ON m.kind=l.kind AND m.day=l.day
      JOIN measure_day_claims claim ON claim.kind=l.kind AND claim.day=l.day
      WHERE s.kind='measure' AND s.cycle_id=? AND s.rule_version='slow_v2'
        AND s.active=1 AND s.event_day=m.day AND claim.owner_cycle_id=s.cycle_id
        AND claim.last_source_id=s.id AND s.event_day BETWEEN ? AND ?
    ''', [cycleId, startDay, today])) {
    final kind = GoalKind.values.byName(row['kind'] as String);
    final day = row['event_day'] as String;
    goalSources[(day, kind)] = row['source_id'] as int;
    goals.add(GoalRewardSource(
        kind: kind,
        day: day,
        reached: (row['amount'] as int) >= (row['goal'] as int)));
  }
  final goalAwards = calculateGoalRewards(goals);
  for (final award in goalAwards) {
    final id = goalSources[(award.day, award.kind)]!;
    final reason = switch (award.kind) {
      GoalKind.water => 'Цель по воде',
      GoalKind.sleep => 'Цель по сну',
      GoalKind.steps => 'Цель по шагам',
    };
    addReward('measure/$id', id, award.day, award.reward, reason);
  }

  final bosses = <BossRewardSource>[];
  final bossTitles = <int, String>{};
  for (final row in await tx.rawQuery('''
      SELECT s.id AS source_id,s.event_day,d.title,d.rank,d.base_xp
      FROM reward_sources s
      JOIN project_source_links l ON l.source_id=s.id
      JOIN projects p ON p.id=l.project_id
      JOIN project_source_details d ON d.source_id=s.id
      WHERE s.kind='boss' AND s.cycle_id=? AND s.rule_version='slow_v2'
        AND s.active=1 AND d.awardable=1 AND p.won_on=s.event_day
        AND d.project_id=l.project_id AND s.event_day BETWEEN ? AND ?
    ''', [cycleId, startDay, today])) {
    final id = row['source_id'] as int;
    bossTitles[id] = row['title'] as String;
    final rank = row['rank'] as String;
    if (row['base_xp'] != rankReward(rank)) {
      throw StateError('Inconsistent captured boss reward');
    }
    bosses.add(BossRewardSource(
        id: id, day: row['event_day'] as String, rank: rank, confirmed: true));
  }
  for (final award in calculateBossRewards(bosses)) {
    addReward('boss/${award.sourceId}', award.sourceId, award.day, award.reward,
        'Флешн · ${bossTitles[award.sourceId]}');
  }

  // Retain the six existing milestone criteria in the fresh character cycle.
  // Actual activity, not whether a capped action happened to give XP, counts.
  final achievements = <AchievementRewardSource>[];
  void milestone(String key, String day) {
    achievements.add(AchievementRewardSource(key: key, day: day, valid: true));
  }

  if (ordinaryAwards.isNotEmpty) {
    milestone('Первое выполненное дело', ordinaryAwards.first.day);
  }
  if (ordinaryAwards.length >= 10) {
    milestone('Десять выполненных дел', ordinaryAwards[9].day);
  }
  if (ordinaryAwards.length >= 100) {
    milestone('Сто выполненных дел', ordinaryAwards[99].day);
  }
  final firstSteps =
      goalAwards.where((g) => g.kind == GoalKind.steps && g.xp > 0).firstOrNull;
  if (firstSteps != null) milestone('Первая цель по шагам', firstSteps.day);
  if (focusAwards.isNotEmpty) {
    milestone('Первая фокус-сессия', focusAwards.first.day);
  }

  final dailyDays = ordinary
      .where((source) => !source.habit)
      .map((source) => source.day)
      .toSet()
      .toList()
    ..sort();
  DateTime? previous;
  var streak = 0;
  for (final day in dailyDays) {
    final date = DateTime.parse('${day}T00:00:00Z');
    streak = previous != null && date.difference(previous).inDays == 1
        ? streak + 1
        : 1;
    previous = date;
    if (streak == 7) milestone('Семь дней подряд', day);
  }
  for (final award in achievementIsotretRewards(achievements)) {
    addReward(award.key, null, award.day, award.reward,
        award.key.substring('achievement/'.length));
  }
  for (final award in weeklyIsotretRewards(dailyDays)) {
    addReward(
        award.key, null, award.day, award.reward, 'Три активных дня за неделю');
  }

  final current = <_GrantKey, _Grant>{};
  for (final row in await tx.rawQuery('''
      WITH totals AS (
        SELECT grant_key,source_id,effective_day,asset,target_tag_id,
          sum(delta) AS net,min(id) AS first_id
        FROM reward_ledger WHERE cycle_id=? AND entry_type='award'
        GROUP BY grant_key,source_id,effective_day,asset,target_tag_id
      )
      SELECT totals.*,r.reason FROM totals
      JOIN reward_ledger r ON r.id=totals.first_id
    ''', [cycleId])) {
    final key = (
      grantKey: row['grant_key'] as String,
      sourceId: row['source_id'] as int?,
      day: row['effective_day'] as String,
      asset: row['asset'] as String,
      targetTagId: row['target_tag_id'] as int?
    );
    current[key] = (amount: row['net'] as int, reason: row['reason'] as String);
  }
  final keys = {...current.keys, ...desired.keys}.toList()
    ..sort((a, b) {
      var order = a.day.compareTo(b.day);
      if (order != 0) return order;
      order = a.grantKey.compareTo(b.grantKey);
      if (order != 0) return order;
      order = a.asset.compareTo(b.asset);
      if (order != 0) return order;
      order = (a.targetTagId ?? -1).compareTo(b.targetTagId ?? -1);
      return order != 0
          ? order
          : (a.sourceId ?? -1).compareTo(b.sourceId ?? -1);
    });
  for (final key in keys) {
    final before = current[key], after = desired[key];
    final delta = (after?.amount ?? 0) - (before?.amount ?? 0);
    if (delta == 0) continue;
    final reason = after?.reason ?? before!.reason;
    await tx.insert('reward_ledger', {
      'cycle_id': cycleId,
      'grant_key': key.grantKey,
      'source_id': key.sourceId,
      'effective_day': key.day,
      'recorded_at': time.millisecondsSinceEpoch,
      'asset': key.asset,
      'target_tag_id': key.targetTagId,
      'delta': delta,
      'entry_type': 'award',
      'reason': before == null ? reason : 'Коррекция · $reason',
    });
  }
  return ActiveRewardFacts(
      cycleId: cycleId,
      startDay: startDay,
      startedAt: startedAt,
      at: time,
      ordinary: ordinary,
      focus: focus,
      goals: goals,
      bosses: bosses);
}

/// Real signed balance, including prior purchase debits. A deficit is visible
/// without removing items from the collection.
Future<int> signedPesetaBalanceIn(DatabaseExecutor tx, int cycleId,
    {String? throughDay}) async {
  final result = await tx.rawQuery(
      "SELECT coalesce(sum(delta),0) AS balance FROM reward_ledger WHERE cycle_id=? AND asset='peseta'"
      "${throughDay == null ? '' : ' AND effective_day<=?'}",
      [cycleId, if (throughDay != null) throughDay]);
  return result.single['balance'] as int;
}

Future<int> spendablePesetasIn(DatabaseExecutor tx, int cycleId,
        {String? throughDay}) async =>
    spendablePesetas(
        await signedPesetaBalanceIn(tx, cycleId, throughDay: throughDay));
