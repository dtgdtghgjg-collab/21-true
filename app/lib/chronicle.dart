import 'package:material_ui/material_ui.dart';
import 'journal.dart';
import 'measures.dart';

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
      UNION ALL SELECT c.day,1,a.title FROM completions c JOIN activities a ON c.activity_id=a.id
      UNION ALL SELECT day,2,exercise || ' · ' || sets || ' × ' || reps FROM workout_entries
      UNION ALL SELECT day,3,COALESCE(NULLIF(task,''),'Фокус') || ' · ' || ((ends-started)/60000) || ' мин'
        FROM focus WHERE ends<=?
      UNION ALL SELECT won_on,4,title FROM projects WHERE won_on IS NOT NULL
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

  Future<(List<Map<String, Object?>>, List<Map<String, Object?>>)> load() =>
      (chronicleWeek(lastDay), goalFortnight(lastDay)).wait;
  late var events = load();
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Журнал персонажа')),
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
                final (rows, measures) = data;
                final groups = <String, List<Map<String, Object?>>>{};
                final counts = List.filled(5, 0);
                for (final row in rows) {
                  (groups[row['day'] as String] ??= []).add(row);
                  counts[row['kind'] as int]++;
                }
                const labels = [
                  'Заметка',
                  'Дело',
                  'Упражнение',
                  'Фокус',
                  'Победа'
                ];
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
                  if (rows.isEmpty)
                    const Text('За эти дни событий в хронике пока нет.')
                  else
                    Text(
                        'Дел: ${counts[1]} · Упражнений: ${counts[2]} · Сессий фокуса: ${counts[3]} · Побед: ${counts[4]}'),
                  for (final group in groups.entries)
                    ExpansionTile(
                        title: Text(group.key),
                        initiallyExpanded: group.key == lastDay,
                        children: [
                          for (final event in group.value)
                            ListTile(
                                title: Text(labels[event['kind'] as int]),
                                subtitle:
                                    SelectableText(event['detail'] as String))
                        ]),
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
