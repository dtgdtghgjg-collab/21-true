import 'package:material_ui/material_ui.dart';

typedef WorkoutPreset = ({String name, bool dumbbells});

const workoutPresets = <String, List<String>>{
  'Гантели': [
    'Сгибание рук',
    'Тяга гантели',
    'Жим гантелей',
    'Приседания с гантелями',
    'Выпады с гантелями',
    'Подъём гантелей в стороны',
    'Разведение гантелей в наклоне',
    'Жим гантелей сидя',
    'Тяга двух гантелей в наклоне',
    'Французский жим гантели',
    'Молотковые сгибания',
    'Ягодичный мост с гантелью',
    'Подъём на носки с гантелями',
    'Переноска гантелей',
    'Румынская тяга с гантелями',
    'Подъём гантелей перед собой',
  ],
  'Собственный вес': [
    'Приседания',
    'Отжимания',
    'Выпады',
    'Ягодичный мост',
    'Подъём на носки',
    'Планка',
    'Боковая планка',
    'Приседания у стены',
    'Шаги на возвышение',
    'Подтягивания',
    'Отжимания от опоры',
    'Скручивания',
    'Подъём коленей',
    'Сведение лопаток',
    'Обратные выпады',
    'Планка с касанием плеч',
  ],
  'Подвижность': [
    'Круговые движения плечами',
    'Повороты корпуса',
    'Круговые движения кистями',
    'Наклоны головы',
    'Подъёмы рук над головой',
    'Круговые движения голеностопом',
    'Сгибание и разгибание локтей',
    'Повороты грудного отдела',
    'Наклоны в стороны',
    'Круговые движения тазом',
    'Сгибание и разгибание стоп',
    'Повороты бёдер стоя',
    'Кошка–корова',
    'Вращение предплечий',
    'Скольжение рук вдоль стены',
    'Повороты таза лёжа',
  ],
  'Кардио': [
    'Ходьба',
    'Бег трусцой',
    'Велотренажёр',
    'Велопрогулка',
    'Эллиптический тренажёр',
    'Гребной тренажёр',
    'Плавание',
    'Танцевальная тренировка',
    'Прыжки со скакалкой',
    'Подъёмы по лестнице',
    'Шаги на месте',
    'Пеший подъём',
    'Лыжи',
    'Коньки',
    'Роликовые коньки',
    'Степ-аэробика',
  ],
};

String _searchKey(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'\s+'), ' ');

class WorkoutCatalog extends StatefulWidget {
  const WorkoutCatalog({super.key});
  @override
  State<WorkoutCatalog> createState() => _WorkoutCatalogState();
}

class _WorkoutCatalogState extends State<WorkoutCatalog> {
  String query = '';
  String category = '';

  @override
  Widget build(BuildContext context) {
    final key = _searchKey(query);
    final rows = [
      for (final group in workoutPresets.entries)
        if (category.isEmpty || group.key == category)
          for (final name in group.value)
            if (_searchKey('${group.key} $name').contains(key))
              (group: group.key, name: name, dumbbells: group.key == 'Гантели')
    ];
    return Scaffold(
        appBar: AppBar(title: const Text('Каталог упражнений')),
        body: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                  decoration: const InputDecoration(
                      labelText: 'Найти упражнение',
                      prefixIcon: Icon(Icons.search)),
                  onChanged: (value) => setState(() => query = value))),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: DropdownButton<String>(
                  value: category,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Все категории')),
                    for (final group in workoutPresets.keys)
                      DropdownMenuItem(value: group, child: Text(group))
                  ],
                  onChanged: (value) =>
                      setState(() => category = value ?? ''))),
          Text('Найдено: ${rows.length}'),
          Expanded(
              child: rows.isEmpty
                  ? const Center(child: Text('Упражнения не найдены'))
                  : ListView.builder(
                      key: ValueKey((category, key)),
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        return ListTile(
                            title: Text(row.name),
                            subtitle: Text(row.group),
                            onTap: () => Navigator.pop<WorkoutPreset>(context,
                                (name: row.name, dumbbells: row.dumbbells)));
                      }))
        ])));
  }
}
