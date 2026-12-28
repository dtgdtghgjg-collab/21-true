import 'package:sqflite/sqflite.dart';

import 'legacy_progress.dart' show ActivityProgress;
import 'balance_rules.dart' show traitScoreV2, skillTierV2;
import 'journal.dart';

enum AnalyticsSpan { day, week, month, year, custom }

enum LedgerMetric { xp, peseta, isotret }

const maxAnalyticsDays = 366;
const maxLedgerPage = 50;

DateTime _calendarDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);
String _key(DateTime d) => dayKey(d);

class AnalyticsRange {
  AnalyticsRange(DateTime start, DateTime end)
      : first = _calendarDay(start),
        last = _calendarDay(end) {
    if (last.isBefore(first) ||
        last.difference(first).inDays >= maxAnalyticsDays) {
      throw const FormatException('Выбери период до 366 дней включительно.');
    }
  }
  final DateTime first, last;
  int get days => last.difference(first).inDays + 1;
  String get firstKey => _key(first);
  String get lastKey => _key(last);
  factory AnalyticsRange.anchored(AnalyticsSpan span, DateTime anchor) {
    final date = _calendarDay(anchor);
    final start = switch (span) {
      AnalyticsSpan.day => date,
      AnalyticsSpan.week => date.subtract(Duration(days: date.weekday - 1)),
      AnalyticsSpan.month => DateTime.utc(date.year, date.month),
      AnalyticsSpan.year => DateTime.utc(date.year),
      AnalyticsSpan.custom =>
        throw ArgumentError('Explicit custom endpoints required')
    };
    return AnalyticsRange(start, date);
  }
  Iterable<DateTime> get dates sync* {
    for (var day = first;
        !day.isAfter(last);
        day = day.add(const Duration(days: 1))) {
      yield day;
    }
  }

  bool includes(String day) =>
      day.compareTo(firstKey) >= 0 && day.compareTo(lastKey) <= 0;
}

class AnalyticsBucket {
  const AnalyticsBucket(this.first, this.last);
  final DateTime first, last;
  String get firstKey => _key(first);
  String get lastKey => _key(last);
  int get days => last.difference(first).inDays + 1;
  Iterable<String> get keys sync* {
    for (var d = first; !d.isAfter(last); d = d.add(const Duration(days: 1))) {
      yield _key(d);
    }
  }
}

List<AnalyticsBucket> analyticsBuckets(AnalyticsRange range) {
  final result = <AnalyticsBucket>[];
  var start = range.first;
  while (!start.isAfter(range.last)) {
    final proposed = range.days <= 31
        ? start
        : range.days <= 62
            ? start.add(const Duration(days: 6))
            : DateTime.utc(start.year, start.month + 1, 0);
    final last = proposed.isAfter(range.last) ? range.last : proposed;
    result.add(AnalyticsBucket(start, last));
    start = last.add(const Duration(days: 1));
  }
  return result;
}

typedef SignedAmounts = ({int positive, int negative});
const _zero = (positive: 0, negative: 0);
SignedAmounts _add(SignedAmounts a, SignedAmounts b) =>
    (positive: a.positive + b.positive, negative: a.negative + b.negative);
SignedAmounts _fromDelta(int delta) =>
    (positive: delta > 0 ? delta : 0, negative: delta < 0 ? delta : 0);
int signedNet(SignedAmounts value) => value.positive + value.negative;

typedef ActionCounts = ({int daily, int habits});

class RecordValue {
  const RecordValue(this.amount, this.goal);
  final int amount, goal;
  bool get goalHit => amount >= goal;
}

class MeasurementSummary {
  const MeasurementSummary(this.days, this.observed, this.hits, this.total);
  final int days, observed, hits, total;
  int get missing => days - observed;
  double? get observedMean => observed == 0 ? null : total / observed;
}

class AnalyticsSnapshot {
  const AnalyticsSnapshot({
    required this.range,
    required this.activeCycleId,
    required this.activeStartDay,
    required this.legacy,
    required this.activityCounts,
    required this.focusMilliseconds,
    required this.measurements,
    required this.rewards,
  });
  final AnalyticsRange range;
  final int? activeCycleId;
  final String? activeStartDay;
  final bool legacy;
  final Map<String, ActionCounts> activityCounts;
  final Map<String, int> focusMilliseconds;
  final Map<String, Map<String, RecordValue>> measurements;
  final Map<LedgerMetric, Map<String, SignedAmounts>> rewards;
  SignedAmounts amount(LedgerMetric metric, AnalyticsBucket bucket) =>
      bucket.keys
          .map((key) => rewards[metric]?[key] ?? _zero)
          .fold(_zero, _add);
  SignedAmounts total(LedgerMetric metric) =>
      (rewards[metric]?.values ?? const <SignedAmounts>[]).fold(_zero, _add);
  ActionCounts completions(AnalyticsBucket bucket) {
    var daily = 0, habits = 0;
    for (final key in bucket.keys) {
      final row = activityCounts[key];
      if (row != null) {
        daily += row.daily;
        habits += row.habits;
      }
    }
    return (daily: daily, habits: habits);
  }

