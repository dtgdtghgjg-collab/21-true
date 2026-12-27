import 'package:material_ui/material_ui.dart';

import 'journal.dart';

String _weightText(num? weight) => weight == null
    ? ''
    : weight.toString().replaceFirst(RegExp(r'\.0$'), '').replaceAll('.', ',');

class WorkoutLog extends StatefulWidget {
  const WorkoutLog({required this.day, super.key});
  final DateTime day;
  @override
  State<WorkoutLog> createState() => _WorkoutLogState();
}

class _WorkoutLogState extends State<WorkoutLog> {
  late var entries = load();
  Future<List<Map<String, Object?>>> load() async =>
      (await openJournal()).query('workout_entries',
          where: 'day>=? AND day<?',
          whereArgs: [
            dayKey(weekStart),
            dayKey(weekStart.add(const Duration(days: 7)))
          ],
          orderBy: 'day,id');

  DateTime get weekStart => DateTime.utc(widget.day.year, widget.day.month,
      widget.day.day - widget.day.weekday + 1);

  Future<void> edit([Map<String, Object?>? row]) async {
    final changed = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => _ExerciseForm(day: widget.day, entry: row)));
    if (mounted && changed == true) refresh();
  }

  void refresh() {
    setState(() {
      entries = load();
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: entries,
      builder: (context, result) {
        if (result.hasError) {
          return TextButton(
              onPressed: refresh,
              child: const Text('Не удалось открыть тренировку. Повторить'));
        }
        final rows = result.data;
        if (rows == null) return const LinearProgressIndicator();
        final daily = rows.where((row) => row['day'] == dayKey(widget.day));
        final days = rows.map((r) => r['day']).toSet().length;
        final sets = rows.fold(0, (sum, r) => sum + (r['sets'] as int));
        final reps = rows.fold(
            0, (sum, r) => sum + (r['sets'] as int) * (r['reps'] as int));
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                  onPressed: () => edit(),
                  icon: const Icon(Icons.add),
                  label: const Text('Записать упражнение')),
              ListTile(
                  title: const Text('Тренировки за неделю'),
                  subtitle: Text(
                      '${dayKey(weekStart)} — ${dayKey(weekStart.add(const Duration(days: 6)))}\nДней: $days · Подходов: $sets · Повторений: $reps')),
              if (daily.isEmpty)
                const ListTile(title: Text('За этот день упражнений пока нет')),
              for (final row in daily)
                ListTile(
                    title: Text(row['exercise'] as String),
                    subtitle: Text(
                        '${row['sets']} × ${row['reps']} · ${row['weight_kg'] == null ? 'без гантелей' : '${_weightText(row['weight_kg'] as num)} кг на гантель'}'),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => edit(row)),
            ]);
      });
}

class _ExerciseForm extends StatefulWidget {
  const _ExerciseForm({required this.day, this.entry});
  final DateTime day;
  final Map<String, Object?>? entry;
  @override
  State<_ExerciseForm> createState() => _ExerciseFormState();
}

class _ExerciseFormState extends State<_ExerciseForm> {
  final form = GlobalKey<FormState>();
  late final name =
      TextEditingController(text: widget.entry?['exercise'] as String?);
  late String sets = '${widget.entry?['sets'] ?? 1}',
      reps = '${widget.entry?['reps'] ?? 1}';
  late String weight = _weightText(widget.entry?['weight_kg'] as num?);
  late bool weighted = widget.entry?['weight_kg'] != null;
  bool busy = false;
  String? error;
  double? get kilograms => double.tryParse(weight.trim().replaceAll(',', '.'));
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> write({bool remove = false}) async {
    if (busy || (!remove && !form.currentState!.validate())) return;
    if (remove) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Удалить упражнение из журнала?'),
                  content: Text(widget.entry!['exercise'] as String),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Отмена')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Удалить'))
                  ]));
      if (!mounted || ok != true) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final db = await openJournal();
      final id = widget.entry?['id'];
      if (remove) {
        await db.delete('workout_entries', where: 'id=?', whereArgs: [id]);
      } else {
        final values = {
          'day': dayKey(widget.day),
          'exercise': name.text.trim(),
          'sets': int.parse(sets.trim()),
          'reps': int.parse(reps.trim()),
          'weight_kg': weighted ? kilograms : null
        };
        if (id == null) {
          await db.insert('workout_entries', values);
        } else {
          await db.update('workout_entries', values,
              where: 'id=?', whereArgs: [id]);
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Не удалось изменить журнал. Попробуй ещё раз.';
        });
      }
    }
  }

  String? positive(String? v) => (int.tryParse(v?.trim() ?? '') ?? 0) > 0
      ? null
      : 'Введи целое число больше нуля';

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text(
              widget.entry == null ? 'Запись упражнения' : 'Изменить запись')),
      body: SafeArea(
          child: Form(
              key: form,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                Text(MaterialLocalizations.of(context)
                    .formatFullDate(widget.day)),
                SwitchListTile(
                    title: const Text('С гантелями'),
                    value: weighted,
                    onChanged: (v) => setState(() => weighted = v)),
                Wrap(spacing: 6, children: [
                  for (final example in weighted
                      ? ['Сгибание рук', 'Тяга гантели', 'Жим гантелей']
                      : ['Приседания', 'Отжимания', 'Выпады'])
                    ActionChip(
                        label: Text(example),
                        onPressed: () => name.text = example)
                ]),
                TextFormField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Упражнение'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Введи название'
                        : null),
                TextFormField(
                    initialValue: sets,
                    decoration: const InputDecoration(labelText: 'Подходы'),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => sets = v,
                    validator: positive),
                TextFormField(
                    initialValue: reps,
                    decoration: const InputDecoration(
                        labelText: 'Повторения в подходе'),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => reps = v,
                    validator: positive),
                if (weighted)
                  TextFormField(
                      initialValue: weight,
                      decoration: const InputDecoration(
                          labelText: 'Вес одной гантели, кг'),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (v) => weight = v,
                      validator: (_) {
                        final kg = kilograms;
                        return kg != null && kg.isFinite && kg > 0
                            ? null
                            : 'Введи вес больше нуля';
                      }),
                if (error != null) Text(error!),
                FilledButton(
                    onPressed: busy ? null : () => write(),
                    child: const Text('Сохранить')),
                if (widget.entry != null)
                  TextButton(
                      onPressed: busy ? null : () => write(remove: true),
                      child: const Text('Удалить запись')),
              ]))));
}
