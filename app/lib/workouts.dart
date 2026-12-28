import 'package:material_ui/material_ui.dart';

import 'journal.dart';
import 'workout_catalog.dart';
import 'workout_storage.dart';

String _weightText(num? weight) => weight == null
    ? ''
    : weight.toString().replaceFirst(RegExp(r'\.0$'), '').replaceAll('.', ',');

class WorkoutLog extends StatefulWidget {
  const WorkoutLog({required this.day, super.key});
  final DateTime day;
  @override
  State<WorkoutLog> createState() => _WorkoutLogState();
}

typedef _WorkoutWeek = ({
  List<Map<String, Object?>> rows,
  Map<int, Map<String, String>> fields
});

class _WorkoutLogState extends State<WorkoutLog> {
  late var entries = load();
  Future<_WorkoutWeek> load() async {
    final db = await openJournal();
    final range = [
      dayKey(weekStart),
      dayKey(weekStart.add(const Duration(days: 7)))
    ];
    return db.transaction((tx) async {
      final rows = await tx.rawQuery(
          'SELECT w.*,m.created_at,m.updated_at FROM workout_entries w '
          'LEFT JOIN workout_metadata m ON m.entry_id=w.id '
          'WHERE w.day>=? AND w.day<? ORDER BY w.day,w.id',
          range);
      final fields = <int, Map<String, String>>{};
      for (final row in await tx.rawQuery(
          'SELECT f.* FROM workout_fields f JOIN workout_entries w '
          'ON w.id=f.entry_id WHERE w.day>=? AND w.day<? '
          'ORDER BY f.entry_id,f.name',
          range)) {
        (fields[row['entry_id'] as int] ??= {})[row['name'] as String] =
            row['value'] as String;
      }
      return (rows: rows, fields: fields);
    });
  }

  DateTime get weekStart => DateTime.utc(widget.day.year, widget.day.month,
      widget.day.day - widget.day.weekday + 1);

  Future<void> edit(
      [Map<String, Object?>? row,
      Map<String, String> fields = const {}]) async {
    final changed = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) =>
                _ExerciseForm(day: widget.day, entry: row, fields: fields)));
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
        final week = result.data;
        if (week == null) return const LinearProgressIndicator();
        final rows = week.rows;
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
                entryTile(row, week.fields[row['id']] ?? const {}),
            ]);
      });

  Widget entryTile(Map<String, Object?> row, Map<String, String> fields) =>
      ListTile(
          title: Text(row['exercise'] as String),
          isThreeLine: fields.isNotEmpty,
          subtitle: Text(
              [
                '${row['sets']} × ${row['reps']} · ${row['weight_kg'] == null ? 'без гантелей' : '${_weightText(row['weight_kg'] as num)} кг на гантель'}',
                if (fields.isNotEmpty)
                  fields.entries.map((f) => '${f.key}: ${f.value}').join(' · ')
              ].join('\n'),
              maxLines: fields.isEmpty ? 1 : 2,
              overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => edit(row, fields));
}

class _ExerciseForm extends StatefulWidget {
  const _ExerciseForm({required this.day, this.entry, this.fields = const {}});
  final DateTime day;
  final Map<String, Object?>? entry;
  final Map<String, String> fields;
  @override
  State<_ExerciseForm> createState() => _ExerciseFormState();
}

class _WorkoutFieldDraft {
  _WorkoutFieldDraft(this.name, this.value);
  String name, value;
}

class _ExerciseFormState extends State<_ExerciseForm> {
  final form = GlobalKey<FormState>();
  late final name =
      TextEditingController(text: widget.entry?['exercise'] as String?);
  late String sets = '${widget.entry?['sets'] ?? 1}',
      reps = '${widget.entry?['reps'] ?? 1}';
  late String weight = _weightText(widget.entry?['weight_kg'] as num?);
  late bool weighted = widget.entry?['weight_kg'] != null;
  late final parameters = [
    for (final field in widget.fields.entries)
      _WorkoutFieldDraft(field.key, field.value)
  ];
  bool busy = false;
  String? error;
  double? get kilograms => double.tryParse(weight.trim().replaceAll(',', '.'));
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  String? draftProblem() {
    if (name.text.trim().isEmpty) return 'Укажи название упражнения.';
    if (positive(sets) != null || positive(reps) != null) {
      return 'Проверь число подходов и повторений.';
    }
    final kg = kilograms;
    if (weighted && (kg == null || !kg.isFinite || kg <= 0)) {
      return 'Проверь вес одной гантели.';
    }
    final keys = <String>{};
    for (final field in parameters) {
      if (field.name.trim().isEmpty || field.value.trim().isEmpty) {
        return 'Параметры требуют названия и значения.';
      }
      if (!keys.add(workoutFieldKey(field.name))) {
        return 'Названия параметров не должны повторяться.';
      }
    }
    return null;
  }