  Duration focus(AnalyticsBucket bucket) => Duration(
      milliseconds: bucket.keys
          .fold<int>(0, (total, key) => total + (focusMilliseconds[key] ?? 0)));
  MeasurementSummary measure(String kind, AnalyticsBucket bucket) {
    var observed = 0, hits = 0, total = 0;
    for (final key in bucket.keys) {
      final value = measurements[kind]?[key];
      if (value == null) continue; // Not a zero and not a missed goal.
      observed++;
      total += value.amount;
      if (value.goalHit) hits++;
    }
    return MeasurementSummary(bucket.days, observed, hits, total);
  }
}

// Exact legacy reader to be bound to existing readLegacyProgressIn helper,
// not a new economy calculation. All queries below are read-only.
typedef LegacyAnalyticsReader = Future<ActivityProgress>
    Function(DatabaseExecutor tx, DateTime day, {DateTime? cutoffNow});
Future<AnalyticsSnapshot> readAnalytics(Database db, AnalyticsRange range,
        {required LegacyAnalyticsReader readLegacy, DateTime? at}) =>
    db.transaction((tx) async {
      final args = [range.firstKey, range.lastKey];
      final current = (await tx.query('character_cycles',
              where: "status='active' AND rule_version='slow_v2'"))
          .singleOrNull;
      final cycle = current?['id'] as int?;
      final actions = <String, ActionCounts>{};
      for (final row in await tx.rawQuery('''
    SELECT c.day,COALESCE(d.habit,a.habit) AS habit,COUNT(*) AS n
    FROM completions c JOIN activities a ON a.id=c.activity_id
    LEFT JOIN completion_details d ON d.activity_id=c.activity_id AND d.day=c.day
    WHERE c.day BETWEEN ? AND ? GROUP BY c.day,COALESCE(d.habit,a.habit)
  ''', args)) {
        final day = row['day'] as String;
        final old = actions[day] ?? (daily: 0, habits: 0);
        final count = row['n'] as int;
        actions[day] = row['habit'] == 1
            ? (daily: old.daily, habits: old.habits + count)
            : (daily: old.daily + count, habits: old.habits);
      }
      final focus = <String, int>{
        for (final row in await tx.rawQuery('''
      SELECT day,SUM(ends-started) AS elapsed FROM focus
      WHERE day BETWEEN ? AND ? AND ends>started AND (active=0 OR ends<=?)
      GROUP BY day
    ''', [...args, (at ?? DateTime.now()).millisecondsSinceEpoch]))
          row['day'] as String: row['elapsed'] as int
      };
      final measures = <String, Map<String, RecordValue>>{};
      for (final row in await tx.query('measures',
          where: 'day BETWEEN ? AND ?', whereArgs: args)) {
        measures.putIfAbsent(
                row['kind'] as String, () => {})[row['day'] as String] =
            RecordValue(row['amount'] as int, row['goal'] as int);
      }
      final rewards = {
        for (final metric in LedgerMetric.values)
          metric: <String, SignedAmounts>{}
      };
      if (cycle != null) {
        for (final row in await tx.rawQuery('''
      SELECT effective_day,asset,
        SUM(CASE WHEN delta>0 THEN delta ELSE 0 END) AS positive,
        SUM(CASE WHEN delta<0 THEN delta ELSE 0 END) AS negative
      FROM reward_ledger WHERE cycle_id=? AND effective_day BETWEEN ? AND ?
      AND asset IN('xp','peseta','isotret') GROUP BY effective_day,asset
    ''', [cycle, ...args])) {
          final metric = LedgerMetric.values.byName(row['asset'] as String);
          rewards[metric]![row['effective_day'] as String] = (
            positive: row['positive'] as int,
            negative: row['negative'] as int
          );
        }
      } else {
        final legacy = await readLegacy(
            tx, DateTime(range.last.year, range.last.month, range.last.day),
            cutoffNow: at ?? DateTime.now());
        void delta(LedgerMetric metric, String day, int amount) {
          if (!range.includes(day)) return;
          final map = rewards[metric]!;
          map[day] = _add(map[day] ?? _zero, _fromDelta(amount));
        }

        for (final entry in legacy.xpByDay.entries) {
          delta(LedgerMetric.xp, entry.key, entry.value);
        }
        for (final row in legacy.pesetaHistory) {
          delta(LedgerMetric.peseta, row.day, 1);
        }
        for (final row in legacy.purchases) {
          delta(LedgerMetric.peseta, row['day'] as String,
              -(row['price'] as int));
        }
        for (final row in legacy.rewardHistory) {
          delta(LedgerMetric.isotret, row.day, row.crystals);
        }
      }
      return AnalyticsSnapshot(
          range: range,
          activeCycleId: cycle,
          activeStartDay: current?['start_day'] as String?,
          legacy: cycle == null,
          activityCounts: actions,
          focusMilliseconds: focus,
          measurements: measures,
          rewards: rewards);
    });

class TagAnalyticsChoice {
  const TagAnalyticsChoice(
      this.id, this.kind, this.name, this.group, this.baseline);
  final int id;
  final String kind, name, group;
  final int? baseline;
}

