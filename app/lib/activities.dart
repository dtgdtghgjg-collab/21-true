import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'projects.dart';
import 'reminder_picker.dart';
import 'activity_editor.dart';
import 'activity_progress.dart';
import 'measures.dart';
import 'focus.dart';

class Activities extends StatefulWidget {
  final DateTime day;
  const Activities({super.key, required this.day});

  @override
  State<Activities> createState() => _ActivitiesState();
}

class _ActivitiesState extends State<Activities> {
  List<Map<String, Object?>> rows = [];
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh([Future<void> Function(Database, String)? write]) async {
    setState(() {
      busy = true;
      error = null;
    });
    final key = dayKey(widget.day);
    try {
      final db = await openJournal();
      if (write != null) await write(db, key);
      rows = await db.rawQuery(activitiesForDay, [key]);
    } catch (_) {
      error =
          'Не удалось прочитать или изменить список. Обнови его и проверь отметки.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add(bool habit) async {
    final values = await Navigator.push<Map<String, Object?>>(context,
        MaterialPageRoute(builder: (_) => ActivityEditor(widget.day, habit)));
    if (values == null || !mounted) return;
    await refresh((db, day) async {
      await db.insert('activities', values);
    });
  }

  Future<void> history(Map<String, Object?> row) async {
    setState(() => busy = true);
    try {
      final db = await openJournal();
      final dates = await db.query('completions',
          columns: ['day'],
          where: 'activity_id = ? AND day <= ?',
          whereArgs: [row['id'], dayKey(widget.day)],
          orderBy: 'day DESC');
      final marks = dates.map((r) => r['day'] as String).toSet();
      final streak =
          activityStreak(marks, widget.day, row['interval_days'] as int);
      final weeks = List.generate(4, (i) {
        final last = DateTime.utc(
            widget.day.year, widget.day.month, widget.day.day - 7 * (3 - i));
        final first = dayKey(last.subtract(const Duration(days: 6)));
        return marks
            .where((d) =>
                d.compareTo(first) >= 0 && d.compareTo(dayKey(last)) <= 0)
            .length;
      });
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        builder: (context) => SafeArea(
            child: Column(children: [
          ListTile(
              title: Text(row['title'] as String),
              subtitle: Text('Выполнено к выбранной дате: ${dates.length}')),
          if (row['habit'] == 1) ...[
            Text('Серия: $streak'),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(children: [
                  for (final (i, n) in weeks.indexed)
                    Row(children: [
                      Text('Неделя ${i + 1}  '),
                      Expanded(child: LinearProgressIndicator(value: n / 7)),
                      Text('  $n / 7'),
                    ]),
                ])),
          ],
          Expanded(
              child: dates.isEmpty
                  ? const Center(child: Text('Пока нет отметок'))
                  : ListView.builder(
                      itemCount: dates.length,
                      itemBuilder: (context, index) => ListTile(
                          leading: const Icon(Icons.check),
                          title: Text(MaterialLocalizations.of(context)
                              .formatFullDate(DateTime.parse(
                                  dates[index]['day'] as String)))))),
        ])),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Не удалось загрузить историю. Попробуй ещё раз.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> mark(int id, bool done) => refresh((db, day) async {
        if (done) {
          await db.insert('completions', {'activity_id': id, 'day': day},
              conflictAlgorithm: ConflictAlgorithm.ignore);
        } else {
          await db.delete('completions',
              where: 'activity_id = ? AND day = ?', whereArgs: [id, day]);
        }
      });

  Future<void> pause(Map<String, Object?> row) => refresh((db, day) async {
        final id = row['id'];
        await db.transaction((tx) async {
          if (row['paused'] == 1) {
            await tx.update('pauses', {'until_day': day},
                where:
                    'activity_id=? AND since<=? AND (until_day IS NULL OR until_day>?)',
                whereArgs: [id, day, day]);
          } else {
            final next = await tx.query('pauses',
                columns: ['since'],
                where: 'activity_id=? AND since>?',
                whereArgs: [id, day],
                orderBy: 'since',
                limit: 1);
            await tx.insert(
                'pauses',
                {
                  'activity_id': id,
                  'since': day,
                  'until_day': next.firstOrNull?['since']
                },
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
        });
      });

  @override
  Widget build(BuildContext context) {
    final enabled = !busy && error == null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, children: [
        ActionChip(
            label: const Text('Проекты'),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const ProjectsPage()))),
        ActionChip(
            label: const Text('Прогресс'),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => ProgressPage(widget.day)))),
        for (final m in Measure.values)
          ActionChip(
              label: Text(m.label),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => MeasurePage(m, widget.day)))),
        ActionChip(
            label: const Text('Фокус'),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const FocusPage()))),
      ]),
      if (busy) const LinearProgressIndicator(),
      if (error != null) ...[
        Text(error!),
        TextButton(
            onPressed: () => refresh(), child: const Text('Обновить список'))
      ],
      if (enabled && !rows.any((r) => r['offer_day'] != null))
        ExpansionTile(title: const Text('Выбрать задание дня'), children: [
          for (final name in offers(widget.day))
            ListTile(
                title: Text(name),
                trailing: const Icon(Icons.add),
                onTap: () => refresh((db, day) async {
                      await db.insert(
                          'activities',
                          {
                            'title': name,
                            'habit': 0,
                            'start_day': day,
                            'interval_days': 1,
                            'offer_day': day
                          },
                          conflictAlgorithm: ConflictAlgorithm.ignore);
                    })),
        ]),
      for (final habit in [false, true]) ...[
        ListTile(
            title: Text(habit ? 'Привычки' : 'Дейлики'),
            trailing: IconButton(
                tooltip: habit ? 'Добавить привычку' : 'Добавить дейлик',
                onPressed: enabled ? () => add(habit) : null,
                icon: const Icon(Icons.add))),
        for (final row in rows.where((r) => r['habit'] == (habit ? 1 : 0)))
          ListTile(
              leading: Checkbox(
                  value: row['done'] == 1,
                  onChanged: enabled && (row['paused'] != 1 || row['done'] == 1)
                      ? (v) => mark(row['id'] as int, v!)
                      : null),
              title: Text("${row['symbol']}  ${row['title']}"),
              subtitle: Text([
                if (row['paused'] == 1) 'На паузе',
                if (row['offer_day'] != null) 'Задание дня',
                "${row['rank']} · ${row['reward']} XP",
                if (row['minutes'] != null) "${row['minutes']} мин",
                if (row['priority'] == 2) 'Высокий приоритет',
                for (final field in ['traits', 'skills'])
                  if (row[field] != '') row[field] as String,
              ].join(' · ')),
              trailing: PopupMenuButton<String>(
                  enabled: enabled,
                  tooltip: 'Действия с заданием',
                  onSelected: (value) async {
                    switch (value) {
                      case 'history':
                        await history(row);
                      case 'reminder':
                        await pickReminder(context,
                            keyPrefix: row['id'].toString(),
                            title: row['title'] as String,
                            day: widget.day);
                      case 'pause':
                        await pause(row);
                      case 'focus':
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => FocusPage(
                                    task: row['title'] as String,
                                    minutes: row['minutes'] as int? ?? 15)));
                    }
                  },
                  itemBuilder: (_) => [
                        const PopupMenuItem(
                            value: 'history', child: Text('История')),
                        const PopupMenuItem(
                            value: 'reminder', child: Text('Напоминание')),
                        const PopupMenuItem(
                            value: 'focus', child: Text('Начать фокус')),
                        if (habit)
                          PopupMenuItem(
                              value: 'pause',
                              child: Text(row['paused'] == 1
                                  ? 'Возобновить'
                                  : 'Приостановить')),
                      ])),
      ],
    ]);
  }
}
