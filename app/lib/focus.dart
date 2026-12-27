import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';
import 'journal.dart';

class FocusPage extends StatefulWidget {
  const FocusPage({this.task = '', this.minutes = 15, super.key});
  final String task;
  final int minutes;
  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> {
  late final task = TextEditingController(text: widget.task),
      duration = TextEditingController(text: '${widget.minutes}');
  Timer? timer;
  List<Map<String, Object?>> history = [];
  Map<String, Object?>? active;
  bool busy = true, loaded = false;
  String? error;
  int get now => DateTime.now().millisecondsSinceEpoch;
  @override
  void initState() {
    super.initState();
    update();
  }

  @override
  void dispose() {
    timer?.cancel();
    task.dispose();
    duration.dispose();
    super.dispose();
  }

  void tick(Timer t) {
    if (!mounted || active == null || busy) return;
    if (now >= (active!['ends'] as int)) {
      update();
    } else {
      setState(() {});
    }
  }

  Future<void> update([Future<void> Function(Transaction)? change]) async {
    timer?.cancel();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final db = await openJournal();
      await db.transaction((tx) async {
        await tx.update('focus', {'active': 0},
            where: 'active=1 AND ends<=?', whereArgs: [now]);
        if (change != null) await change(tx);
        final runs = await tx.query('focus', where: 'active=1');
        active = runs.firstOrNull;
        history =
            await tx.query('focus', where: 'active=0', orderBy: 'started DESC');
      });
      loaded = true;
    } catch (_) {
      loaded = false;
      error = 'Не удалось обновить таймер. Повтори загрузку.';
    } finally {
      if (mounted) {
        if (loaded && active != null) {
          timer = Timer.periodic(const Duration(seconds: 1), tick);
        }
        setState(() => busy = false);
      }
    }
  }

  void start() {
    final minutes = int.tryParse(duration.text);
    if (minutes == null || minutes < 1 || minutes > 1440) {
      setState(() => error = 'Выбери длительность от 1 до 1440 минут.');
      return;
    }
    final time = DateTime.now();
    update((tx) async {
      await tx.insert('focus', {
        'task': task.text.trim(),
        'started': time.millisecondsSinceEpoch,
        'ends': time.add(Duration(minutes: minutes)).millisecondsSinceEpoch,
        'day': dayKey(time),
        'active': 1
      });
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
                    : () => update((tx) async {
                          await tx.delete('focus',
                              where: 'id=? AND active=1',
                              whereArgs: [run['id']]);
                        }),
                child: const Text('Прервать сессию')),
          ],
          ListTile(
              title: const Text('Завершённые сессии'),
              subtitle: Text(
                  'Всего минут: ${history.fold<int>(0, (n, r) => n + minutes(r))} · XP: ${history.length}')),
          for (final r in history)
            ListTile(
                title: Text((r['task'] as String).isEmpty
                    ? 'Фокус'
                    : r['task'] as String),
                subtitle: Text(r['day'] as String),
                trailing: Text('${minutes(r)} мин')),
        ]));
  }
}
