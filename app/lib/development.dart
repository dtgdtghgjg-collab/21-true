import 'journal.dart';

const skillCatalog = {
  'Движение': ['Растяжка', 'Плавание', 'Баланс', 'Бег', 'Танцы', 'Йога'],
  'Музыка': ['Сольфеджио', 'Вокал', 'Гитара', 'Фортепиано', 'Импровизация'],
  'Творчество': ['Рисунок', 'Композиция', 'Живопись', 'Фотография', 'Монтаж'],
  'Ремесло': ['Шитьё', 'Вязание', 'Столярное дело', 'Лепка', 'Керамика'],
  'Кулинария': ['Выпечка', 'Соусы', 'Десерты', 'Заготовки', 'Паста'],
  'Технологии': [
    'Программирование',
    'Дизайн интерфейсов',
    'Электроника',
    'Моделирование'
  ],
  'Общение': ['Переговоры', 'Публичная речь', 'Иностранный язык', 'Письмо'],
};

// Store the same names that activities already use as comma-separated tags.
Future<Map<String, Object?>> addProfileEntry(
    String kind, String group, String name, int baseline,
    {String? parentSkill}) async {
  group = group.trim();
  name = name.trim();
  if (!['trait', 'skill'].contains(kind) ||
      group.isEmpty ||
      name.isEmpty ||
      name.contains(',') ||
      baseline < 0 ||
      baseline > 100) {
    throw const FormatException(
        'Проверь название, группу и начальное значение.');
  }
  final db = await openJournal();
  return db.transaction((tx) async {
    final rows =
        await tx.query('profile_entries', where: 'kind=?', whereArgs: [kind]);
    if (rows.any(
        (r) => (r['name'] as String).toLowerCase() == name.toLowerCase())) {
      throw const FormatException('Это название уже есть в профиле.');
    }
    final members = rows.where((r) =>
        (r['group_name'] as String).toLowerCase() == group.toLowerCase());
    if (parentSkill != null &&
        (kind != 'skill' ||
            !rows.any((r) =>
                r['name'] == parentSkill && r['parent_skill'] == null))) {
      throw const FormatException('Выбери основной навык из профиля.');
    }
    if (kind == 'trait' && members.length >= 5) {
      throw const FormatException('У характеристики уже пять составляющих.');
    }
    final entry = {
      'kind': kind,
      'name': name,
      'group_name': members.firstOrNull?['group_name'] ?? group,
      'baseline': kind == 'trait' ? baseline : 0,
      'parent_skill': parentSkill
    };
    await tx.insert('profile_entries', entry);
    return entry;
  });
}

int traitScore(int baseline, Map<String, int> history) {
  final earned = history.values.fold(0, (sum, xp) => sum + xp.clamp(0, 21));
  return (baseline + earned ~/ 21).clamp(0, 100);
}

String skillTier(int xp) => xp >= 63
    ? 'Мастер'
    : xp >= 21
        ? 'Практик'
        : 'Базовый';
