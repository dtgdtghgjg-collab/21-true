import 'package:material_ui/material_ui.dart';
import 'journal.dart';
import 'collection.dart';
import 'profile_page.dart';
import 'personal_profile.dart';
import 'legacy_progress.dart';
import 'reward_reconciliation.dart';
import 'reward_sources.dart' show hasActiveSlowCycle;
import 'slow_progress.dart';

export 'legacy_progress.dart' show ActivityProgress, readLegacyProgressIn;
export 'slow_progress.dart' show SlowCharacterProgress, CharacterProgressView;

String _signed(int value) => value < 0 ? '$value' : '+$value';

Future<ActivityProgress> readProgress(DateTime day) async {
  final db = await openJournal();
  return db.transaction((tx) async {
    final facts = await reconcileRewardFactsIn(tx);
    return facts == null
        ? readLegacyProgressIn(tx, day)
        : readSlowProgressIn(tx, facts, day);
  });
}

Future<bool> buyItem(String item) async {
  final db = await openJournal();
  return db.transaction((tx) async {
    if (await hasActiveSlowCycle(tx)) return false;
    final price = shopItems[item]!.price;
    final now = DateTime.now();
    final today = dayKey(now);
    final p = await readLegacyProgressIn(tx, now);
    if (p.pesetas < price ||
        (await tx.query('purchases', where: 'item=?', whereArgs: [item]))
            .isNotEmpty) {
      return false;
    }
    await tx.insert('purchases', {'item': item, 'day': today, 'price': price});
    return true;
  });
}

