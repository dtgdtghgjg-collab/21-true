import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'character_archive_page.dart';
import 'character_catalog_page.dart';
import 'collection.dart' show collectionItems;
import 'journal.dart';
import 'slow_collection_page.dart';

class CodexOwnedItem {
  const CodexOwnedItem(
      {required this.key,
      required this.title,
      required this.day,
      this.rarity,
      this.price});
  final String key, title, day;
  final String? rarity;
  final int? price;
}

class CodexRoomSlot {
  const CodexRoomSlot(this.slot, this.itemKey, this.knownTitle);
  final int slot;
  final String itemKey;
  final String? knownTitle;
}

class CodexWallpaper {
  const CodexWallpaper(
      this.id, this.label, this.width, this.height, this.frames);
  final String id, label;
  final int? width, height, frames;
}

class CodexData {
  const CodexData(
      this.cycleId, this.items, this.achievements, this.room, this.wallpapers);
  final int? cycleId;
  final List<CodexOwnedItem> items;
  final Map<String, String> achievements;
  final List<CodexRoomSlot> room;
  final List<CodexWallpaper> wallpapers;
}

/// An index of stored evidence only. Active character snapshot / readProgress
/// readers reconcile reward facts; do not invoke them here. No reward formulas,
/// seasonal unlock calculations, purchases, random wallpaper rotation, or writes.
Future<CodexData> readCodexData(Database db) => db.transaction((tx) async {
      final active = (await tx.query('character_cycles',
              columns: ['id'],
              where: "status='active' AND rule_version='slow_v2'",
              limit: 1))
          .singleOrNull;
      final cycle = active?['id'] as int?;
      final achievements = <String, String>{};
      final items = <CodexOwnedItem>[];
      final room = <CodexRoomSlot>[];
      if (cycle != null) {
        const prefix = 'achievement/';
        // Each positive net achievement-day is a persisted current-cycle grant.
        // Reversed days and weekly-currency entries do not create trophies.
        final grants = await tx.rawQuery("""
      SELECT grant_key,effective_day,SUM(delta) AS amount
      FROM reward_ledger
      WHERE cycle_id=? AND asset='isotret' AND entry_type='award'
        AND grant_key LIKE 'achievement/%'
      GROUP BY grant_key,effective_day HAVING SUM(delta)>0
      ORDER BY effective_day,grant_key
    """, [cycle]);
        for (final grant in grants) {
          final key = (grant['grant_key'] as String).substring(prefix.length);
          achievements.putIfAbsent(key, () => grant['effective_day'] as String);
        }
        for (final entry in achievements.entries) {
          final trophy = collectionItems[entry.key];
          if (trophy != null) {
            items.add(CodexOwnedItem(
                key: entry.key,
                title: trophy.$1,
                rarity: trophy.$2,
                day: entry.value));
          }
        }
        // A historical purchase uses its immutable receipt and ledger reason, not
        // today's shop prices, pending stock, or a guessed rarity.
        final receipts = await tx.rawQuery("""
      SELECT p.item,p.day,p.price,(SELECT l.reason FROM reward_ledger l
        WHERE l.cycle_id=p.cycle_id AND l.grant_key='purchase/'||p.cycle_id||'/'||p.item
          AND l.entry_type='purchase' AND l.asset='peseta'
        ORDER BY l.id LIMIT 1) AS title
      FROM cycle_purchases p WHERE p.cycle_id=? ORDER BY p.day DESC,p.item
    """, [cycle]);
        for (final row in receipts) {
          final key = row['item'] as String,
              title = (row['title'] as String?)?.trim();
          items.add(CodexOwnedItem(
              key: key,
              title: title == null || title.isEmpty ? key : title,
              day: row['day'] as String,
              price: row['price'] as int));
        }
        for (final row in await tx.query('cycle_room',
            where: 'cycle_id=?', whereArgs: [cycle], orderBy: 'slot')) {
          final key = row['item'] as String;
          final owned = items.where((item) => item.key == key).firstOrNull;
          room.add(CodexRoomSlot(row['slot'] as int, key, owned?.title));
        }
      }
      // These are actual saved choices for wallpapers, not every image in the
      // shared media library; unassigned object photos remain private to objects.
      final wallpaperRows = await tx.rawQuery("""
    SELECT DISTINCT a.id,a.label,a.width,a.height,a.frame_count
    FROM wallpaper_choices c JOIN media_assets a ON a.id=c.asset_id
    WHERE a.kind='image' ORDER BY a.label,a.id
  """);
      final wallpapers = [
        for (final row in wallpaperRows)
          CodexWallpaper(
              row['id'] as String,
              row['label'] as String,
              row['width'] as int?,
              row['height'] as int?,
              row['frame_count'] as int?)
      ];
      return CodexData(cycle, items, achievements, room, wallpapers);
    });

