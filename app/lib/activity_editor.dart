import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'journal.dart';

const templates = {
  'Учёба': [
    'Прочитать главу',
    'Повторить карточки',
    'Разобрать одну задачу',
    'Написать конспект',
    'Выучить пять слов',
    'Пройти урок',
    'Пересказать прочитанное',
    'Проверить домашнее задание'
  ],
  'Творчество': [
    'Нарисовать скетч',
    'Написать абзац рассказа',
    'Сделать фотографию',
    'Разобрать композицию кадра',
    'Потренировать штриховку',
    'Записать идею',
    'Собрать палитру',
    'Поиграть на инструменте'
  ],
  'Дом': [
    'Разобрать полку',
    'Полить растения',
    'Навести порядок на столе',
    'Составить список покупок',
    'Приготовить обед',
    'Сменить постельное бельё',
    'Разобрать вещи',
    'Вынести вторсырьё'
  ],
  'Движение': [
    'Пройтись пешком',
    'Сделать разминку',
    'Потанцевать',
    'Прогуляться в парке',
    'Пройти новый маршрут',
    'Покататься на велосипеде',
    'Поработать над равновесием',
    'Выйти на прогулку после обеда'
  ],
  'Общение': [
    'Позвонить близкому',
    'Написать другу',
    'Поблагодарить коллегу',
    'Договориться о встрече',
    'Ответить на письмо',
    'Поделиться фотографией',
    'Познакомиться с соседом',
    'Спросить о делах друга'
  ],
  'Порядок': [
    'Разобрать загрузки',
    'Сверить планы',
    'Почистить почту',
    'Запланировать неделю',
    'Подвести итоги дня',
    'Сохранить важный документ',
    'Разобрать фотографии',
    'Выбрать задачу на завтра'
  ],
};

List<String> offers(DateTime day) {
  final pool = templates.values.expand((list) => list).toList()
    ..shuffle(Random(day.year * 10000 + day.month * 100 + day.day));
  return pool.take(3).toList();
}

class ActivityEditor extends StatefulWidget {
  const ActivityEditor(this.day, this.habit, {super.key});
  final DateTime day;
  final bool habit;
  @override
  State<ActivityEditor> createState() => _ActivityEditorState();
}