class ProgressPage extends StatefulWidget {
  const ProgressPage(this.day, {super.key, this.shopOnly = false});
  final bool shopOnly;
  final DateTime day;
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  late var data = readProgress(widget.day);
  bool buying = false;
  Future<void> purchase(String item) async {
    if (buying) return;
    setState(() => buying = true);
    try {
      final bought = await buyItem(item);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(bought
                ? 'Предмет добавлен в коллекцию'
                : 'Покупка недоступна. Проверь баланс и коллекцию.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось сохранить покупку.')));
      }
    } finally {
      if (mounted) {
        setState(() {
          buying = false;
          data = readProgress(widget.day);
        });
      }
    }
  }

  List<Widget> shopOffers(ActivityProgress p) => p.slowRules
      ? const [
          ListTile(
              title: Text(
                  'Цены по редкости утверждены. Ассортимент нового персонажа ещё не утверждён.'))
        ]
      : [
          if (dayKey(widget.day) != dayKey(DateTime.now()))
            const ListTile(title: Text('Для покупки выбери сегодняшний день')),
          for (final e in shopItems.entries)
            ListTile(
                title: Text(e.value.name),
                subtitle: Text('Цена в песетах · ${e.value.price}'),
                trailing: p.purchases.any((r) => r['item'] == e.key)
                    ? const Text('В коллекции')
                    : TextButton(
                        onPressed: buying ||
                                dayKey(widget.day) != dayKey(DateTime.now()) ||
                                p.pesetas < e.value.price
                            ? null
                            : () => purchase(e.key),
                        child: const Text('Купить'))),
        ];

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.shopOnly ? 'Магазин' : 'Прогресс')),
      body: FutureBuilder<ActivityProgress>(
          future: data,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                  child: TextButton(
                      onPressed: () => setState(() {
                            data = readProgress(widget.day);
                          }),
                      child: const Text('Не удалось загрузить. Повторить')));
            }
            final p = snapshot.data;
            if (p == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (widget.shopOnly) {
              return ListView(padding: const EdgeInsets.all(16), children: [
                ListTile(title: Text('Доступно песет: ${p.pesetas}')),
                ...shopOffers(p)
              ]);
            }
            final nextRank = p.nextRank;
            return ListView(padding: const EdgeInsets.all(16), children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Личный профиль'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => Scaffold(
                            appBar: AppBar(title: const Text('Личный профиль')),
                            body: SafeArea(
                                child: ListView(
                                    padding: const EdgeInsets.all(16),
                                    children: const [
                                  PersonalProfileCard()
                                ]))))),
              ),
              Text('Уровень ${p.level}',
                  style: Theme.of(context).textTheme.headlineMedium),
              Text(
                  '${p.xp} XP всего к ${MaterialLocalizations.of(context).formatMediumDate(widget.day)}'),
              if (p.slowRules && p.signedPesetaBalance < 0)
                Text(
                    'После исправлений осталось покрыть ${-p.signedPesetaBalance} песет. Купленные предметы сохранены.'),
              ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text('Песеты · ${p.pesetas}'),
                subtitle: const Text('История начислений'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _PesetaHistoryPage(p),
                    )),
              ),
              ListTile(
                  leading: const Icon(Icons.diamond_outlined),
                  title: Text('Изотрет · ${p.crystals}'),
                  subtitle: const Text('Награды и бонусы'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => Scaffold(
                              appBar:
                                  AppBar(title: const Text('Награды и бонусы')),
                              body: SafeArea(
                                  child: ListView.builder(
                                      itemCount: p.rewardHistory.length + 1,
                                      itemBuilder: (context, i) {
                                        if (i == 0) {
                                          return ListTile(
                                              title:
                                                  const Text('Правила наград'),
                                              subtitle: Text(p.slowRules
                                                  ? 'За каждое достижение и три дня с дейликами за календарную неделю — 1 изотрет. Повторы уменьшают награду, серия со второго дня даёт 3–15% после дневных ограничений.'
                                                  : 'За каждое достижение и три дня с дейликами за календарную неделю — 1 изотрет. '
                                                      'Три разных дела за день дают 1 XP. Серия дейликов со второго дня даёт от 1 до 3 XP в день.'));
                                        }
                                        final r = p.rewardHistory[i - 1];
                                        return ListTile(
                                            title: Text(r.reason),
                                            subtitle: Text(r.day),
                                            trailing: Text(r.xp != 0
                                                ? '${_signed(r.xp)} XP'
                                                : '${_signed(r.crystals)} изотрет'));
                                      })))))),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                  value: p.levelXp / p.levelCostXp,
                  semanticsLabel: 'Прогресс уровня',
                  semanticsValue: '${p.levelXp} из ${p.levelCostXp} XP'),
              Text(
                  'До уровня ${p.level + 1} — ${p.levelCostXp - p.levelXp} XP'),
              ListTile(
                  leading: const Icon(Icons.military_tech_outlined),
                  title: Text('Ранг персонажа · ${p.rank}'),
                  subtitle: Text(nextRank == null
                      ? 'Достигнут высший ранг'
                      : 'Следующий ранг ${nextRank.name} откроется на уровне ${nextRank.level}')),
              ExpansionTile(title: const Text('Опыт за период'), children: [
                for (final (period, start) in [
                  ('За день', widget.day),
                  (
                    'С понедельника',
                    DateTime(widget.day.year, widget.day.month,
                        widget.day.day - widget.day.weekday + 1)
                  ),
                  (
                    'С начала месяца',
                    DateTime(widget.day.year, widget.day.month)
                  ),
                  ('С начала года', DateTime(widget.day.year))
                ])
                  ListTile(
                      title: Text(period),
                      trailing: Text('${p.xpSince(start)} XP')),
                ListTile(
                    title: const Text('История опыта по дням'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      final days = p.xpByDay.keys.toList()
                        ..sort((a, b) => b.compareTo(a));
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => Scaffold(
                                  appBar: AppBar(
                                      title: const Text('История опыта')),
                                  body: SafeArea(
                                      child: days.isEmpty
                                          ? const Center(
                                              child: Text('Пока нет опыта'))
                                          : ListView.builder(
                                              itemCount: days.length,
                                              itemBuilder: (context, i) => ListTile(
                                                  title: Text(days[i]),
                                                  trailing: Text(
                                                      '${_signed(p.xpByDay[days[i]]!)} XP')))))));
                    }),
              ]),
              ListTile(
                  title: const Text('Выполнено дел'),
                  trailing: Text('${p.activities}')),
              ListTile(
                  title: Text(p.slowRules
                      ? 'Достигнуто дневных целей'
                      : 'Достигнуто целей по шагам'),
                  trailing: Text('${p.goals}')),
              ListTile(
                  title: const Text('Завершено фокус-сессий'),
                  trailing: Text('${p.sessions}')),
              ListTile(
                  leading: const Icon(Icons.insights),
                  title: const Text('Характеристики и навыки'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => DevelopmentPage.fromProgress(p)));
                    if (mounted) {
                      setState(() {
                        data = readProgress(widget.day);
                      });
                    }
                  }),
              const ListTile(title: Text('Достижения')),
              ExpansionTile(
                  title: const Text('Магазин'),
                  subtitle: Text('Доступно песет: ${p.pesetas}'),
                  children: shopOffers(p)),
              if (p.slowRules)
                const ListTile(
                    leading: Icon(Icons.inventory_2_outlined),
                    title: Text('Коллекция'),
                    subtitle: Text(
                        'Коллекция текущего персонажа во вкладке «Предметы».'))
              else
                ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: const Text('Коллекция'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => CollectionPage(p.milestones,
                                asOf: dayKey(widget.day),
                                activeDays: p.activityDays,
                                purchases: p.purchases)))),
              for (final name in collectionItems.keys)
                ListTile(
                    leading: Icon(p.milestones.containsKey(name)
                        ? Icons.emoji_events
                        : Icons.lock_outline),
                    title: Text(name == 'Семь дней подряд' &&
                            !p.milestones.containsKey(name)
                        ? 'Секретное достижение'
                        : name),
                    subtitle: Text(p.milestones[name] ?? 'Пока закрыто')),
            ]);
          }));
}

