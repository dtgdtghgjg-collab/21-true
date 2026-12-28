import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'journal.dart';
import 'balance_rules.dart'
    show RewardMode, inferLegacyRewardMode, rankReward, maxManualReward;
import 'daily_templates_a.dart';
import 'daily_templates_b.dart';
import 'activity_icons_extra.dart';

const baseTemplates = {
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

const baseActivityIcons = {
  'Общее и игры': {
    '✓': 'галочка отметка',
    '⭐': 'звезда',
    '🧩': 'пазл головоломка',
    '🎲': 'игра кости кубик',
    '🎯': 'цель мишень',
    '🏆': 'трофей кубок победа',
    '📅': 'календарь дата',
    '⏱️': 'таймер время секундомер',
    '🗺️': 'карта путь маршрут',
  },
  'Учёба и работа': {
    '📘': 'книга учебник чтение',
    '📚': 'книги чтение',
    '📝': 'заметки конспект',
    '✏️': 'карандаш письмо',
    '🔬': 'микроскоп наука исследование',
    '💻': 'компьютер ноутбук код',
    '🧠': 'мозг память мышление',
  },
  'Творчество и музыка': {
    '🎨': 'палитра рисование',
    '🖌️': 'кисть рисование',
    '🎹': 'пианино клавиши музыка',
    '🎸': 'гитара музыка',
    '📷': 'камера фото',
    '🎧': 'наушники музыка',
  },
  'Природа': {
    '🌱': 'росток растения',
    '🌿': 'трава зелень',
    '🌳': 'дерево лес',
    '🌻': 'подсолнух цветок',
    '☀️': 'солнце день',
    '🌙': 'луна ночь',
    '🪴': 'комнатное растение горшок',
  },
  'Еда и напитки': {
    '💧': 'вода капля',
    '🥗': 'салат еда',
    '🍎': 'яблоко фрукт',
    '🥕': 'морковь овощ',
    '🍲': 'суп готовка еда',
    '☕': 'кофе чай напиток',
  },
  'Движение и спорт': {
    '🏃': 'бег',
    '🚶': 'ходьба прогулка шаги',
    '🚴': 'велосипед',
    '🏊': 'плавание',
    '🧘': 'йога медитация',
    '💪': 'сила тренировка',
  },
  'Дом': {
    '🧹': 'уборка метла',
    '🏡': 'дом',
    '🧺': 'корзина стирка',
    '🔧': 'инструмент ремонт',
  },
  'Общение и животные': {
    '💬': 'разговор диалог',
    '❤️': 'сердце любовь',
    '🐈': 'кот кошка',
    '🐕': 'пёс собака',
  },
};

String _searchKey(String text) => text
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'\s+'), ' ');

String _iconKey(String text) =>
    text.trim().replaceAll('\uFE0E', '').replaceAll('\uFE0F', '');

final templates = _mergeTemplates();
final activityIcons = _mergeIcons();

Map<String, List<String>> _mergeTemplates() {
  final groups = <String, List<String>>{}, seen = <String>{};
  for (final source in [baseTemplates, extraTemplatesA, extraTemplatesB]) {
    for (final group in source.entries) {
      for (final value in group.value) {
        if (_searchKey(value).isNotEmpty && seen.add(_searchKey(value))) {
          (groups[group.key] ??= []).add(value);
        }
      }
    }
  }
  return Map.unmodifiable({
    for (final group in groups.entries)
      group.key: List<String>.unmodifiable(group.value)
  });
}

Map<String, Map<String, String>> _mergeIcons() {
  final groups = <String, Map<String, String>>{}, seen = <String>{};
  for (final source in [baseActivityIcons, extraActivityIcons]) {
    for (final group in source.entries) {
      for (final item in group.value.entries) {
        if (_iconKey(item.key).isNotEmpty && seen.add(_iconKey(item.key))) {
          (groups[group.key] ??= {})[item.key] = item.value;
        }
      }
    }
  }
  return Map.unmodifiable({
    for (final group in groups.entries)
      group.key: Map<String, String>.unmodifiable(group.value)
  });
}

typedef _CatalogItem = ({
  String value,
  String label,
  String category,
  String search
});

_CatalogItem _catalogItem(String value, String label, String category) => (
      value: value,
      label: label,
      category: category,
      search: _searchKey('$category $label $value ${_iconKey(value)}'),
    );

final _templateItems = [
  for (final group in templates.entries)
    for (final name in group.value) _catalogItem(name, name, group.key)
];
final _iconItems = [
  for (final group in activityIcons.entries)
    for (final item in group.value.entries)
      _catalogItem(item.key, item.value, group.key)
];

class _CatalogPicker extends StatefulWidget {
  const _CatalogPicker({required this.icons});
  final bool icons;
  @override
  State<_CatalogPicker> createState() => _CatalogPickerState();
}