class _ActivityEditorState extends State<ActivityEditor> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController();
  final iconText = TextEditingController(text: '✓');
  final reward = TextEditingController(text: '1');
  final traits = TextEditingController(), skills = TextEditingController();
  late final profile = openJournal()
      .then((db) => db.query('profile_entries', orderBy: 'group_name,name'));
  late DateTime start = widget.day;
  String symbol = '✓', rank = 'F';
  int priority = 1, interval = 1;
  int? limit;

  @override
  void dispose() {
    title.dispose();
    iconText.dispose();
    reward.dispose();
    traits.dispose();
    skills.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(widget.habit ? 'Новая привычка' : 'Новый дейлик')),
        body: Form(
            key: form,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              ExpansionTile(
                  title: const Text('Выбрать из шаблонов'),
                  children: [
                    for (final group in templates.entries)
                      ExpansionTile(title: Text(group.key), children: [
                        for (final name in group.value)
                          ListTile(
                              title: Text(name),
                              onTap: () => title.text = name),
                      ]),
                  ]),
              TextFormField(
                  controller: title,
                  decoration: const InputDecoration(labelText: 'Название'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Введи название' : null),
              TextFormField(
                  controller: iconText,
                  decoration:
                      const InputDecoration(labelText: 'Значок или эмодзи'),
                  onChanged: (v) => symbol = v.trim()),
              ExpansionTile(title: const Text('Выбрать значок'), children: [
                Wrap(children: [
                  for (final icon
                      in '✓ ⭐ 📘 📚 📝 ✏️ 🎨 🖌️ 🎹 🎸 📷 🎧 🧩 🎲 🎯 🏆 🌱 🌿 🌳 🌻 ☀️ 🌙 💧 🥗 🍎 🥕 🍲 ☕ 🏃 🚶 🚴 🏊 🧘 💪 🧹 🏡 🧺 🔧 🔬 💻 🧠 📅 ⏱️ 💬 ❤️ 🐈 🐕 🗺️ 🪴'
                          .split(' '))
                    TextButton(
                        onPressed: () {
                          iconText.text = icon;
                          symbol = icon;
                        },
                        child: Text(icon))
                ]),
              ]),
              ListTile(
                  title: const Text('Начало расписания'),
                  subtitle: Text(dayKey(start)),
                  onTap: () async {
                    final picked = await showDatePicker(
                        context: context,
                        initialDate: start,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2200));
                    if (picked != null && mounted) {
                      setState(() => start = picked);
                    }
                  }),
              TextFormField(
                  initialValue: '1',
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Интервал в днях'),
                  validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1
                      ? 'Введи положительное число'
                      : null,
                  onSaved: (v) => interval = int.parse(v!)),
              DropdownButtonFormField<int>(
                  initialValue: priority,
                  decoration: const InputDecoration(labelText: 'Приоритет'),
                  items: [
                    for (final (i, p)
                        in ['Низкий', 'Обычный', 'Высокий'].indexed)
                      DropdownMenuItem(value: i, child: Text(p))
                  ],
                  onChanged: (v) => priority = v!),
              TextFormField(
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Время на задание, мин (по желанию)'),
                  validator: (v) =>
                      v != null && v.isNotEmpty && (int.tryParse(v) ?? 0) < 1
                          ? 'Введи положительное число'
                          : null,
                  onSaved: (v) => limit = int.tryParse(v ?? '')),
              DropdownButtonFormField<String>(
                  initialValue: rank,
                  decoration: const InputDecoration(labelText: 'Ранг'),
                  items: [
                    for (final r in ranks)
                      DropdownMenuItem(value: r, child: Text(r))
                  ],
                  onChanged: (v) {
                    rank = v!;
                    reward.text = '${ranks.indexOf(rank) + 1}';
                  }),
              TextFormField(
                  controller: reward,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Награда, XP'),
                  validator: (v) {
                    final xp = int.tryParse(v ?? '');
                    return xp == null || xp < 0 || xp > 21
                        ? 'Введи целое число от 0 до 21'
                        : null;
                  }),
              TextFormField(
                  decoration: const InputDecoration(
                      labelText: 'Характеристики через запятую'),
                  controller: traits),
              TextFormField(
                  decoration:
                      const InputDecoration(labelText: 'Навыки через запятую'),
                  controller: skills),
              FutureBuilder(
                  future: profile,
                  builder: (context, snapshot) {
                    final rows = snapshot.data ?? [];
                    if (rows.isEmpty) return const SizedBox.shrink();
                    return ExpansionTile(
                        title: const Text('Выбрать из профиля'),
                        children: [
                          for (final r in rows)
                            ListTile(
                                title: Text(r['name'] as String),
                                subtitle: Text(r['group_name'] as String),
                                trailing: const Icon(Icons.add),
                                onTap: () {
                                  final field =
                                      r['kind'] == 'trait' ? traits : skills;
                                  final tags = field.text
                                      .split(',')
                                      .map((s) => s.trim())
                                      .where((s) => s.isNotEmpty)
                                      .toList();
                                  final name = r['name'] as String;
                                  if (!tags.any((s) =>
                                      s.toLowerCase() == name.toLowerCase())) {
                                    field.text = [...tags, name].join(', ');
                                  }
                                })
                        ]);
                  }),
              const SizedBox(height: 16),
              FilledButton(
                  child: const Text('Создать'),
                  onPressed: () {
                    if (!form.currentState!.validate()) return;
                    form.currentState!.save();
                    Navigator.pop(context, {
                      'title': title.text.trim(),
                      'habit': widget.habit ? 1 : 0,
                      'interval_days': interval,
                      'start_day': dayKey(start),
                      'priority': priority,
                      'symbol': symbol.isEmpty ? '✓' : symbol,
                      'rank': rank,
                      'reward': int.parse(reward.text),
                      'traits': traits.text.trim(),
                      'skills': skills.text.trim(),
                      'minutes': limit
                    });
                  })
            ])),
      );
}
