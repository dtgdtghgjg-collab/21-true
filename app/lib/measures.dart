import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'award_receipt.dart';
import 'app_audio.dart';
import 'reward_reconciliation.dart';
import 'reward_sources.dart';
import 'reminder_picker.dart';

enum Measure {
  water('Вода', 'мл', 2000, 100),
  sleep('Сон', 'мин', 480, 15),
  steps('Шаги', 'шагов', 8000, 100);

  const Measure(this.label, this.unit, this.initialGoal, this.step);
  final String label, unit;
  final int initialGoal, step;
}

DateTime measureReminderDay(Measure kind, DateTime recordDay) => DateTime(
    recordDay.year,
    recordDay.month,
    recordDay.day + (kind == Measure.sleep ? 1 : 0));

// The selected calendar day is the event date. Creation and correction times
// are factual instants, and are not inferred for rows written by older versions.
Future<bool> saveMeasure(
    Database db, Measure kind, DateTime eventDay, int amount, int goal,
    {DateTime? at, void Function(AwardReceipt)? onAward}) async {
  if (amount < 0 || goal <= 0) {
    throw ArgumentError('Дневное значение или цель недопустимы.');
  }
  final key = dayKey(eventDay);
  AwardReceipt? receipt;
  final changed = await db.transaction((tx) async {
    final whereArgs = [kind.name, key];
    const where = 'kind=? AND day=?';
    final current = await tx.query('measures',
        where: where, whereArgs: whereArgs, limit: 1);
    final old = current.firstOrNull;
    final observed = at ?? DateTime.now();
    // A measurement is an actual event, not a note or a future plan.
    // Existing rows are retained even if the system clock was adjusted.
    if (old == null && key.compareTo(dayKey(observed.toLocal())) > 0) {
      throw ArgumentError(
          'Будущая дата не может быть датой нового фактического измерения.');
    }
    if (old != null && old['amount'] == amount && old['goal'] == goal) {
      return false;
    }
    final checkpoint = onAward != null && amount >= goal
        ? await beginAwardReceiptIn(tx)
        : null;
    final stamp = observed.toUtc().millisecondsSinceEpoch;
    if (old == null) {
      await tx.insert('measures', {
        'kind': kind.name,
        'day': key,
        'amount': amount,
        'goal': goal,
      });
      await tx.insert('measure_metadata', {
        'kind': kind.name,
        'day': key,
        'created_at': stamp,
        'updated_at': stamp,
      });
    } else {
      // UPDATE keeps the metadata foreign key; REPLACE would delete it.
      await tx.update('measures', {'amount': amount, 'goal': goal},
          where: where, whereArgs: whereArgs);
      final changed = await tx.update('measure_metadata', {'updated_at': stamp},
          where: where, whereArgs: whereArgs);
      if (changed == 0) {
        await tx.insert('measure_metadata', {
          'kind': kind.name,
          'day': key,
          'created_at': null,
          'updated_at': stamp,
        });
      }
    }
    // Stable identity and ledger projection are updated in the same fact
    // transaction. Old facts cannot be claimed by a new character cycle.
    final source = old == null
        ? await bindMeasureSource(tx, kind.name, key, at: observed)
        : await bindHistoricalMeasureSource(tx, kind.name, key);
    await reconcileRewards(tx, at: observed);
    if (onAward != null && amount >= goal) {
      if (checkpoint != null) {
        receipt = await readAwardReceiptIn(tx, checkpoint, sourceIds: [source]);
      } else if (kind == Measure.steps &&
          (old == null || (old['amount'] as int) < (old['goal'] as int)) &&
          key.compareTo(dayKey(observed.toLocal())) <= 0) {
        // Frozen V1 adds exactly 1 XP for a reached steps record.
        try {
          if (!await hasActiveSlowCycle(tx)) {
            receipt = const AwardReceipt.legacy(xp: 1, pesetas: 0);
          }
        } catch (_) {
          // Optional cue remains silent when ownership cannot be verified.
        }
      }
    }
    return true;
  });
  notifyCommittedAward(receipt, onAward);
  return changed;
}

Future<List<Map<String, Object?>>> readMeasureHistory(
        DatabaseExecutor db, Measure kind, DateTime through) =>
    db.rawQuery('''
  SELECT m.*, md.created_at, md.updated_at
  FROM measures m LEFT JOIN measure_metadata md
    ON md.kind=m.kind AND md.day=m.day
  WHERE m.kind=? AND m.day<=?
  ORDER BY m.day DESC
''', [kind.name, dayKey(through)]);

enum MeasureXpScope { currentCycle, historical, beforeCycle, futureDate }

typedef MeasureXpView = ({MeasureXpScope scope, int xp});