  Future<void> chooseExercise() async {
    final preset = await Navigator.push<WorkoutPreset>(
        context, MaterialPageRoute(builder: (_) => const WorkoutCatalog()));
    if (!mounted || preset == null) return;
    setState(() {
      name.text = preset.name;
      weighted = preset.dumbbells;
    });
  }

  String recordedAt(Object? value) {
    if (value == null) return 'неизвестно';
    final time = DateTime.fromMillisecondsSinceEpoch(value as int);
    final format = MaterialLocalizations.of(context);
    return '${format.formatMediumDate(time)}, ${format.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
  }

  Future<void> write({bool remove = false}) async {
    if (busy) return;
    if (!remove) {
      final problem = draftProblem();
      final visibleValid = form.currentState?.validate() ?? false;
      if (problem != null || !visibleValid) {
        setState(() => error = problem ?? 'Проверь заполнение полей.');
        return;
      }
    }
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
      final id = widget.entry?['id'] as int?;
      if (remove) {
        await db.delete('workout_entries', where: 'id=?', whereArgs: [id]);
      } else {
        await saveWorkoutEntry(db,
            id: id,
            day: widget.entry?['day'] as String? ?? dayKey(widget.day),
            exercise: name.text,
            sets: int.parse(sets.trim()),
            reps: int.parse(reps.trim()),
            weightKg: weighted ? kilograms : null,
            fields: {for (final field in parameters) field.name: field.value});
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
                if (widget.entry != null) ...[
                  Text('Создано: ${recordedAt(widget.entry!['created_at'])}'),
                  Text('Изменено: ${recordedAt(widget.entry!['updated_at'])}'),
                ],
                SwitchListTile(
                    title: const Text('С гантелями'),
                    value: weighted,
                    onChanged: (v) => setState(() => weighted = v)),
                Wrap(spacing: 6, children: [
                  for (final example in workoutPresets[
                          weighted ? 'Гантели' : 'Собственный вес']!
                      .take(3))
                    ActionChip(
                        label: Text(example),
                        onPressed: () => name.text = example)
                ]),
                TextButton.icon(
                    onPressed: chooseExercise,
                    icon: const Icon(Icons.search),
                    label: const Text('Каталог упражнений')),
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
                const SizedBox(height: 12),
                const Text('Свои параметры (необязательно)',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const Text('Например: длительность, отдых, темп или заметка. '
                    'Названия и значения выбираешь сам.'),
                for (final (index, field) in parameters.indexed)
                  Card(
                      key: ObjectKey(field),
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                    key: ValueKey(
                                        ('workout-parameter-name', index)),
                                    initialValue: field.name,
                                    decoration: const InputDecoration(
                                        labelText: 'Название параметра'),
                                    onChanged: (value) => field.name = value),
                                TextFormField(
                                    key: ValueKey(
                                        ('workout-parameter-value', index)),
                                    initialValue: field.value,
                                    decoration: const InputDecoration(
                                        labelText: 'Значение параметра'),
                                    keyboardType: TextInputType.multiline,
                                    minLines: 1,
                                    maxLines: 4,
                                    onChanged: (value) => field.value = value),
                                Align(
                                    alignment: Alignment.centerRight,
                                    child: IconButton(
                                        key: ValueKey((
                                          'workout-parameter-remove',
                                          index
                                        )),
                                        tooltip: 'Удалить параметр',
                                        icon: const Icon(Icons.close),
                                        onPressed: () => setState(
                                            () => parameters.remove(field))))
                              ]))),
                TextButton.icon(
                    onPressed: () => setState(
                        () => parameters.add(_WorkoutFieldDraft('', ''))),
                    icon: const Icon(Icons.add),
                    label: const Text('Добавить параметр')),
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
