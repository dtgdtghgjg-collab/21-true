import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'app_audio.dart';
import 'projects.dart';
import 'reminder_picker.dart';
import 'reminder_page.dart';
import 'reminders.dart';
import 'activity_editor.dart';
import 'balance_rules.dart' show RewardMode, rankReward, maxManualReward;
import 'reward_sources.dart' show hasActiveSlowCycle;
import 'activity_progress.dart';
import 'measures.dart';
import 'focus.dart';

class Activities extends StatefulWidget {
  final DateTime day;
  final VoidCallback? onProgressChanged;
  const Activities({super.key, required this.day, this.onProgressChanged});

  @override
  State<Activities> createState() => _ActivitiesState();
}

class _ActivitiesState extends State<Activities> {
  List<Map<String, Object?>> rows = [];
  bool busy = true;
  bool slowRewards = false;
  String? slowStartDay;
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
    final changed = widget.onProgressChanged;
    try {
      final db = await openJournal();
      if (write != null) {
        await write(db, key);
        changed?.call();
      }
      rows = await activitiesOnDay(db, key);
      slowRewards = await hasActiveSlowCycle(db);
      slowStartDay = slowRewards
          ? (await db.query('character_cycles',
                  columns: ['start_day'],
                  where: "status='active' AND rule_version='slow_v2'",
                  limit: 1))
              .single['start_day'] as String
          : null;
    } on ScheduleProblem catch (problem) {
      notice(problem.message);
    } catch (_) {
      error =
          'Не удалось прочитать или изменить список. Обнови его и проверь отметки.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // A notification sync happens after the database write, not instead of it.
  Future<void> refreshSchedule(Future<void> Function(Database, String) write) =>
      refresh((db, day) async {
        await write(db, day);
        String? warning;
        try {
          final report = await syncReminderRules();
          if ((Platform.isIOS || Platform.isAndroid) &&
              report.permission == null) {
            warning = report.warning;
          }
        } catch (_) {
          warning = 'Не удалось обновить напоминания. Повтори в настройках.';
        }
        if (mounted && warning != null) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Расписание сохранено. $warning')));
        }
      });

  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<Map<String, Object?>?> currentDefinition(int id) async {
    final db = await openJournal();
    return (await activityDefinitions(db, DateTime.now()))
        .where((entry) => entry['id'] == id)
        .firstOrNull;
  }

  Future<void> edit(Map<String, Object?> row) async {
    try {
      final current = await currentDefinition(row['id'] as int);
      if (!mounted) return;
      if (current == null ||
          current['archived'] == 1 ||
          current['offer_day'] != null) {
        notice('Это задание сейчас недоступно для редактирования.');
        return;
      }
      final values = await Navigator.push<Map<String, Object?>>(
          context,
          MaterialPageRoute(
              builder: (_) => ActivityEditor(
                  DateTime.now(), current['habit'] == 1,
                  existing: current, slowRewards: slowRewards)));
      if (values == null || !mounted) return;
      await refreshSchedule(
          (db, day) => editActivity(db, current['id'] as int, values));
    } on ScheduleProblem catch (problem) {
      notice(problem.message);
    } catch (_) {
      notice('Не удалось открыть редактор задания.');
    }
  }

