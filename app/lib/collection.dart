import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_audio.dart';
import 'journal.dart';

const collectionItems = {
  'Первое выполненное дело': (
    'Карандаш хрониста',
    'Обычный',
    'На грани осталась первая зарубка.',
    Icons.edit
  ),
  'Десять выполненных дел': (
    'Медная печать',
    'Необычный',
    'На оттиске видны десять маленьких звёзд.',
    Icons.stars
  ),
  'Сто выполненных дел': (
    'Атлас пути',
    'Редкий',
    'Под одной обложкой собралась сотня маршрутов.',
    Icons.map
  ),
  'Первая цель по шагам': (
    'Карманный компас',
    'Обычный',
    'Стрелка дрожит даже после остановки.',
    Icons.explore
  ),
  'Первая фокус-сессия': (
    'Песочные часы',
    'Обычный',
    'Внутри ещё лежит песчинка первой сессии.',
    Icons.hourglass_empty
  ),
  'Семь дней подряд': (
    'Семилучевая звезда',
    'Редкий',
    'Каждый луч отмечает один день серии.',
    Icons.auto_awesome
  ),
};

const shopItems = {
  'bookmark': (name: 'Янтарная закладка', price: 3),
  'lantern': (name: 'Фонарь картографа', price: 7),
  'ink': (name: 'Серебряная чернильница', price: 12),
};

const winterStart = '2026-12-01';
const winterEnd = '2027-02-28';
const winterRewards = {3: 'Бирка полярной почты', 7: 'Фонарь северной станции'};

List<String> winterDays(Iterable<String> marks, String asOf) {
  return marks
      .where((day) =>
          day.compareTo(winterStart) >= 0 &&
          day.compareTo(winterEnd) <= 0 &&
          day.compareTo(asOf) <= 0)
      .toSet()
      .toList()
    ..sort();
}

class CollectionPage extends StatelessWidget {
  const CollectionPage(this.milestones,
      {this.purchases = const [],
      this.asOf = '',
      this.activeDays = const [],
      this.embedded = false,
      super.key});
  final bool embedded;
  final String asOf;
  final Iterable<String> activeDays;
  final List<Map<String, Object?>> purchases;
  final Map<String, String> milestones;

  @override
  Widget build(BuildContext context) {
    final content = ListView(children: [
      ListTile(
          leading: const Icon(Icons.home_outlined),
          title: const Text('Комната персонажа'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openRoom(context)),
      ListTile(
          title: const Text('Трофеи хрониста'),
          subtitle: Text(
              'Собрано ${collectionItems.keys.where(milestones.containsKey).length} из ${collectionItems.length}')),
      for (final entry in collectionItems.entries)
        itemTile(entry.key, entry.value),
      if (asOf.compareTo(winterStart) >= 0) winterCollection(),
      if (purchases.isNotEmpty) const ListTile(title: Text('Покупки')),
      for (final row in purchases)
        ListTile(
            leading: const Icon(Icons.shopping_bag_outlined),
            title: Text(shopItems[row['item']]?.name ?? row['item'] as String),
            subtitle: Text("${row['day']} · ${row['price']} песет")),
    ]);
    return embedded
        ? content
        : Scaffold(
            appBar: AppBar(title: const Text('Коллекция')),
            body: SafeArea(child: content));
  }

  Future<void> openRoom(BuildContext context) async {
    final db = await openJournal();
    final rows = await db.query('room');
    if (!context.mounted) return;
    final days = winterDays(activeDays, asOf);
    final items = {
      for (final entry in collectionItems.entries)
        if (milestones.containsKey(entry.key))
          entry.key: (entry.value.$1, entry.value.$4),
      for (final entry in winterRewards.entries)
        if (days.length >= entry.key)
          'winter2026/${entry.key}': (entry.value, Icons.ac_unit),
      for (final row in purchases)
        if (shopItems.containsKey(row['item']))
          row['item'] as String: (
            shopItems[row['item']]!.name,
            Icons.shopping_bag_outlined
          ),
    };
    String? selected = rows.singleOrNull?['item'] as String?;
    final editable = asOf == dayKey(DateTime.now());
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => StatefulBuilder(builder: (context, refresh) {
            final displayed = items[selected];
            Future<void> select(String? key) async {
              if (key == null) {
                await db.delete('room');
              } else {
                await db.rawInsert(
                    'INSERT OR REPLACE INTO room(slot,item) VALUES(1,?)',
                    [key]);
              }
              if (context.mounted) refresh(() => selected = key);
            }

            return Scaffold(
                appBar: AppBar(title: const Text('Комната персонажа')),
                body: SafeArea(
                    child: ListView(children: [
                  Icon(displayed?.$2 ?? Icons.home_outlined, size: 72),
                  ListTile(
                      title: Text(displayed?.$1 ?? 'Полка пуста'),
                      subtitle: const Text('Полка персонажа'),
                      trailing: editable && selected != null
                          ? IconButton(
                              tooltip: 'Освободить полку',
                              icon: const Icon(Icons.close),
                              onPressed: () => select(null))
                          : null),
                  if (!editable)
                    const ListTile(
                        title: Text(
                            'Чтобы изменить полку, откройте коллекцию за сегодня.'))
                  else if (items.isEmpty)
                    const ListTile(
                        title: Text(
                            'Здесь можно выставить первый полученный предмет.'))
                  else ...[
                    const ListTile(title: Text('Выбрать предмет')),
                    for (final entry in items.entries)
                      ListTile(
                          title: Text(entry.value.$1),
                          leading: Icon(entry.value.$2),
                          trailing: entry.key == selected
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => select(entry.key)),
                  ],
                ])));
          }),
        ));
  }

  Widget winterCollection() {
    final days = winterDays(activeDays, asOf);
    final ended = asOf.compareTo(winterEnd) > 0;
    return ExpansionTile(
        leading: const Icon(Icons.ac_unit),
        title: const Text('Полярная почта'),
        subtitle: Text(ended
            ? 'Архив · зима 2026–2027'
            : 'Зимний сезон · до 28 февраля 2027'),
        children: [
          ListTile(
              title: Text('Дней с выполненными делами: ${days.length}'),
              subtitle: const Text(
                  'С 1 декабря по 28 февраля каждый день с отметкой дела или привычки засчитывается один раз.')),
          for (final reward in winterRewards.entries)
            ListTile(
                title: Text(reward.value),
                leading: Icon(days.length >= reward.key
                    ? Icons.card_giftcard
                    : Icons.lock_outline),
                subtitle: Text(days.length >= reward.key
                    ? 'Получено · ${days[reward.key - 1]}'
                    : 'Нужно дней с отметками: ${reward.key}')),
        ]);
  }

  Widget itemTile(String achievement, (String, String, String, IconData) item) {
    final date = milestones[achievement];
    if (date == null && achievement == 'Семь дней подряд') {
      return const ListTile(
          leading: Icon(Icons.lock_outline), title: Text('Тайный предмет'));
    }
    final (name, rarity, description, icon) = item;
    return ExpansionTile(
        onExpansionChanged: (expanded) {
          if (expanded && date != null) {
            unawaited(AudioCoordinator.instance.playEvent(SoundEvent.itemOpen));
          }
        },
        leading: Icon(date == null ? Icons.lock_outline : icon),
        title: Text(name),
        subtitle:
            Text(date == null ? 'Условие · $achievement' : '$rarity · $date'),
        children: [
          ListTile(
              title: Text(description),
              subtitle: Text(date == null
                  ? rarity
                  : 'Получен за достижение «$achievement»'))
        ]);
  }
}