// This is a read-only projection of confirmed ledger entries, never a
// prospective calculation from an unsaved amount or goal.
Future<MeasureXpView?> readMeasureXp(
    DatabaseExecutor db, Measure kind, DateTime eventDay,
    {DateTime? at}) async {
  final cycles = await db.query('character_cycles',
      columns: ['id', 'start_day'],
      where: "status='active' AND rule_version='slow_v2'");
  if (cycles.isEmpty) return null;
  final cycle = cycles.single;
  final cycleId = cycle['id'] as int;
  final start = cycle['start_day'] as String;
  final day = dayKey(eventDay);
  final fact = (await db.rawQuery('''
    SELECT m.day,s.id AS source_id,s.cycle_id,s.rule_version,s.kind AS source_kind,
      s.active,s.event_day,q.owner_cycle_id,q.last_source_id
    FROM measures m
      LEFT JOIN measure_source_links l ON l.kind=m.kind AND l.day=m.day
      LEFT JOIN reward_sources s ON s.id=l.source_id
      LEFT JOIN measure_day_claims q ON q.kind=m.kind AND q.day=m.day
    WHERE m.kind=? AND m.day=?
  ''', [kind.name, day])).firstOrNull;
  if (fact != null &&
      (day.compareTo(start) < 0 ||
          fact['cycle_id'] != cycleId ||
          fact['rule_version'] != 'slow_v2' ||
          fact['source_kind'] != 'measure' ||
          fact['active'] != 1 ||
          fact['event_day'] != day ||
          fact['owner_cycle_id'] != cycleId ||
          fact['last_source_id'] != fact['source_id'])) {
    return (scope: MeasureXpScope.historical, xp: 0);
  }
  if (day.compareTo(dayKey((at ?? DateTime.now()).toLocal())) > 0) {
    return (scope: MeasureXpScope.futureDate, xp: 0);
  }
  if (day.compareTo(start) < 0) {
    return (scope: MeasureXpScope.beforeCycle, xp: 0);
  }
  final sourceId = fact?['source_id'];
  if (sourceId == null) {
    return (scope: MeasureXpScope.currentCycle, xp: 0);
  }
  final award = (await db.rawQuery('''
    SELECT coalesce(sum(delta),0) AS xp
    FROM reward_ledger
    WHERE cycle_id=? AND source_id=? AND entry_type='award'
      AND asset='xp' AND effective_day=?
  ''', [cycleId, sourceId, day])).single;
  return (scope: MeasureXpScope.currentCycle, xp: award['xp'] as int);
}

String _measureXpLabel(MeasureXpView reward) => switch (reward.scope) {
      MeasureXpScope.currentCycle =>
        'Подтверждено за сохранённые данные: ${reward.xp} XP',
      MeasureXpScope.historical => 'Историческая запись, без XP нового цикла',
      MeasureXpScope.beforeCycle =>
        'Дата до начала нового цикла, без нового XP',
      MeasureXpScope.futureDate =>
        'Будущая дата, без XP за фактическое измерение',
    };

String? _metadataSubtitle(BuildContext context, Map<String, Object?> row) {
  final localizations = MaterialLocalizations.of(context);
  String? label(Object? value) {
    if (value is! int ||
        value < -8640000000000000 ||
        value > 8640000000000000) {
      return null;
    }
    final time =
        DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    return '${localizations.formatCompactDate(time)}, '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
  }

  final created = label(row['created_at']);
  final updated = label(row['updated_at']);
  final lines = [
    if (created != null) 'Внесено: $created',
    if (updated != null && row['updated_at'] != row['created_at'])
      'Изменено: $updated',
  ];
  return lines.isEmpty ? null : lines.join('\n');
}

class MeasurePage extends StatefulWidget {
  const MeasurePage(this.kind, this.day,
      {this.exactDate = false, this.clock = DateTime.now, super.key});
  final bool exactDate;
  final DateTime Function() clock;
  final Measure kind;
  final DateTime day;
  @override
  State<MeasurePage> createState() => _MeasurePageState();
}

