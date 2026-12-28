import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_audio.dart';
import 'character_cycle_service.dart';
import 'cycle_shop_room.dart';
import 'journal.dart';

String _itemSubtitle(InventorySnapshot item) => [
      if (item.rarity != null) item.rarity!,
      if (item.day != null) item.day!,
      if (item.price != null) '${item.price} песет'
    ].join(' · ');

class SlowCollectionPage extends StatefulWidget {
  const SlowCollectionPage(
      {super.key, required this.cycleId, this.embedded = false, this.revision});
  final int cycleId;
  final bool embedded;
  final Object? revision;
  @override
  State<SlowCollectionPage> createState() => _SlowCollectionPageState();
}

class _SlowCollectionPageState extends State<SlowCollectionPage> {
  late Future<CharacterSnapshot?> data = load();
  Future<CharacterSnapshot?> load() async =>
      readActiveCycleSnapshot(await openJournal(), widget.cycleId);
  @override
  void didUpdateWidget(SlowCollectionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cycleId != widget.cycleId ||
        oldWidget.revision != widget.revision) {
      data = load();
    }
  }

  Future<void> openItem(InventorySnapshot item) async {
    if (!mounted) return;
    final subtitle = _itemSubtitle(item);
    final opened = showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
                title: Text(item.title),
                content: Text(
                    subtitle.isEmpty ? 'Предмет текущего персонажа' : subtitle),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Готово'))
                ]));
    unawaited(AudioCoordinator.instance.playEvent(SoundEvent.itemOpen));
    await opened;
  }

  Future<void> openRoom() async {
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => _SlowRoomPage(cycleId: widget.cycleId)));
    if (mounted) {
      setState(() {
        data = load();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = FutureBuilder<CharacterSnapshot?>(
        future: data,
        builder: (context, state) {
          if (state.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.hasError) {
            return Center(
                child: TextButton(
                    onPressed: () => setState(() {
                          data = load();
                        }),
                    child: const Text(
                        'Не удалось загрузить предметы. Повторить')));
          }
          final snapshot = state.data;
          if (snapshot == null) {
            return const Center(
                child: Text('Персонаж сменился. Открой коллекцию заново.'));
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('Комната персонажа'),
                trailing: const Icon(Icons.chevron_right),
                onTap: openRoom),
            Text('Предметы текущего персонажа',
                style: Theme.of(context).textTheme.titleLarge),
            const Text(
                'Предметы прежних персонажей доступны только в их архиве.'),
            if (snapshot.inventory.isEmpty)
              const ListTile(title: Text('Инвентарь пока пуст')),
            for (final item in snapshot.inventory)
              ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(item.title),
                  subtitle: Text(_itemSubtitle(item)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openItem(item)),
          ]);
        });
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppBar(title: const Text('Предметы')),
            body: SafeArea(child: body));
  }
}

class _SlowRoomPage extends StatefulWidget {
  const _SlowRoomPage({required this.cycleId});
  final int cycleId;
  @override
  State<_SlowRoomPage> createState() => _SlowRoomPageState();
}

class _SlowRoomPageState extends State<_SlowRoomPage> {
  late Future<CharacterSnapshot?> data = load();
  bool busy = false;
  Future<CharacterSnapshot?> load() async =>
      readActiveCycleSnapshot(await openJournal(), widget.cycleId);
  Future<void> choose(String? itemKey) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await setCycleShelf(await openJournal(),
          expectedCycleId: widget.cycleId, itemKey: itemKey);
      if (mounted && result != CycleRoomResult.saved) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(result == CycleRoomResult.cycleChanged
                ? 'Персонаж сменился. Открой комнату заново.'
                : 'Этот предмет сейчас недоступен твоему персонажу.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Не удалось изменить полку. Повтори попытку.')));
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          data = load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Комната персонажа')),
      body: SafeArea(
          child: FutureBuilder<CharacterSnapshot?>(
              future: data,
              builder: (context, state) {
                if (state.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (state.hasError) {
                  return Center(
                      child: TextButton(
                          onPressed: () => setState(() {
                                data = load();
                              }),
                          child: const Text(
                              'Не удалось загрузить комнату. Повторить')));
                }
                final snapshot = state.data;
                if (snapshot == null) {
                  return const Center(child: Text('Персонаж сменился.'));
                }
                final stored =
                    snapshot.room.where((r) => r.slot == 1).firstOrNull;
                final displayed = snapshot.inventory
                    .where((i) => i.itemKey == stored?.itemKey)
                    .firstOrNull;
                return ListView(padding: const EdgeInsets.all(16), children: [
                  const Icon(Icons.home_outlined, size: 72),
                  ListTile(
                      title: Text(displayed?.title ?? 'Полка пуста'),
                      subtitle: Text(stored != null && displayed == null
                          ? 'Прежний выбор сейчас недоступен.'
                          : 'Полка текущего персонажа'),
                      trailing: stored == null
                          ? null
                          : IconButton(
                              tooltip: 'Освободить полку',
                              onPressed: busy ? null : () => choose(null),
                              icon: const Icon(Icons.close))),
                  if (snapshot.inventory.isEmpty)
                    const ListTile(title: Text('Нет предметов для размещения'))
                  else ...[
                    const ListTile(title: Text('Выбрать предмет')),
                    for (final item in snapshot.inventory)
                      ListTile(
                          leading: const Icon(Icons.inventory_2_outlined),
                          title: Text(item.title),
                          subtitle: Text(_itemSubtitle(item)),
                          trailing: displayed?.itemKey == item.itemKey
                              ? const Icon(Icons.check)
                              : null,
                          onTap: busy ? null : () => choose(item.itemKey))
                  ],
                ]);
              })));
}