class _CatalogPickerState extends State<_CatalogPicker> {
  String query = '', category = '';
  late final items = widget.icons ? _iconItems : _templateItems;
  late final categories = items.map((item) => item.category).toSet();

  @override
  Widget build(BuildContext context) {
    final key = _searchKey(widget.icons ? _iconKey(query) : query);
    final rows = items
        .where((item) =>
            (category.isEmpty || item.category == category) &&
            item.search.contains(key))
        .toList();
    return Scaffold(
        appBar: AppBar(
            title:
                Text(widget.icons ? 'Каталог значков' : 'Библиотека шаблонов')),
        body: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: TextField(
                  decoration: InputDecoration(
                      labelText: widget.icons ? 'Найти значок' : 'Найти шаблон',
                      prefixIcon: const Icon(Icons.search)),
                  onChanged: (text) => setState(() => query = text))),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButton<String>(
                  value: category,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Все категории')),
                    for (final name in categories)
                      DropdownMenuItem(value: name, child: Text(name))
                  ],
                  onChanged: (value) =>
                      setState(() => category = value ?? ''))),
          Text('Найдено: ${rows.length}'),
          Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(widget.icons
                          ? 'Значки не найдены'
                          : 'Шаблоны не найдены'))
                  : ListView.builder(
                      key: ValueKey((category, key)),
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final item = rows[index];
                        return ListTile(
                            leading: widget.icons
                                ? Text(item.value,
                                    style: const TextStyle(fontSize: 28))
                                : null,
                            title: Text(item.label),
                            subtitle: Text(item.category),
                            onTap: () => Navigator.pop(context, item.value));
                      })),
        ])));
  }
}

class ActivityEditor extends StatefulWidget {
  const ActivityEditor(this.day, this.habit,
      {this.existing, this.slowRewards = false, super.key});
  final DateTime day;
  final bool habit;
  final Map<String, Object?>? existing;
  final bool slowRewards;
  @override
  State<ActivityEditor> createState() => _ActivityEditorState();
}

class _ActivityEditorState extends State<ActivityEditor> {
  final form = GlobalKey<FormState>();
  late final initial = widget.existing ?? const <String, Object?>{};
  late final title =
      TextEditingController(text: initial['title'] as String? ?? '');
  late final iconText =
      TextEditingController(text: initial['symbol'] as String? ?? '✓');
  late final RewardMode initialRewardMode = switch (initial['reward_mode']) {
    'rank' => RewardMode.rank,
    'manual' => RewardMode.manual,
    _ => initial.isEmpty
        ? RewardMode.rank
        : ranks.contains(rank)
            ? inferLegacyRewardMode(
                rank, initial['reward'] as int? ?? ranks.indexOf(rank) + 1)
            : RewardMode.manual
  };
  late RewardMode rewardMode = initialRewardMode;
  late final reward = TextEditingController(
      text: !widget.slowRewards
          ? '${initial['reward'] ?? 1}'
          : initialRewardMode == RewardMode.manual
              ? '${initial['reward'] ?? selectedRankReward ?? 0}'
              : '');
  int get rewardLimit => widget.slowRewards ? maxManualReward : 21;
  int? get selectedRankReward => ranks.contains(rank) ? rankReward(rank) : null;
  late final intervalText =
          TextEditingController(text: '${initial['interval_days'] ?? 1}'),
      limitText =
          TextEditingController(text: initial['minutes']?.toString() ?? '');
  late final traits =
          TextEditingController(text: initial['traits'] as String? ?? ''),
      skills = TextEditingController(text: initial['skills'] as String? ?? '');
  late final profile = openJournal()
      .then((db) => db.query('profile_entries', orderBy: 'group_name,name'));
  late DateTime start =
      DateTime.tryParse(initial['start_day'] as String? ?? '') ?? widget.day;
  late String rank = initial['rank'] as String? ?? 'F';
  late int priority = initial['priority'] as int? ?? 1;
  String? saveError;

  @override
  void dispose() {
    title.dispose();
    iconText.dispose();
    reward.dispose();
    intervalText.dispose();
    limitText.dispose();
    traits.dispose();
    skills.dispose();
    super.dispose();
  }