class _PesetaHistoryPage extends StatelessWidget {
  const _PesetaHistoryPage(this.progress);
  final ActivityProgress progress;

  @override
  Widget build(BuildContext context) {
    final slow = progress.slowProgress;
    if (slow != null) {
      final entries =
          slow.operations.where((entry) => entry.asset == 'peseta').toList();
      return Scaffold(
          appBar: AppBar(title: const Text('История песет')),
          body: SafeArea(
              child: Column(children: [
            ListTile(
                title: Text('Доступно · ${slow.pesetas}'),
                subtitle: Text(
                    'Начислено ${slow.earnedPesetaAmount} · потрачено ${slow.spent}')),
            if (slow.signedPesetas < 0)
              ListTile(
                  title: Text('Осталось покрыть ${-slow.signedPesetas} песет'),
                  subtitle:
                      const Text('Исправления не удаляют купленные предметы.')),
            const ListTile(
                subtitle: Text(
                    'За каждый начисленный XP — 5 песет. Исправления отражены отдельными строками.')),
            Expanded(
                child: entries.isEmpty
                    ? const Center(child: Text('Пока нет начислений'))
                    : ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final item = entries[index];
                          return ListTile(
                              title: Text(item.reason),
                              subtitle: Text(item.day),
                              trailing: Text(_signed(item.delta)));
                        })),
          ])));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('История песет')),
      body: SafeArea(
          child: Column(children: [
        ListTile(
            title: Text('Баланс · ${progress.pesetas}'),
            subtitle: const Text(
                'За каждое разное дело или привычку — одна песета в день.')),
        if (progress.spent > 0)
          ListTile(
              title: const Text('Потрачено в магазине'),
              trailing: Text('−${progress.spent}')),
        Expanded(
            child: progress.pesetaHistory.isEmpty
                ? const Center(child: Text('Пока нет начислений'))
                : ListView.builder(
                    itemCount: progress.pesetaHistory.length,
                    itemBuilder: (context, index) {
                      final item = progress.pesetaHistory[
                          progress.pesetaHistory.length - index - 1];
                      return ListTile(
                          title: Text(item.title),
                          subtitle: Text(MaterialLocalizations.of(context)
                              .formatFullDate(DateTime.parse(item.day))),
                          trailing: const Text('+1'));
                    })),
      ])),
    );
  }
}
