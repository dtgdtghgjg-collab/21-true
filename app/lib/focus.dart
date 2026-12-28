import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';
import 'journal.dart';
import 'award_receipt.dart';
import 'app_audio.dart';
import 'reward_reconciliation.dart';
import 'reward_sources.dart';

Future<int?> _activeFocusXp(DatabaseExecutor tx, List<Object> dateArgs) async {
  final cycles = await tx.query('character_cycles',
      columns: ['id'], where: "status='active' AND rule_version='slow_v2'");
  if (cycles.isEmpty) return null;
  final cycleId = cycles.single['id'] as int;
  final row = (await tx.rawQuery('''
    SELECT coalesce(sum(l.delta),0) AS xp
    FROM reward_ledger l JOIN reward_sources s ON s.id=l.source_id
    WHERE l.cycle_id=? AND l.entry_type='award' AND l.asset='xp' AND s.kind='focus'
    ${dateArgs.isEmpty ? '' : 'AND l.effective_day BETWEEN ? AND ?'}
  ''', [cycleId, ...dateArgs])).single;
  return row['xp'] as int;
}

class FocusPage extends StatefulWidget {
  const FocusPage(
      {this.task = '',
      this.minutes = 15,
      this.clock = DateTime.now,
      super.key});
  final String task;
  final int minutes;
  final DateTime Function() clock;
  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> with WidgetsBindingObserver {
  static const pageSize = 20;
  static const periods = {
    0: 'Вся история',
    1: 'Сегодня',
    7: 'Последние 7 дней',
    30: 'Последние 30 дней',
  };
  late final task = TextEditingController(text: widget.task),
      duration = TextEditingController(text: '${widget.minutes}');
  Timer? timer;
  List<Map<String, Object?>> history = [];
  Map<String, Object?>? active;
  int historyDays = 0, page = 0, completedCount = 0, totalMinutes = 0;
  int? awardedXp;
  String? historyDay, error;
  bool busy = false, loaded = false, foreground = true;
  int get now => widget.clock().millisecondsSinceEpoch;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    task.dispose();
    duration.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    timer?.cancel();
    if (foreground) update();
  }

  void scheduleTick() {
    if (!loaded || !foreground) return;
    final time = widget.clock();
    if (historyDays != 0 && dayKey(time) != historyDay) {
      timer = Timer(Duration.zero, update);
    } else if (active != null) {
      timer = Timer.periodic(const Duration(seconds: 1), tick);
    } else if (historyDays != 0) {
      // Refresh a bounded period at local midnight, without a background tick.
      final midnight = DateTime(time.year, time.month, time.day + 1);
      timer = Timer(midnight.difference(time), update);
    }
  }

  void tick(Timer t) {
    if (!mounted || active == null || busy) return;
    if (now >= (active!['ends'] as int)) {
      update(foregroundCompletionId: foreground ? active!['id'] as int : null);
    } else if (historyDays != 0 && dayKey(widget.clock()) != historyDay) {
      update();
    } else {
      setState(() {});
    }
  }

