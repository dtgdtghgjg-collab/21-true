import 'package:material_ui/material_ui.dart';

import 'cycle_shop_room.dart';
import 'journal.dart';

/// Route only from an active slow character after the cycle engine is wired.
/// Never show the legacy prototype prices on this page.
class SlowShopPage extends StatefulWidget {
  const SlowShopPage(
      {super.key,
      required this.cycleId,
      this.offers = approvedCycleShopOffers});
  final int cycleId;
  final Map<String, CycleShopOffer> offers;
  @override
  State<SlowShopPage> createState() => _SlowShopPageState();
}

class _SlowShopPageState extends State<SlowShopPage> {
  late Future<CycleShopState?> data = load();
  bool busy = false;
  Future<CycleShopState?> load() async =>
      readCycleShop(await openJournal(), widget.cycleId);
  Future<void> buy(String key) async {
    if (busy || !widget.offers.containsKey(key)) return;
    setState(() => busy = true);
    try {
      final result = await buyCycleItem(await openJournal(),
          expectedCycleId: widget.cycleId,
          itemKey: key,
          approvedOffers: widget.offers);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(switch (result) {
          CyclePurchaseResult.purchased =>
            'Предмет добавлен в коллекцию текущего персонажа.',
          CyclePurchaseResult.alreadyOwned => 'Предмет уже есть в коллекции.',
          CyclePurchaseResult.pricePending =>
            'Предмет ещё не утверждён для нового магазина.',
          CyclePurchaseResult.insufficient => 'Недостаточно доступных песет.',
          CyclePurchaseResult.cycleChanged =>
            'Персонаж сменился. Открой магазин заново.',
        })));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Не удалось завершить покупку. Проверь баланс и коллекцию.')));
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
      appBar: AppBar(title: const Text('Магазин')),
      body: SafeArea(
          child: FutureBuilder<CycleShopState?>(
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
                              'Не удалось загрузить магазин. Повторить')));
                }
                final shop = state.data;
                if (shop == null) {
                  return const Center(
                      child: Text('Персонаж сменился. Открой магазин заново.'));
                }
                return ListView(padding: const EdgeInsets.all(16), children: [
                  ListTile(
                      title: Text('Доступно песет: ${shop.spendablePesetas}')),
                  if (widget.offers.isEmpty)
                    const ListTile(
                        leading: Icon(Icons.lock_outline),
                        title: Text(
                            'Ассортимент нового персонажа ещё не утверждён'),
                        subtitle: Text(
                            'Цены по редкости утверждены. Старый ассортимент не переносится, прежние покупки сохранены в архиве.')),
                  const ListTile(title: Text('Утверждённые цены по редкости')),
                  for (final rarity in CycleShopRarity.values)
                    ListTile(
                        title: Text(rarity.label),
                        trailing: Text('${rarity.price} песет')),
                  for (final entry in widget.offers.entries)
                    ListTile(
                        title: Text(entry.value.title),
                        subtitle: Text(
                            '${entry.value.rarity.label} · ${entry.value.price} песет'),
                        trailing:
                            shop.purchases.any((p) => p['item'] == entry.key)
                                ? const Text('В коллекции')
                                : TextButton(
                                    onPressed: busy ||
                                            entry.value.price >
                                                shop.spendablePesetas
                                        ? null
                                        : () => buy(entry.key),
                                    child: const Text('Купить')))
                ]);
              })));
}
