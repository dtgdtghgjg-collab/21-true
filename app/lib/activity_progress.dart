import 'package:material_ui/material_ui.dart';
import 'journal.dart';
import 'profile_page.dart';

class ActivityProgress {
  final traits = <String, int>{}, skills = <String, int>{};
  final xpByDay = <String, int>{};
  final tagHistory = <(String, String), Map<String, int>>{};
  final milestones = <String, String>{};
  final rewardHistory = <({String day, String reason, int xp, int crystals})>[];
  int get crystals => rewardHistory.fold(0, (sum, r) => sum + r.crystals);
  List<Map<String, Object?>> profile = [];
  final pesetaHistory = <({String day, String title})>[];
  int get pesetas => pesetaHistory.length;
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

Future<ActivityProgress> readProgress(DateTime day) async {
  final db = await openJournal();
  final key = dayKey(day);
  return db.transaction((tx) async {
    final progress = ActivityProgress();
    final entries = await tx.rawQuery(
        'SELECT c.day,a.title,a.reward,a.rank,a.traits,a.skills,a.habit FROM completions c JOIN activities a ON a.id=c.activity_id WHERE c.day<=? ORDER BY c.day,a.id',
        [key]);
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
        'SELECT day, count(*) AS n FROM focus WHERE ends<=? AND day<=? GROUP BY day ORDER BY day',
        [DateTime.now().millisecondsSinceEpoch, key]);
    for (final row in sessions) {
      progress.unlock('Первая фокус-сессия', row['day'] as String);
      final count = row['n'] as int;
      progress.sessions += count;
      progress._addXp(row['day'] as String, count);
    }
    progress.rewardHistory.sort((a, b) => b.day.compareTo(a.day));
    return progress;
  });
}