  Future<void> update(
      {Future<void> Function(Transaction)? change,
      int? foregroundCompletionId}) async {
    if (!mounted || busy) return;
    timer?.cancel();
    final time = widget.clock(), today = dayKey(time);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final db = await openJournal();
      final result = await db.transaction((tx) async {
        // Only a timer tick that observes actual foreground expiry may cue.
        // Initial loads, resume, list refresh, start/cancel never request one.
        final checkpoint = foregroundCompletionId != null && foreground
            ? await beginAwardReceiptIn(tx)
            : null;
        int? awardSource;
        if (checkpoint != null) {
          try {
            final row = (await tx.rawQuery('''
              SELECT l.source_id FROM focus f JOIN focus_source_links l ON l.focus_id=f.id
              WHERE f.id=? AND f.active=1 AND f.ends<=?
            ''', [foregroundCompletionId, time.millisecondsSinceEpoch]))
                .singleOrNull;
            awardSource = row?['source_id'] as int?;
          } catch (_) {
            // Sound evidence is optional; the focus fact remains authoritative.
          }
        }
        await tx.update('focus', {'active': 0},
            where: 'active=1 AND ends<=?',
            whereArgs: [time.millisecondsSinceEpoch]);
        if (change != null) await change(tx);
        await reconcileRewards(tx, at: time);
        final receipt = awardSource == null
            ? null
            : await readAwardReceiptIn(tx, checkpoint,
                sourceIds: [awardSource]);
        final runs = await tx.query('focus', where: 'active=1');
        var where = 'active=0';
        final args = <Object>[];
        if (historyDays != 0) {
          where += ' AND day BETWEEN ? AND ?';
          final date = DateTime.utc(time.year, time.month, time.day);
          args.addAll(
              [dayKey(date.subtract(Duration(days: historyDays - 1))), today]);
        }
        final stats = (await tx.rawQuery(
                'SELECT count(*) AS n, coalesce(sum((ends-started)/60000),0) AS minutes FROM focus WHERE $where',
                args))
            .single;
        final count = stats['n'] as int;
        final currentPage =
            page.clamp(0, count == 0 ? 0 : (count - 1) ~/ pageSize);
        final rows = await tx.query('focus',
            where: where,
            whereArgs: args,
            orderBy: 'started DESC,id DESC',
            limit: pageSize,
            offset: currentPage * pageSize);
        return (
          active: runs.firstOrNull,
          history: rows,
          count: count,
          minutes: stats['minutes'] as int,
          awardedXp: await _activeFocusXp(tx, args),
          page: currentPage,
          receipt: receipt,
        );
      });
      if (!mounted) return;
      if (foreground) {
        notifyCommittedAward(result.receipt, (_) {
          unawaited(AudioCoordinator.instance.playEvent(SoundEvent.reward));
        });
      }
      active = result.active;
      history = result.history;
      completedCount = result.count;
      totalMinutes = result.minutes;
      awardedXp = result.awardedXp;
      page = result.page;
      historyDay = today;
      loaded = true;
    } catch (_) {
      loaded = false;
      error = 'Не удалось обновить таймер. Повтори загрузку.';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        scheduleTick();
      }
    }
  }

  void start() {
    final minutes = int.tryParse(duration.text);
    if (minutes == null || minutes < 1 || minutes > 1440) {
      setState(() => error = 'Выбери длительность от 1 до 1440 минут.');
      return;
    }
    final time = widget.clock();
    final title = task.text.trim();
    update(change: (tx) async {
      final id = await tx.insert('focus', {
        'task': title,
        'started': time.millisecondsSinceEpoch,
        'ends': time.add(Duration(minutes: minutes)).millisecondsSinceEpoch,
        'day': dayKey(time),
        'active': 1
      });
      await bindFocusSource(tx, id, at: time);
    });
  }

  @override
  Widget build(BuildContext context) {
    final run = active;
    final seconds = run == null
        ? 0
        : (((run['ends'] as int) - now) / 1000).ceil().clamp(0, 86400);
    int minutes(Map<String, Object?> row) =>
        ((row['ends'] as int) - (row['started'] as int)) ~/ 60000;
    return Scaffold(
        appBar: AppBar(title: const Text('Фокус')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          if (!loaded && !busy)
            TextButton(
                onPressed: update, child: const Text('Повторить загрузку')),
          if (loaded && run == null) ...[
            TextField(
                controller: task,
                decoration:
                    const InputDecoration(labelText: 'Над чем работаешь?')),
            TextField(
                controller: duration,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Длительность, мин')),
            FilledButton(
                onPressed: busy ? null : start,
                child: const Text('Начать сессию')),
          ],
          if (loaded && run != null) ...[
            Text(run['task'] as String, textAlign: TextAlign.center),
            Text(
                '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.displayMedium),
            OutlinedButton(
                onPressed: busy
                    ? null
                    : () => update(change: (tx) async {
                          final id = run['id'] as int;
                          final pending = await tx.query('focus',
                              where: 'id=? AND active=1',
                              whereArgs: [id],
                              limit: 1);
                          // update() has already closed expired timers; a late
                          // cancel must not undo a completed session.
                          if (pending.isNotEmpty) {
                            await deactivateFocusSource(tx, id);
                            await tx.delete('focus',
                                where: 'id=? AND active=1', whereArgs: [id]);
                          }
                        }),
                child: const Text('Прервать сессию')),
          ],
          if (loaded) ...[
            ListTile(
                title: const Text('Завершённые сессии'),
                subtitle: Text(awardedXp == null
                    ? 'Всего минут: $totalMinutes · XP: $completedCount'
                    : 'Всего минут: $totalMinutes · XP цикла: $awardedXp')),
            DropdownButton<int>(
                value: historyDays,
                isExpanded: true,
                items: [
                  for (final entry in periods.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value))
                ],
                onChanged: busy
                    ? null
                    : (value) {
                        if (value == null || value == historyDays) return;
                        historyDays = value;
                        page = 0;
                        update();
                      }),
            Text('Сессий: $completedCount'),
            if (completedCount > pageSize)
              Row(children: [
                IconButton(
                    tooltip: 'Предыдущая страница',
                    onPressed: busy || page == 0
                        ? null
                        : () {
                            page--;
                            update();
                          },
                    icon: const Icon(Icons.chevron_left)),
                Expanded(
                    child: Text(
                        'Страница ${page + 1} из ${(completedCount + pageSize - 1) ~/ pageSize}',
                        textAlign: TextAlign.center)),
                IconButton(
                    tooltip: 'Следующая страница',
                    onPressed: busy || (page + 1) * pageSize >= completedCount
                        ? null
                        : () {
                            page++;
                            update();
                          },
                    icon: const Icon(Icons.chevron_right)),
              ]),
            for (final r in history)
              ListTile(
                  title: Text((r['task'] as String).isEmpty
                      ? 'Фокус'
                      : r['task'] as String),
                  subtitle: Text(r['day'] as String),
                  trailing: Text('${minutes(r)} мин')),
          ],
        ]));
  }
}