  Future<void> archive(Map<String, Object?> row, bool archived) async {
    try {
      final current = await currentDefinition(row['id'] as int);
      if (!mounted) return;
      if (current == null || current['offer_day'] != null) {
        notice('Это задание нельзя переместить в архив.');
        return;
      }
      if ((current['archived'] == 1) == archived) {
        notice(archived ? 'Задание уже в архиве.' : 'Задание уже активно.');
        return;
      }
      final accepted = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(archived ? 'В архив?' : 'Вернуть из архива?'),
                  content: Text('${current['title']}\n'
                      'Изменение действует с сегодняшнего дня. Прошлые отметки, начисления и история сохраняются.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Отмена')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(archived ? 'В архив' : 'Вернуть')),
                  ]));
      if (accepted != true || !mounted) return;
      await refreshSchedule(
          (db, day) => archiveActivity(db, current['id'] as int, archived));
    } on ScheduleProblem catch (problem) {
      notice(problem.message);
    } catch (_) {
      notice('Не удалось изменить архив задания.');
    }
  }

  Future<void> movePlan(Map<String, Object?> row, {String? target}) async {
    final from = dayKey(widget.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (DateTime.parse(from).isBefore(today)) {
      notice(
          'Переносить можно только незавершённые запланированные даты с сегодняшнего дня.');
      return;
    }
    if (target == null) {
      final selected = await showDatePicker(
          context: context,
          initialDate: DateTime.parse(from),
          firstDate: today,
          lastDate: DateTime(2200, 12, 31),
          helpText: 'Новая запланированная дата');
      if (selected == null || !mounted) return;
      target = dayKey(selected);
    }
    if (target == from || !mounted) return;
    final to = target;
    await refreshSchedule(
        (db, day) => movePlannedOccurrence(db, row['id'] as int, from, to));
  }

  Future<void> allActivities() async {
    if (!mounted || busy) return;
    setState(() => busy = true);
    try {
      final db = await openJournal();
      final definitions = (await activityDefinitions(db, DateTime.now()))
          .where((row) => row['offer_day'] == null)
          .toList()
        ..sort((a, b) {
          final order = (a['archived'] as int).compareTo(b['archived'] as int);
          return order != 0
              ? order
              : (a['title'] as String).compareTo(b['title'] as String);
        });
      if (!mounted) return;
      setState(() => busy = false);
      final choice = await showModalBottomSheet<
              ({Map<String, Object?> row, String action})>(
          context: context,
          isScrollControlled: true,
          builder: (context) => FractionallySizedBox(
              heightFactor: .85,
              child: SafeArea(
                  child: Column(children: [
                const ListTile(
                    title: Text('Все задания'),
                    subtitle: Text(
                        'Активные задания и архив. Предыдущие отметки остаются доступны.')),
                Expanded(
                    child: definitions.isEmpty
                        ? const Center(child: Text('Нет созданных заданий'))
                        : ListView.builder(
                            itemCount: definitions.length,
                            itemBuilder: (ctx, index) {
                              final entry = definitions[index],
                                  archived =
                                      definitions[index]['archived'] == 1;
                              void select(String action) => Navigator.pop(
                                  context, (row: entry, action: action));
                              return ListTile(
                                  leading: Text(entry['symbol'] as String),
                                  title: Text(entry['title'] as String),
                                  subtitle: Text([
                                    entry['habit'] == 1 ? 'Привычка' : 'Дейлик',
                                    if (archived) 'В архиве',
                                    'Начало ${entry['start_day']}',
                                  ].join(' · ')),
                                  onTap: () =>
                                      select(archived ? 'restore' : 'edit'),
                                  trailing: PopupMenuButton<String>(
                                      tooltip: 'Управление заданием',
                                      onSelected: select,
                                      itemBuilder: (_) => [
                                            if (archived)
                                              const PopupMenuItem(
                                                  value: 'restore',
                                                  child:
                                                      Text('Вернуть из архива'))
                                            else ...[
                                              const PopupMenuItem(
                                                  value: 'edit',
                                                  child: Text('Редактировать')),
                                              const PopupMenuItem(
                                                  value: 'archive',
                                                  child: Text('В архив')),
                                            ],
                                            const PopupMenuItem(
                                                value: 'history',
                                                child:
                                                    Text('История выполнений')),
                                            const PopupMenuItem(
                                                value: 'changes',
                                                child:
                                                    Text('Изменения отметок')),
                                            const PopupMenuItem(
                                                value: 'schedule',
                                                child:
                                                    Text('История расписания')),
                                          ]));
                            })),
              ]))));
      if (!mounted || choice == null) return;
      switch (choice.action) {
        case 'edit':
          await edit(choice.row);
        case 'archive':
          await archive(choice.row, true);
        case 'restore':
          await archive(choice.row, false);
        case 'history':
          await history(choice.row);
        case 'changes':
          await changes(choice.row);
        case 'schedule':
          await scheduleHistory(choice.row);
      }
    } catch (_) {
      notice('Не удалось открыть список всех заданий.');
    } finally {
      if (mounted && busy) setState(() => busy = false);
    }
  }

  Future<void> scheduleHistory(Map<String, Object?> row) async {
    try {
      final db = await openJournal();
      final revisions = await db.query('activity_revisions',
          where: 'activity_id=?',
          whereArgs: [row['id']],
          orderBy: 'effective_day DESC,id DESC');
      final changes = await db.query('activity_schedule_changes',
          where: 'activity_id=?', whereArgs: [row['id']], orderBy: 'id DESC');
      if (!mounted) return;
      final entries = <({String title, String detail, int? recordedAt})>[
        for (final revision in revisions)
          (
            title:
                '${revision['archived'] == 1 ? 'Архив' : 'Настройка'} · ${revision['title']}',
            detail: [
              'Действует с: ${revision['effective_day'] ?? 'ранее'}',
              'Начало ${revision['start_day']} · каждые ${revision['interval_days']} дн.',
            ].join('\n'),
            recordedAt: revision['recorded_at'] as int?,
          ),
        for (final change in changes)
          (
            title: switch (change['kind']) {
              'move' => 'Перенесено в плане',
              'pause' => 'Пауза',
              'resume' => 'Возобновление',
              _ => 'Изменение расписания'
            },
            detail: [
              if (change['old_day'] != null) 'С: ${change['old_day']}',
              if (change['new_day'] != null) 'На: ${change['new_day']}',
              if (change['original_day'] != null)
                'Исходная дата: ${change['original_day']}',
            ].join(' · '),
            recordedAt: change['recorded_at'] as int?,
          ),
      ]..sort((a, b) => (b.recordedAt ?? 0).compareTo(a.recordedAt ?? 0));
      await showModalBottomSheet<void>(
          context: context,
          builder: (context) => SafeArea(
                  child: Column(children: [
                ListTile(title: Text('История расписания · ${row['title']}')),
                Expanded(
                    child: entries.isEmpty
                        ? const Center(
                            child: Text('Изменений расписания пока нет'))
                        : ListView.builder(
                            itemCount: entries.length,
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              final format = MaterialLocalizations.of(context);
                              final time = entry.recordedAt == null
                                  ? null
                                  : DateTime.fromMillisecondsSinceEpoch(
                                      entry.recordedAt!);
                              return ListTile(
                                  title: Text(entry.title),
                                  subtitle: Text([
                                    entry.detail,
                                    time == null
                                        ? 'Время внесения неизвестно'
                                        : '${format.formatMediumDate(time)}, ${format.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
                                  ].join('\n')));
                            }))
              ])));
    } catch (_) {
      notice('Не удалось открыть историю расписания.');
    }
  }

  Future<void> add(bool habit) async {
    final values = await Navigator.push<Map<String, Object?>>(
        context,
        MaterialPageRoute(
            builder: (_) =>
                ActivityEditor(widget.day, habit, slowRewards: slowRewards)));
    if (values == null || !mounted) return;
    await refreshSchedule((db, day) async {
      await createActivity(db, values);
    });
  }

  String eventTimeLabel(BuildContext context, int? minute) => minute == null
      ? 'Не указано'
      : TimeOfDay(hour: minute ~/ 60, minute: minute % 60).format(context);

  Future<({String day, int? minute})?> editEventTime(
      Map<String, Object?> entry) async {
    var date = DateTime.parse(entry['day'] as String);
    var minute = entry['event_minute'] as int?;
    return showDialog<({String day, int? minute})>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, redraw) => AlertDialog(
                    title: const Text('Исправить отметку'),
                    scrollable: true,
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      ListTile(
                          title: const Text('Дата выполнения'),
                          subtitle: Text(MaterialLocalizations.of(context)
                              .formatMediumDate(date)),
                          onTap: () async {
                            final picked = await showDatePicker(
                                context: context,
                                initialDate: date,
                                firstDate: DateTime(1900),
                                lastDate: DateTime(2200, 12, 31));
                            if (picked != null && context.mounted) {
                              redraw(() => date = picked);
                            }
                          }),
                      ListTile(
                          title: const Text('Фактическое время'),
                          subtitle: Text(eventTimeLabel(context, minute)),
                          onTap: () async {
                            final current = minute;
                            final picked = await showTimePicker(
                                context: context,
                                initialTime: current == null
                                    ? TimeOfDay.now()
                                    : TimeOfDay(
                                        hour: current ~/ 60,
                                        minute: current % 60),
                                helpText: 'Время выполнения');
                            if (picked != null && context.mounted) {
                              redraw(() =>
                                  minute = picked.hour * 60 + picked.minute);
                            }
                          }),
                      if (minute != null)
                        TextButton(
                            onPressed: () => redraw(() => minute = null),
                            child: const Text('Оставить время неизвестным')),
                      const Text(
                          'Время выполнения и время внесения записи хранятся отдельно.'),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Отмена')),
                      FilledButton(
                          onPressed: () => Navigator.pop(
                              context, (day: dayKey(date), minute: minute)),
                          child: const Text('Сохранить')),
                    ])));
  }

  Future<void> history(Map<String, Object?> row) async {
    setState(() => busy = true);
    try {
      final db = await openJournal();
      final dates = await db.rawQuery('''
        SELECT c.day,d.event_minute,d.created_at,d.title AS event_title
        FROM completions c LEFT JOIN completion_details d USING(activity_id,day)
        WHERE c.activity_id=? AND c.day<=? ORDER BY c.day DESC
      ''', [row['id'], dayKey(widget.day)]);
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
      setState(() => busy = false);
      final original = await showModalBottomSheet<Map<String, Object?>>(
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
                      itemBuilder: (context, index) {
                        final entry = dates[index];
                        final created = entry['created_at'] as int?;
                        final format = MaterialLocalizations.of(context);
                        final recorded = created == null
                            ? null
                            : DateTime.fromMillisecondsSinceEpoch(created);
                        return ListTile(
                            isThreeLine: recorded != null ||
                                entry['event_title'] != row['title'],
                            leading: const Icon(Icons.check),
                            trailing: IconButton(
                                tooltip: 'Изменить дату и время выполнения',
                                icon: const Icon(Icons.edit_calendar_outlined),
                                onPressed: () => Navigator.pop(context, entry)),
                            title: Text(format.formatFullDate(
                                DateTime.parse(entry['day'] as String))),
                            subtitle: Text([
                              if (entry['event_title'] != null &&
                                  entry['event_title'] != row['title'])
                                'Задание: ${entry['event_title']}',
                              'Время выполнения: ${eventTimeLabel(context, entry['event_minute'] as int?)}',
                              if (recorded != null)
                                'Внесено: ${format.formatMediumDate(recorded)}, ${format.formatTimeOfDay(TimeOfDay.fromDateTime(recorded))}',
                            ].join('\n')));
                      })),
        ])),
      );
      if (original == null || !mounted) return;
      final selected = await editEventTime(original);
      final from = original['day'] as String;
      if (selected == null ||
          !mounted ||
          (selected.day == from &&
              selected.minute == original['event_minute'])) {
        return;
      }
      setState(() => busy = true);
      final changed = widget.onProgressChanged;
      final moved = await moveCompletion(
          db, row['id'] as int, from, selected.day,
          changeTime: true, eventMinute: selected.minute);
      if (moved) changed?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(moved
              ? 'Отметка исправлена.'
              : 'Исправление недоступно. Проверь расписание, паузу и отметки за выбранный день.')));
      await refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Не удалось открыть или изменить историю. Попробуй ещё раз.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openDetail(Widget page) async {
    final changed = widget.onProgressChanged;
    await Navigator.push<void>(
        context, MaterialPageRoute(builder: (_) => page));
    changed?.call();
  }

  Future<void> mark(int id, bool done) =>
      refresh((db, day) => setCompletion(db, id, day, done,
          onAward: done
              ? (_) {
                  unawaited(
                      AudioCoordinator.instance.playEvent(SoundEvent.reward));
                }
              : null));

  Future<void> changes(Map<String, Object?> row) async {
    try {
      final db = await openJournal();
      final changes = await db.rawQuery('''
        SELECT c.*,d.old_event_minute,d.new_event_minute,d.title AS event_title
        FROM completion_changes c LEFT JOIN completion_change_details d ON d.change_id=c.id
        WHERE c.activity_id=? ORDER BY c.id DESC
      ''', [row['id']]);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        builder: (context) {
          final format = MaterialLocalizations.of(context);
          return SafeArea(
              child: Column(children: [
            ListTile(title: Text('Изменения отметок · ${row['title']}')),
            Expanded(
                child: changes.isEmpty
                    ? const Center(child: Text('Изменений пока нет'))
                    : ListView.builder(
                        itemCount: changes.length,
                        itemBuilder: (context, index) {
                          final change = changes[index];
                          final from = change['old_day'];
                          final to = change['new_day'];
                          final time = DateTime.fromMillisecondsSinceEpoch(
                              change['recorded_at'] as int);
                          final oldMinute = change['old_event_minute'] as int?;
                          final newMinute = change['new_event_minute'] as int?;
                          return ListTile(
                            title: Text(from == null
                                ? 'Выполнено за $to'
                                : to == null
                                    ? 'Отменено за $from'
                                    : from == to
                                        ? 'Исправлено время за $to'
                                        : 'Перенесено с $from на $to'),
                            subtitle: Text([
                              if (change['event_title'] != null &&
                                  change['event_title'] != row['title'])
                                'Задание: ${change['event_title']}',
                              if (oldMinute != null || newMinute != null)
                                'Время выполнения: ${eventTimeLabel(context, oldMinute)} → ${eventTimeLabel(context, newMinute)}',
                              'Внесено: ${format.formatMediumDate(time)}, ${format.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
                            ].join('\n')),
                          );
                        })),
          ]));
        },
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Не удалось открыть историю изменений.')));
      }
    }
  }

  Future<void> pause(Map<String, Object?> row) => refreshSchedule((db, day) =>
      setActivityPaused(db, row['id'] as int, day, row['paused'] != 1));

  bool get beforeSlowCycle =>
      slowRewards &&
      slowStartDay != null &&
      dayKey(widget.day).compareTo(slowStartDay!) < 0;

  String rewardLabel(Map<String, Object?> row) {
    final rank = row['rank'];
    final reward = row['reward'];
    if (!slowRewards || row['done'] == 1) return '$rank · $reward XP';
    if (beforeSlowCycle) return '$rank · без XP нового цикла';
    if (row['reward_valid'] == false) {
      return '$rank · Исправь ранг или ручную награду (0–$maxManualReward XP)';
    }
    final effective = row['effective_reward'] ?? reward;
    return '$rank · $effective XP базово';
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !busy && error == null;
    final canPlan = dayKey(widget.day).compareTo(dayKey(DateTime.now())) >= 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, children: [
        ActionChip(
            label: const Text('Проекты'),
            onPressed: () => openDetail(const ProjectsPage())),
        ActionChip(
            label: const Text('Прогресс'),
            onPressed: () => openDetail(ProgressPage(widget.day))),
        ActionChip(
            label: const Text('Напоминания'),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const ReminderPage()))),
        ActionChip(
            label: const Text('Все задания'),
            onPressed: enabled ? allActivities : null),
        for (final m in Measure.values)
          ActionChip(
              label: Text(m.label),
              onPressed: () => openDetail(MeasurePage(m, widget.day))),
        ActionChip(
            label: const Text('Фокус'),
            onPressed: () => openDetail(const FocusPage())),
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
                subtitle: slowRewards
                    ? Text(beforeSlowCycle
                        ? 'Историческая дата · без XP нового цикла'
                        : 'F · базовая награда ${rankReward('F')} XP')
                    : null,
                trailing: const Icon(Icons.add),
                onTap: () => refreshSchedule((db, day) async {
                      final slow = await hasActiveSlowCycle(db);
                      await createActivity(db, {
                        'title': name,
                        'habit': 0,
                        'start_day': day,
                        'interval_days': 1,
                        'offer_day': day,
                        if (slow) 'rank': 'F',
                        if (slow) 'reward_mode': RewardMode.rank.name,
                        if (slow) 'reward': rankReward('F')
                      });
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
                  onChanged: enabled &&
                          ((row['archived'] != 1 &&
                                  row['paused'] != 1 &&
                                  row['reward_valid'] != false) ||
                              row['done'] == 1)
                      ? (v) => mark(row['id'] as int, v!)
                      : null),
              title: Text("${row['symbol']}  ${row['title']}"),
              subtitle: Text([
                if (row['paused'] == 1) 'На паузе',
                if (row['archived'] == 1) 'В архиве',
                if (row['planned_from'] != null)
                  'Перенесено с ${row['planned_from']}',
                if (row['offer_day'] != null) 'Задание дня',
                rewardLabel(row),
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
                      case 'changes':
                        await changes(row);
                      case 'edit':
                        await edit(row);
                      case 'archive':
                        await archive(row, true);
                      case 'restore':
                        await archive(row, false);
                      case 'schedule':
                        await scheduleHistory(row);
                      case 'movePlan':
                        await movePlan(row);
                      case 'undoMove':
                        await movePlan(row,
                            target: row['planned_from'] as String);
                      case 'reminder':
                        await pickReminder(context,
                            keyPrefix: row['id'].toString(),
                            title: row['title'] as String,
                            day: widget.day,
                            habit: row['habit'] == 1);
                      case 'pause':
                        await pause(row);
                      case 'focus':
                        await openDetail(FocusPage(
                            task: row['title'] as String,
                            minutes: row['minutes'] as int? ?? 15));
                    }
                  },
                  itemBuilder: (_) => [
                        const PopupMenuItem(
                            value: 'history', child: Text('История')),
                        const PopupMenuItem(
                            value: 'changes', child: Text('Изменения отметок')),
                        if (row['offer_day'] == null) ...[
                          const PopupMenuItem(
                              value: 'schedule',
                              child: Text('История расписания')),
                          if (row['archived'] == 1)
                            const PopupMenuItem(
                                value: 'restore',
                                child: Text('Вернуть из архива'))
                          else ...[
                            const PopupMenuItem(
                                value: 'edit', child: Text('Редактировать')),
                            const PopupMenuItem(
                                value: 'archive', child: Text('В архив')),
                            if (canPlan &&
                                row['done'] != 1 &&
                                row['paused'] != 1) ...[
                              const PopupMenuItem(
                                  value: 'movePlan',
                                  child:
                                      Text('Перенести запланированную дату')),
                              if (row['planned_from'] != null &&
                                  (row['planned_from'] as String)
                                          .compareTo(dayKey(DateTime.now())) >=
                                      0)
                                const PopupMenuItem(
                                    value: 'undoMove',
                                    child: Text('Вернуть исходную дату')),
                            ],
                          ],
                        ],
                        if (row['archived'] != 1) ...[
                          const PopupMenuItem(
                              value: 'reminder', child: Text('Напоминание')),
                          const PopupMenuItem(
                              value: 'focus', child: Text('Начать фокус')),
                        ],
                        if (habit && row['archived'] != 1)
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
