import 'package:sqflite/sqflite.dart';

import 'journal.dart';

// Frozen V1 calculator. Do not apply newer reward rules to archived progress.
class ActivityProgress {
  final traits = <String, int>{}, skills = <String, int>{};
  final xpByDay = <String, int>{};
  final _dailyDays = <String>{};
  int dailyStreakOn(DateTime day) => activityStreak(_dailyDays, day, 1);
  final tagHistory = <(String, String), Map<String, int>>{};
  final milestones = <String, String>{};
  final rewardHistory = <({String day, String reason, int xp, int crystals})>[];
  int get crystals => rewardHistory.fold(0, (sum, r) => sum + r.crystals);
  List<Map<String, Object?>> profile = [];
  final pesetaHistory = <({String day, String title})>[];
  List<Map<String, Object?>> purchases = [];
  int get spent => purchases.fold(0, (sum, r) => sum + (r['price'] as int));
  int get pesetas =>
      (pesetaHistory.length - spent).clamp(0, pesetaHistory.length);
  int xp = 0, activities = 0, goals = 0, sessions = 0;

  static const xpPerLevel = 21;
  int get level => 1 + xp ~/ xpPerLevel;
  int get levelXp => xp % xpPerLevel;

  static const levelsPerRank = 5;
  int get _rankIndex =>
      ((level - 1) ~/ levelsPerRank).clamp(0, ranks.length - 1);
  String get rank => ranks[_rankIndex];
  ({String name, int level})? get nextRank {
    final next = _rankIndex + 1;
    return next == ranks.length
        ? null
        : (name: ranks[next], level: 1 + next * levelsPerRank);
  }

  void _addXp(String day, int amount) {
    xp += amount;
    xpByDay.update(day, (value) => value + amount, ifAbsent: () => amount);
  }

  int xpSince(DateTime start) {
    final key = dayKey(start);
    return xpByDay.entries
        .where((entry) => entry.key.compareTo(key) >= 0)
        .fold(0, (sum, entry) => sum + entry.value);
  }

  void countActivities(List<Map<String, Object?>> entries) {
    final names = <(String, String), String>{
      for (final r in profile)
        (
          r['kind'] == 'trait' ? 'traits' : 'skills',
          (r['name'] as String).toLowerCase()
        ): r['name'] as String
    };
    final repeats = <String, int>{};
    final dailyDays = <String>{};
    final distinct = <String, int>{};
    for (final r in entries) {
      final day = r['day'] as String;
      if (r['habit'] == 0) dailyDays.add(day);
      final key = "${r['day']}/${(r['title'] as String).trim().toLowerCase()}";
      final repeat = repeats.update(key, (v) => v + 1, ifAbsent: () => 1);
      if (repeat == 1) {
        distinct.update(day, (n) => n + 1, ifAbsent: () => 1);
        pesetaHistory
            .add((day: r['day'] as String, title: r['title'] as String));
      }
      final gain = (r['reward'] as int) ~/ (r['rank'] == 'F' ? repeat : 1);
      _addXp(r['day'] as String, gain);
      activities++;
      if (activities == 1) unlock('Первое выполненное дело', day);
      if (activities == 10) unlock('Десять выполненных дел', day);
      if (activities == 100) unlock('Сто выполненных дел', day);
      for (final (field, totals) in [('traits', traits), ('skills', skills)]) {
        for (final name in (r[field] as String)
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .map((s) => names.putIfAbsent((field, s.toLowerCase()), () => s))
            .toSet()) {
          totals.update(name, (v) => v + gain, ifAbsent: () => gain);
          final history = tagHistory.putIfAbsent((field, name), () => {});
          history.update(day, (v) => v + gain, ifAbsent: () => gain);
        }
      }
    }
    _dailyDays.addAll(dailyDays);
    final weeks = <String, int>{};
    DateTime? previous;
    var streak = 0;
    for (final day in dailyDays.toList()..sort()) {
      final date = DateTime.parse('${day}T00:00:00Z');
      streak = previous != null && date.difference(previous).inDays == 1
          ? streak + 1
          : 1;
      previous = date;
      if (streak >= 2) {
        bonus(day, 'Серия дейликов · $streak дн.', (streak - 1).clamp(1, 3), 0);
      }
      if (streak == 7) unlock('Семь дней подряд', day);
      final monday = dayKey(date.subtract(Duration(days: date.weekday - 1)));
      if (weeks.update(monday, (v) => v + 1, ifAbsent: () => 1) == 3) {
        bonus(day, 'Три активных дня за неделю', 0, 1);
      }
    }
    for (final e in distinct.entries) {
      if (e.value >= 3) bonus(e.key, 'Три разных дела за день', 1, 0);
    }
  }

  void bonus(String day, String reason, int xp, int crystals) {
    if (xp > 0) _addXp(day, xp);
    rewardHistory.add((day: day, reason: reason, xp: xp, crystals: crystals));
  }

  void unlock(String name, String day) {
    if (milestones.containsKey(name)) return;
    milestones[name] = day;
    bonus(day, name, 0, 1);
  }
}

Future<ActivityProgress> readLegacyProgressIn(DatabaseExecutor tx, DateTime day,
    {DateTime? cutoffNow}) async {
  final key = dayKey(day);
  final progress = ActivityProgress();
  progress.purchases = await tx.query('purchases',
      where: 'day<=?', whereArgs: [key], orderBy: 'day DESC,item');
  final entries = await tx.rawQuery('''SELECT c.day,
        COALESCE(d.title,a.title) AS title,
        COALESCE(d.reward,a.reward) AS reward,
        COALESCE(d.rank,a.rank) AS rank,
        COALESCE(d.traits,a.traits) AS traits,
        COALESCE(d.skills,a.skills) AS skills,
        COALESCE(d.habit,a.habit) AS habit
        FROM completions c JOIN activities a ON a.id=c.activity_id
        LEFT JOIN completion_details d ON d.activity_id=c.activity_id AND d.day=c.day
        WHERE c.day<=? ORDER BY c.day,a.id''', [key]);
  progress.profile =
      await tx.query('profile_entries', orderBy: 'group_name, name');
  progress.countActivities(entries);
  final goals = await tx.rawQuery(
      "SELECT day FROM measures WHERE kind='steps' AND amount>=goal AND day<=? ORDER BY day",
      [key]);
  progress.goals = goals.length;
  for (final row in goals) {
    progress.unlock('Первая цель по шагам', row['day'] as String);
    progress._addXp(row['day'] as String, 1);
  }
  final sessions = await tx.rawQuery(
      'SELECT day, count(*) AS n FROM focus WHERE (active=0 OR ends<=?) AND day<=? GROUP BY day ORDER BY day',
      [(cutoffNow ?? DateTime.now()).millisecondsSinceEpoch, key]);
  for (final row in sessions) {
    progress.unlock('Первая фокус-сессия', row['day'] as String);
    final count = row['n'] as int;
    progress.sessions += count;
    progress._addXp(row['day'] as String, count);
  }
  progress.rewardHistory.sort((a, b) => b.day.compareTo(a.day));
  return progress;
}
