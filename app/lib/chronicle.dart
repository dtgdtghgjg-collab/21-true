import 'package:material_ui/material_ui.dart';
import 'journal.dart';
import 'measures.dart';
import 'chronicle_history.dart';
import 'chronicle_archive_page.dart';

Future<List<Map<String, Object?>>> goalFortnight(String lastDay) async {
  final end = DateTime.parse('${lastDay}T00:00:00Z');
  return (await openJournal()).query('measures',
      where: 'day BETWEEN ? AND ?',
      whereArgs: [dayKey(end.subtract(const Duration(days: 13))), lastDay],
      orderBy: 'day DESC');
}

Future<List<Map<String, Object?>>> chronicleWeek(String lastDay) async {
  final end = DateTime.parse('${lastDay}T00:00:00Z');
  final start = dayKey(end.subtract(const Duration(days: 6)));
  return (await openJournal()).rawQuery('''
    WITH events(day,kind,detail) AS (
      SELECT day,0,body FROM notes WHERE trim(body)!=''
      UNION ALL SELECT c.day,1,COALESCE(d.title,a.title) ||
        CASE WHEN d.event_minute IS NULL THEN '' ELSE printf(' · %02d:%02d', d.event_minute/60, d.event_minute%60) END
        FROM completions c JOIN activities a ON c.activity_id=a.id
        LEFT JOIN completion_details d ON d.activity_id=c.activity_id AND d.day=c.day
      UNION ALL SELECT day,2,exercise || ' · ' || sets || ' × ' || reps FROM workout_entries
      UNION ALL SELECT day,3,COALESCE(NULLIF(task,''),'Фокус') || ' · ' || ((ends-started)/60000) || ' мин'
        FROM focus WHERE active=0 OR ends<=?
      UNION ALL SELECT won_on,4,title || CASE WHEN trim(memory)='' THEN '' ELSE ' · ' || memory END
        FROM projects WHERE won_on IS NOT NULL
    ) SELECT day,kind,detail FROM events WHERE day BETWEEN ? AND ? ORDER BY day DESC,kind,detail
  ''', [DateTime.now().millisecondsSinceEpoch, start, lastDay]);
}

class Chronicle extends StatefulWidget {
  const Chronicle(this.day, {super.key});
  final String day;
  @override
  State<Chronicle> createState() => _ChronicleState();
}

class _ChronicleState extends State<Chronicle> {
  late DateTime end = DateTime.parse('${widget.day}T00:00:00Z');
  String get lastDay => dayKey(end);
  void moveWeek(int days) {
    setState(() {
      end = end.add(Duration(days: days));
      events = load();
    });
  }

  String get firstDay => dayKey(end.subtract(const Duration(days: 6)));
  Future<((HistoryPage, Map<HistoryKind, int>), List<Map<String, Object?>>)>
      load() =>
          (readWeeklyHistory(firstDay, lastDay), goalFortnight(lastDay)).wait;