class TagAnalyticsPage {
  const TagAnalyticsPage(this.tags, this.nextId);
  final List<TagAnalyticsChoice> tags;
  final int? nextId;
}

Future<TagAnalyticsPage> readAnalyticsTags(Database db, int cycleId,
        {int afterId = 0}) =>
    db.transaction((tx) async {
      final current = await tx.query('character_cycles',
          columns: ['id'],
          where: "id=? AND status='active' AND rule_version='slow_v2'",
          whereArgs: [cycleId]);
      if (current.isEmpty) throw StateError('Персонаж изменился');
      final rows = await tx.rawQuery('''
      SELECT t.id,t.kind,t.display_name,p.group_name,b.value AS baseline
      FROM progress_tags t LEFT JOIN profile_entries p
       ON p.kind=t.kind AND p.name=t.profile_name
      LEFT JOIN character_baselines b ON b.cycle_id=? AND b.tag_id=t.id
      WHERE t.id>? AND (p.name IS NOT NULL OR EXISTS(
        SELECT 1 FROM reward_ledger l WHERE l.cycle_id=? AND l.target_tag_id=t.id))
      ORDER BY t.id LIMIT ?
    ''', [cycleId, afterId, cycleId, maxLedgerPage + 1]);
      final values = [
        for (final row in rows.take(maxLedgerPage))
          TagAnalyticsChoice(
              row['id'] as int,
              row['kind'] as String,
              row['display_name'] as String,
              row['group_name'] as String? ?? '',
              row['baseline'] as int?)
      ];
      return TagAnalyticsPage(
          values, rows.length > maxLedgerPage ? values.last.id : null);
    });

class TagAnalytics {
  const TagAnalytics(this.choice, this.before, this.deltas, this.startDay);
  final String startDay;
  final TagAnalyticsChoice choice;
  final int before;
  final Map<String, SignedAmounts> deltas;
  int earnedThrough(String day) =>
      before +
      deltas.entries
          .where((e) => e.key.compareTo(day) <= 0)
          .fold<int>(0, (n, e) => n + signedNet(e.value));
  int? displayedTraitValue(String day) {
    final baseline = choice.baseline, earned = earnedThrough(day);
    return day.compareTo(startDay) >= 0 &&
            choice.kind == 'trait' &&
            baseline != null &&
            earned >= 0
        ? traitScoreV2(baseline, earned)
        : null;
  }

  int? skillTier(String day) {
    final earned = earnedThrough(day);
    return day.compareTo(startDay) >= 0 && choice.kind == 'skill' && earned >= 0
        ? skillTierV2(earned)
        : null;
  }
}

Future<TagAnalytics> readTagAnalytics(Database db, int cycleId,
        TagAnalyticsChoice choice, AnalyticsRange range) =>
    db.transaction((tx) async {
      final current = await tx.query('character_cycles',
          columns: ['id', 'start_day'],
          where: "id=? AND status='active' AND rule_version='slow_v2'",
          whereArgs: [cycleId]);
      if (current.isEmpty) throw StateError('Персонаж изменился');
      // Refresh stable identity/baseline inside this transaction. Do not trust
      // outdated parent UI state or calculate progress from activity definitions.
      final tag = (await tx.rawQuery('''
      SELECT t.id,t.kind,t.display_name,p.group_name,b.value AS baseline
      FROM progress_tags t LEFT JOIN profile_entries p ON p.kind=t.kind AND p.name=t.profile_name
      LEFT JOIN character_baselines b ON b.cycle_id=? AND b.tag_id=t.id
      WHERE t.id=?
    ''', [cycleId, choice.id])).single;
      final selected = TagAnalyticsChoice(
          tag['id'] as int,
          tag['kind'] as String,
          tag['display_name'] as String,
          tag['group_name'] as String? ?? '',
          tag['baseline'] as int?);
      final asset = selected.kind == 'trait' ? 'trait_xp' : 'skill_xp';
      final before = Sqflite.firstIntValue(await tx.rawQuery('''
      SELECT COALESCE(SUM(delta),0) FROM reward_ledger
      WHERE cycle_id=? AND target_tag_id=? AND asset=? AND effective_day<?
    ''', [cycleId, selected.id, asset, range.firstKey])) ?? 0;
      final rows = await tx.rawQuery('''
      SELECT effective_day,SUM(CASE WHEN delta>0 THEN delta ELSE 0 END) AS positive,
        SUM(CASE WHEN delta<0 THEN delta ELSE 0 END) AS negative
      FROM reward_ledger WHERE cycle_id=? AND target_tag_id=? AND asset=?
      AND effective_day BETWEEN ? AND ? GROUP BY effective_day
    ''', [cycleId, selected.id, asset, range.firstKey, range.lastKey]);
      return TagAnalytics(
          selected,
          before,
          {
            for (final row in rows)
              row['effective_day'] as String: (
                positive: row['positive'] as int,
                negative: row['negative'] as int
              )
          },
          current.single['start_day'] as String);
    });