class CodexPage extends StatefulWidget {
  const CodexPage({super.key, this.approvedEventLabels = const []});

  /// Populate only from an actual implemented event service or explicitly
  /// approved labels. A scenario is not a collectible/reward.
  final List<String> approvedEventLabels;
  @override
  State<CodexPage> createState() => _CodexPageState();
}

class _CodexPageState extends State<CodexPage> {
  late Future<CodexData> data = load();
  Future<CodexData> load() async => readCodexData(await openJournal());
  Future<void> open(Widget page) async {
    await Navigator.push<void>(
        context, MaterialPageRoute(builder: (_) => page));
  }

  Widget section(String title, List<Widget> children) => Card(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
            title: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        ...children
      ]));
  Widget line(String title, [String? subtitle]) => ListTile(
      title: Text(title), subtitle: subtitle == null ? null : Text(subtitle));
  String itemDetails(CodexOwnedItem item) => [
        if (item.rarity != null) item.rarity!,
        item.day,
        if (item.price != null) '${item.price} песет'
      ].join(' · ');
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Кодекс')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
            'Сведения о сохранённом содержимом. Просмотр не открывает предметы и не начисляет награды.'),
        Card(
            child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Персонажи'),
                subtitle: const Text(
                    'Отонаши Аяна · не получена · условие открытия не задано'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(const CharacterCatalogPage()))),
        FutureBuilder<CodexData>(
            future: data,
            builder: (c, s) {
              if (s.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (s.hasError || s.data == null) {
                return TextButton(
                    onPressed: () => setState(() {
                          data = load();
                        }),
                    child:
                        const Text('Не удалось прочитать кодекс. Повторить'));
              }
              final model = s.requireData, cycle = model.cycleId;
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    section('Предметы и достижения', [
                      if (cycle == null)
                        const ListTile(
                            title: Text('Новый персонаж ещё не создан'),
                            subtitle: Text(
                                'Прежняя коллекция и архив остаются отдельно.'))
                      else ...[
                        const ListTile(
                            title: Text(
                                'Сохранённые покупки и трофеи за зафиксированные достижения'),
                            subtitle: Text(
                                'Сезонные условия и полный инвентарь доступны в коллекции.')),
                        ExpansionTile(
                            title: Text('Предметы: ${model.items.length}'),
                            children: [
                              if (model.items.isEmpty)
                                line('Нет сохранённых предметов'),
                              for (final item in model.items)
                                line(item.title, itemDetails(item)),
                            ]),
                        ExpansionTile(
                            title: Text(
                                'Достижения: ${model.achievements.length}'),
                            children: [
                              if (model.achievements.isEmpty)
                                line('Достижений пока нет'),
                              for (final entry in model.achievements.entries)
                                line(entry.key, entry.value),
                            ]),
                        TextButton(
                            onPressed: () =>
                                open(SlowCollectionPage(cycleId: cycle)),
                            child: const Text('Открыть коллекцию'))
                      ],
                    ]),
                    section('Комната', [
                      if (cycle == null)
                        line('Комната нового персонажа недоступна')
                      else ...[
                        if (model.room.isEmpty) line('Полка пуста'),
                        for (final slot in model.room)
                          line(
                              'Место ${slot.slot}',
                              slot.knownTitle ??
                                  'Сохранённый выбор · смотри комнату'),
                        TextButton(
                            onPressed: () =>
                                open(SlowCollectionPage(cycleId: cycle)),
                            child: const Text('Коллекция и комната')),
                      ],
                    ]),
                    section('Личные обои', [
                      const ListTile(
                          title: Text('Назначенные варианты обоев'),
                          subtitle: Text(
                              'Личные сохранённые файлы, не предметы игровых коллекций.')),
                      if (model.wallpapers.isEmpty)
                        line('Варианты обоев не назначены'),
                      for (final asset in model.wallpapers)
                        line(
                            asset.label.isEmpty ? 'Изображение' : asset.label,
                            [
                              if (asset.width != null && asset.height != null)
                                '${asset.width} × ${asset.height}',
                              if (asset.frames != null && asset.frames! > 1)
                                '${asset.frames} кадров',
                            ].join(' · ')),
                    ]),
                  ]);
            }),
        section('Рамки', [line('Ассортимент и условия открытия не заданы')]),
        section('Новые коллекции',
            [line('Ассортимент и условия открытия не заданы')]),
        section('События', [
          if (widget.approvedEventLabels.isEmpty)
            line('Сценарии пока не подключены к кодексу'),
          for (final name in widget.approvedEventLabels) line(name),
          line('Награды и коллекционные предметы событий не заданы'),
        ]),
        Card(
            child: ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('Архив прежних персонажей'),
                subtitle: const Text(
                    'Сохранённые прошлые игровые циклы отдельно от текущего'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(const CharacterArchivePage()))),
      ])));
}