  Future<void> openArchive({bool week = false}) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ChronicleArchivePage(
                initialFilter: week
                    ? HistoryFilter(fromDay: firstDay, throughDay: lastDay)
                    : null)));
    if (mounted) {
      setState(() {
        events = load();
      });
    }
  }

  late var events = load();
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Журнал персонажа'), actions: [
        IconButton(
            tooltip: 'Архив хроники',
            icon: const Icon(Icons.archive_outlined),
            onPressed: () => openArchive()),
      ]),
      body: SafeArea(
          child: FutureBuilder(
              key: ValueKey(lastDay),
              future: events,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                      child: TextButton(
                          onPressed: () {
                            setState(() {
                              events = load();
                            });
                          },
                          child: const Text('Повторить загрузку')));
                }
                final data = snapshot.data;
                if (data == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final ((page, counts), measures) = data;
                final groups = <String, List<HistoryEntry>>{};
                for (final entry in page.entries) {
                  (groups[entry.day] ??= []).add(entry);
                }
                int count(HistoryKind kind) => counts[kind] ?? 0;
                final hint = journalHint(lastDay, measures, DateTime.now());
                return ListView(padding: const EdgeInsets.all(16), children: [
                  Row(children: [
                    IconButton(
                        tooltip: 'Предыдущая неделя',
                        icon: const Icon(Icons.chevron_left),
                        onPressed:
                            end.subtract(const Duration(days: 7)).year < 1900
                                ? null
                                : () => moveWeek(-7)),
                    Expanded(
                        child: Text(
                            '${dayKey(end.subtract(const Duration(days: 6)))} — $lastDay',
                            textAlign: TextAlign.center)),
                    IconButton(
                        tooltip: 'Следующая неделя',
                        icon: const Icon(Icons.chevron_right),
                        onPressed: lastDay.compareTo(widget.day) >= 0
                            ? null
                            : () => moveWeek(7)),
                  ]),
                  if (page.entries.isEmpty)
                    const Text('За эти дни событий в хронике пока нет.')
                  else
                    Text(
                        'Дел: ${count(HistoryKind.daily) + count(HistoryKind.habit)} · Упражнений: ${count(HistoryKind.workout)} · Сессий фокуса: ${count(HistoryKind.focus)} · Побед: ${count(HistoryKind.victory)}'),
                  for (final group in groups.entries)
                    ExpansionTile(
                        title: Text(group.key),
                        initiallyExpanded: group.key == lastDay,
                        children: [
                          for (final entry in group.value)
                            HistoryEntryTile(entry),
                        ]),
                  if (page.hasMore)
                    TextButton(
                        onPressed: () => openArchive(week: true),
                        child: const Text('Все события недели')),
                  const ListTile(title: Text('Дневные цели')),
                  if (hint != null)
                    ListTile(
                      title: Text('Дополнить журнал · ${hint.kind.label}'),
                      subtitle: Text(
                          'Дней без записи за неделю: ${hint.count}. Открыть ${hint.day}'),
                      trailing: const Icon(Icons.edit_calendar),
                      onTap: () => editMeasure(hint.kind, hint.day),
                    ),
                  for (final kind in Measure.values) _goalTile(kind, measures),
                ]);
              })));

  Widget _goalTile(Measure kind, List<Map<String, Object?>> rows) {
    final start = dayKey(end.subtract(const Duration(days: 6)));
    final records = rows.where((r) => r['kind'] == kind.name);
    final current =
        records.where((r) => (r['day'] as String).compareTo(start) >= 0);
    final previous =
        records.where((r) => (r['day'] as String).compareTo(start) < 0);
    final gaps = missingMeasureDays(lastDay, kind, current, DateTime.now());
    String summary(Iterable<Map<String, Object?>> period) {
      if (period.isEmpty) return 'нет записей';
      final hits = period
          .where((r) => (r['amount'] as int) >= (r['goal'] as int))
          .length;
      return 'цель достигнута в $hits из ${period.length} записанных дней';
    }

    return ExpansionTile(
        title: Text(kind.label),
        subtitle: Text('За 7 дней: ${summary(current)}'),
        children: [
          ListTile(title: Text('Предыдущие 7 дней: ${summary(previous)}')),
          if (gaps.isNotEmpty)
            ExpansionTile(
                title: Text('Дни без записи · ${gaps.length}'),
                children: [
                  for (final day in gaps)
                    ListTile(
                        title: Text(day),
                        trailing: const Icon(Icons.edit_calendar),
                        onTap: () => editMeasure(kind, day)),
                ]),
          for (final r in current)
            ListTile(
                title: Text(r['day'] as String),
                subtitle: Text("${r['amount']} из ${r['goal']} ${kind.unit}")),
        ]);
  }

  Future<void> editMeasure(Measure kind, String day) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                MeasurePage(kind, DateTime.parse(day), exactDate: true)));
    if (mounted) {
      setState(() {
        events = load();
      });
    }
  }
}

({Measure kind, String day, int count})? journalHint(
    String end, List<Map<String, Object?>> fortnight, DateTime now) {
  ({Measure kind, String day, int count})? best;
  for (final kind in Measure.values) {
    final records = fortnight.where((r) => r['kind'] == kind.name);
    if (records.isEmpty) continue;
    final gaps = missingMeasureDays(end, kind, records, now);
    if (gaps.isNotEmpty &&
        (best == null ||
            gaps.length > best.count ||
            (gaps.length == best.count &&
                gaps.first.compareTo(best.day) > 0))) {
      best = (kind: kind, day: gaps.first, count: gaps.length);
    }
  }
  return best;
}

List<String> missingMeasureDays(String lastDay, Measure kind,
    Iterable<Map<String, Object?>> records, DateTime now) {
  final end = DateTime.parse('${lastDay}T00:00:00Z');
  final latest = DateTime.utc(
      now.year, now.month, now.day - (kind == Measure.sleep ? 1 : 0));
  final saved = records.map((r) => r['day']).toSet();
  final missing = <String>[];
  for (var i = 0; i < 7; i++) {
    final date = end.subtract(Duration(days: i));
    final key = dayKey(date);
    if (!date.isAfter(latest) && !saved.contains(key)) missing.add(key);
  }
  return missing;
}