  void save() {
    final name = title.text.trim(), icon = iconText.text.trim();
    final interval = int.tryParse(intervalText.text.trim());
    final duration = limitText.text.trim(), limit = int.tryParse(duration);
    final xp = widget.slowRewards && rewardMode == RewardMode.rank
        ? selectedRankReward
        : int.tryParse(reward.text.trim());
    String? error;
    if (name.isEmpty) {
      error = 'Введи название.';
    } else if (interval == null || interval < 1) {
      error = 'Интервал должен быть положительным числом.';
    } else if (duration.isNotEmpty && (limit == null || limit < 1)) {
      error = 'Время на задание должно быть положительным числом.';
    } else if (!ranks.contains(rank)) {
      error = 'Выбери ранг F–R.';
    } else if (xp == null || xp < 0 || xp > rewardLimit) {
      error = 'Награда должна быть целым числом от 0 до $rewardLimit.';
    }
    // A scrolled-out FormField may not be mounted. Validate the whole draft.
    if (error != null) {
      form.currentState?.validate();
      setState(() => saveError = error);
      return;
    }
    Navigator.pop(context, {
      'title': name,
      'habit': widget.habit ? 1 : 0,
      'interval_days': interval!,
      'start_day': dayKey(start),
      'priority': priority,
      'symbol': icon.isEmpty ? '✓' : icon,
      'rank': rank,
      if (widget.slowRewards) 'reward_mode': rewardMode.name,
      'reward': xp!,
      'traits': traits.text.trim(),
      'skills': skills.text.trim(),
      'minutes': limit
    });
  }

  Future<void> pickCatalog(bool icons) async {
    final value = await Navigator.push<String>(context,
        MaterialPageRoute(builder: (_) => _CatalogPicker(icons: icons)));
    if (mounted && value != null) {
      (icons ? iconText : title).text = value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing == null
              ? (widget.habit ? 'Новая привычка' : 'Новый дейлик')
              : (widget.habit
                  ? 'Редактировать привычку'
                  : 'Редактировать дейлик'))),
      body: Form(
          key: form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (widget.existing != null)
              const ListTile(
                  title: Text('Изменения действуют с сегодняшнего дня'),
                  subtitle: Text('Прошлые отметки и начисления сохраняются.')),
            ListTile(
                title: const Text('Выбрать из шаблонов'),
                subtitle: Text('${_templateItems.length} заданий'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => pickCatalog(false)),
            TextFormField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Название'),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Введи название' : null),
            TextFormField(
                controller: iconText,
                decoration:
                    const InputDecoration(labelText: 'Значок или эмодзи')),
            ListTile(
                title: const Text('Выбрать значок'),
                subtitle: Text('${_iconItems.length} значков'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => pickCatalog(true)),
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
                controller: intervalText,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Интервал в днях'),
                validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1
                    ? 'Введи положительное число'
                    : null),
            DropdownButtonFormField<int>(
                initialValue: priority,
                decoration: const InputDecoration(labelText: 'Приоритет'),
                items: [
                  for (final (i, p) in ['Низкий', 'Обычный', 'Высокий'].indexed)
                    DropdownMenuItem(value: i, child: Text(p))
                ],
                onChanged: (v) => priority = v!),
            TextFormField(
                controller: limitText,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Время на задание, мин (по желанию)'),
                validator: (v) =>
                    v != null && v.isNotEmpty && (int.tryParse(v) ?? 0) < 1
                        ? 'Введи положительное число'
                        : null),
            DropdownButtonFormField<String>(
                key: const ValueKey('activity-rank'),
                initialValue: rank,
                decoration: const InputDecoration(labelText: 'Ранг'),
                items: [
                  if (!ranks.contains(rank))
                    DropdownMenuItem(
                        value: rank, child: Text('$rank (неизвестный)')),
                  for (final r in ranks)
                    DropdownMenuItem(value: r, child: Text(r))
                ],
                onChanged: (v) {
                  setState(() => rank = v!);
                  if (!widget.slowRewards) {
                    reward.text = '${ranks.indexOf(rank) + 1}';
                  }
                }),
            if (widget.slowRewards)
              SwitchListTile(
                  key: const ValueKey('manual-reward-mode'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ручная награда'),
                  subtitle: Text(rewardMode == RewardMode.rank
                      ? selectedRankReward == null
                          ? 'Выбери ранг F–R.'
                          : 'По рангу: $selectedRankReward XP'
                      : 'Своя сумма не меняется при смене ранга.'),
                  value: rewardMode == RewardMode.manual,
                  onChanged: (manual) {
                    if (manual && reward.text.isEmpty) {
                      reward.text =
                          '${selectedRankReward ?? initial['reward'] ?? 0}';
                    }
                    setState(() => rewardMode =
                        manual ? RewardMode.manual : RewardMode.rank);
                  }),
            if (!widget.slowRewards || rewardMode == RewardMode.manual)
              TextFormField(
                  controller: reward,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Награда, XP'),
                  validator: (v) {
                    final xp = int.tryParse(v?.trim() ?? '');
                    return xp == null || xp < 0 || xp > rewardLimit
                        ? 'Введи целое число от 0 до $rewardLimit'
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
            if (saveError != null)
              Text(saveError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            FilledButton(
                onPressed: save,
                child: Text(widget.existing == null ? 'Создать' : 'Сохранить'))
          ])),
    );
  }
}