class ProgressPage extends StatefulWidget {
  const ProgressPage(this.day, {super.key});
  final DateTime day;
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  late var data = readProgress(widget.day);
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Прогресс')),
      body: FutureBuilder<ActivityProgress>(
          future: data,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                  child: TextButton(
                      onPressed: () =>
                          setState(() => data = readProgress(widget.day)),
                      child: const Text('Не удалось загрузить. Повторить')));
            }
            final p = snapshot.data;
            if (p == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final nextRank = p.nextRank;
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('Уровень ${p.level}',
                  style: Theme.of(context).textTheme.headlineMedium),
              Text(
                  '${p.xp} XP всего к ${MaterialLocalizations.of(context).formatMediumDate(widget.day)}'),
              ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text('Песеты · ${p.pesetas}'),
                subtitle: const Text('История начислений'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _PesetaHistoryPage(p),
                    )),
              ),
              ListTile(
                  leading: const Icon(Icons.diamond_outlined),
                  title: Text('Изотрет · ${p.crystals}'),
                  subtitle: const Text('Награды и бонусы'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => Scaffold(
                              appBar:
                                  AppBar(title: const Text('Награды и бонусы')),
                              body: SafeArea(
                                  child: ListView.builder(
                                      itemCount: p.rewardHistory.length + 1,
                                      itemBuilder: (context, i) {
                                        if (i == 0) {
                                          return const ListTile(
                                              title: Text('Правила наград'),
                                              subtitle: Text(
                                                  'За каждое достижение и три дня с дейликами за календарную неделю — 1 изотрет. '
                                                  'Три разных дела за день дают 1 XP. Серия дейликов со второго дня даёт от 1 до 3 XP в день.'));
                                        }
                                        final r = p.rewardHistory[i - 1];
                                        return ListTile(
                                            title: Text(r.reason),
                                            subtitle: Text(r.day),
                                            trailing: Text(r.xp > 0
                                                ? '+${r.xp} XP'
                                                : '+${r.crystals} изотрет'));
                                      })))))),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                  value: p.levelXp / ActivityProgress.xpPerLevel,
                  semanticsLabel: 'Прогресс уровня',
                  semanticsValue:
                      '${p.levelXp} из ${ActivityProgress.xpPerLevel} XP'),
              Text(
                  'До уровня ${p.level + 1} — ${ActivityProgress.xpPerLevel - p.levelXp} XP'),
              ListTile(
                  leading: const Icon(Icons.military_tech_outlined),
                  title: Text('Ранг персонажа · ${p.rank}'),
                  subtitle: Text(nextRank == null
                      ? 'Достигнут высший ранг'
                      : 'Следующий ранг ${nextRank.name} откроется на уровне ${nextRank.level}')),
              ExpansionTile(title: const Text('Опыт за период'), children: [
                for (final (period, start) in [
                  ('За день', widget.day),
                  (
                    'С понедельника',
                    DateTime(widget.day.year, widget.day.month,
                        widget.day.day - widget.day.weekday + 1)
                  ),
                  (
                    'С начала месяца',
                    DateTime(widget.day.year, widget.day.month)
                  ),
                  ('С начала года', DateTime(widget.day.year))
                ])
                  ListTile(
                      title: Text(period),
                      trailing: Text('${p.xpSince(start)} XP')),
                ListTile(
                    title: const Text('История опыта по дням'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      final days = p.xpByDay.keys.toList()
                        ..sort((a, b) => b.compareTo(a));
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => Scaffold(
                                  appBar: AppBar(
                                      title: const Text('История опыта')),
                                  body: SafeArea(
                                      child: days.isEmpty
                                          ? const Center(
                                              child: Text('Пока нет опыта'))
                                          : ListView.builder(
                                              itemCount: days.length,
                                              itemBuilder: (context, i) => ListTile(
                                                  title: Text(days[i]),
                                                  trailing: Text(
                                                      '+${p.xpByDay[days[i]]} XP')))))));
                    }),
              ]),
              ListTile(
                  title: const Text('Выполнено дел'),
                  trailing: Text('${p.activities}')),
              ListTile(
                  title: const Text('Достигнуто целей по шагам'),
                  trailing: Text('${p.goals}')),
              ListTile(
                  title: const Text('Завершено фокус-сессий'),
                  trailing: Text('${p.sessions}')),
              ListTile(
                  leading: const Icon(Icons.insights),
                  title: const Text('Характеристики и навыки'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                DevelopmentPage(p.profile, p.tagHistory)));
                    if (mounted) {
                      setState(() => data = readProgress(widget.day));
                    }
                  }),
              const ListTile(title: Text('Достижения')),
              for (final name in [
                'Первое выполненное дело',
                'Десять выполненных дел',
                'Сто выполненных дел',
                'Первая цель по шагам',
                'Первая фокус-сессия',
                'Семь дней подряд'
              ])
                ListTile(
                    leading: Icon(p.milestones.containsKey(name)
                        ? Icons.emoji_events
                        : Icons.lock_outline),
                    title: Text(name == 'Семь дней подряд' &&
                            !p.milestones.containsKey(name)
                        ? 'Секретное достижение'
                        : name),
                    subtitle: Text(p.milestones[name] ?? 'Пока закрыто')),
            ]);
          }));
}

class _PesetaHistoryPage extends StatelessWidget {
  const _PesetaHistoryPage(this.progress);
  final ActivityProgress progress;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('История песет')),
        body: SafeArea(
            child: Column(children: [
          ListTile(
              title: Text('Баланс · ${progress.pesetas}'),
              subtitle: const Text(
                  'За каждое разное дело или привычку — одна песета в день.')),
          Expanded(
              child: progress.pesetaHistory.isEmpty
                  ? const Center(child: Text('Пока нет начислений'))
                  : ListView.builder(
                      itemCount: progress.pesetaHistory.length,
                      itemBuilder: (context, index) {
                        final item = progress.pesetaHistory[
                            progress.pesetaHistory.length - index - 1];
                        return ListTile(
                            title: Text(item.title),
                            subtitle: Text(MaterialLocalizations.of(context)
                                .formatFullDate(DateTime.parse(item.day))),
                            trailing: const Text('+1'));
                      })),
        ])),
      );
}
