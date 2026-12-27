import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'reminder_picker.dart';

enum Measure {
  water('Вода', 'мл', 2000, 100),
  sleep('Сон', 'мин', 480, 15),
  steps('Шаги', 'шагов', 8000, 100);

  const Measure(this.label, this.unit, this.initialGoal, this.step);
  final String label, unit;
  final int initialGoal, step;
}

class MeasurePage extends StatefulWidget {
  const MeasurePage(this.kind, this.day, {this.exactDate = false, super.key});
  final bool exactDate;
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
  bool busy = true, loaded = false;
  String? status;
  Measure get kind => widget.kind;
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
    });
    try {
      final db = await openJournal();
      final rows = await db.query('measures',
          where: 'kind=? AND day<=?',
          whereArgs: [kind.name, dayKey(day)],
          orderBy: 'day DESC');
      if (!mounted) return;
      history = rows;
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
    final n = int.tryParse(amount.text), g = int.tryParse(goal.text);
    if (n == null || n < 0 || g == null || g <= 0) {
      setState(
          () => status = 'Введи целое значение от нуля и цель больше нуля.');
      return;
    }
    setState(() => busy = true);
    try {
      final db = await openJournal();
      await db.insert('measures',
          {'kind': kind.name, 'day': dayKey(day), 'amount': n, 'goal': g},
          conflictAlgorithm: ConflictAlgorithm.replace);
      if (!mounted) return;
      await load();
      if (loaded) status = 'Сохранено';
    } catch (_) {
      status = 'Не удалось сохранить запись.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = int.tryParse(amount.text) ?? 0,
        g = int.tryParse(goal.text) ?? kind.initialGoal;
    final max = [g, n, kind.step].reduce((a, b) => a > b ? a : b);
    final reminderDay = DateTime(
        day.year, day.month, day.day + (kind == Measure.sleep ? 1 : 0));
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
          if (loaded) ...[
            TextField(
                controller: goal,
                enabled: !busy,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => status = null),
                decoration: InputDecoration(labelText: 'Цель, ${kind.unit}')),
            TextField(
                controller: amount,
                enabled: !busy,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => status = null),
                decoration:
                    InputDecoration(labelText: 'За день, ${kind.unit}')),
            Slider(
                value: n.clamp(0, max).toDouble(),
                max: max.toDouble(),
                divisions: (max ~/ kind.step).clamp(1, 1000),
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                          amount.text = '${v.round()}';
                          status = null;
                        })),
            FilledButton(
                onPressed: busy ? null : save, child: const Text('Сохранить')),
            TextButton.icon(
                onPressed: busy
                    ? null
                    : () => pickReminder(context,
                        keyPrefix: kind.name,
                        title: kind.label,
                        day: reminderDay),
                icon: const Icon(Icons.notifications_outlined),
                label: Text('Напомнить ${dayKey(reminderDay)}')),
            ListTile(
                title: const Text('История'),
                subtitle: Text(
                    'Дней с выполненной целью: $hits из ${history.length}')),
          ],
          if (status != null) Text(status!),
          if (!busy && !loaded)
            TextButton(onPressed: load, child: const Text('Повторить')),
          for (final r in history)
            ListTile(
                title: Text(r['day'].toString()),
                trailing: Text("${r['amount']} / ${r['goal']} ${kind.unit}")),
        ]));
  }
}