class _MeasurePageState extends State<MeasurePage> {
  late DateTime day = DateTime(
      widget.day.year,
      widget.day.month,
      widget.day.day -
          (widget.kind == Measure.sleep && !widget.exactDate ? 1 : 0));
  final amount = TextEditingController(), goal = TextEditingController();
  List<Map<String, Object?>> history = [];
  MeasureXpView? rewardView;
  bool busy = true, loaded = false;
  String? status;
  Measure get kind => widget.kind;
  bool get actualDay =>
      dayKey(day).compareTo(dayKey(widget.clock().toLocal())) <= 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    amount.dispose();
    goal.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      loaded = false;
      status = null;
      rewardView = null;
    });
    try {
      final db = await openJournal();
      final snapshot = await db.transaction((tx) async => (
            rows: await readMeasureHistory(tx, kind, day),
            reward: await readMeasureXp(tx, kind, day, at: widget.clock()),
          ));
      if (!mounted) return;
      final rows = snapshot.rows;
      history = rows;
      rewardView = snapshot.reward;
      amount.text = rows.isNotEmpty && rows.first['day'] == dayKey(day)
          ? rows.first['amount'].toString()
          : '0';
      goal.text = rows.isEmpty
          ? kind.initialGoal.toString()
          : rows.first['goal'].toString();
      loaded = true;
    } catch (_) {
      status = 'Не удалось загрузить записи.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (!actualDay) return;
    final n = int.tryParse(amount.text), g = int.tryParse(goal.text);
    if (n == null || n < 0 || g == null || g <= 0) {
      setState(
          () => status = 'Введи целое значение от нуля и цель больше нуля.');
      return;
    }
    setState(() => busy = true);
    try {
      final db = await openJournal();
      final changed = await saveMeasure(db, kind, day, n, g, at: widget.clock(),
          onAward: (_) {
        unawaited(AudioCoordinator.instance.playEvent(SoundEvent.reward));
      });
      if (!mounted) return;
      await load();
      if (loaded) status = changed ? 'Сохранено' : 'Без изменений';
    } catch (_) {
      status = 'Не удалось сохранить запись.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _historyTile(Map<String, Object?> row) {
    final subtitle = _metadataSubtitle(context, row);
    return ListTile(
        title: Text(row['day'].toString()),
        subtitle: subtitle == null ? null : Text(subtitle),
        isThreeLine: subtitle?.contains('\n') == true,
        trailing: Text("${row['amount']} / ${row['goal']} ${kind.unit}"));
  }

  @override
  Widget build(BuildContext context) {
    final n = int.tryParse(amount.text) ?? 0,
        g = int.tryParse(goal.text) ?? kind.initialGoal;
    final max = [g, n, kind.step].reduce((a, b) => a > b ? a : b);
    final reminderDay = measureReminderDay(kind, day);
    final hits =
        history.where((r) => (r['amount'] as int) >= (r['goal'] as int)).length;
    return Scaffold(
        appBar: AppBar(title: Text(kind.label)),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          ListTile(
              title: Text(dayKey(day)),
              subtitle: kind == Measure.sleep
                  ? const Text('Сон относится к дате отхода ко сну')
                  : null,
              trailing: const Icon(Icons.calendar_month),
              onTap: busy
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                          context: context,
                          initialDate: day,
                          firstDate: DateTime(1899),
                          lastDate: DateTime(2200));
                      if (!mounted || picked == null) return;
                      day = picked;
                      await load();
                    }),
          if (busy) const LinearProgressIndicator(),
          if (!actualDay)
            const Text(
                'Будущая дата: фактическое измерение пока недоступно. Можно просмотреть старую запись или настроить напоминание.'),
          if (loaded) ...[
            TextField(
                controller: goal,
                enabled: !busy && actualDay,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => status = null),
                decoration: InputDecoration(labelText: 'Цель, ${kind.unit}')),
            TextField(
                controller: amount,
                enabled: !busy && actualDay,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => status = null),
                decoration:
                    InputDecoration(labelText: 'За день, ${kind.unit}')),
            Slider(
                value: n.clamp(0, max).toDouble(),
                max: max.toDouble(),
                divisions: (max ~/ kind.step).clamp(1, 1000),
                onChanged: busy || !actualDay
                    ? null
                    : (v) => setState(() {
                          amount.text = '${v.round()}';
                          status = null;
                        })),
            FilledButton(
                onPressed: busy || !actualDay ? null : save,
                child: const Text('Сохранить')),
            if (rewardView != null) Text(_measureXpLabel(rewardView!)),
            TextButton.icon(
                onPressed: busy
                    ? null
                    : () => pickReminder(context,
                        keyPrefix: kind.name,
                        title: kind.label,
                        day: reminderDay,
                        allowDaily: kind != Measure.steps),
                icon: const Icon(Icons.notifications_outlined),
                label: Text(kind == Measure.steps
                    ? 'Напомнить ${dayKey(reminderDay)}'
                    : 'Настроить напоминание')),
            ListTile(
                title: const Text('История'),
                subtitle: Text(
                    'Дней с выполненной целью: $hits из ${history.length}')),
          ],
          if (status != null) Text(status!),
          if (!busy && !loaded)
            TextButton(onPressed: load, child: const Text('Повторить')),
          for (final r in history) _historyTile(r),
        ]));
  }
}
