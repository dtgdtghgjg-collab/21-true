import 'package:material_ui/material_ui.dart';

import 'character_cycle_service.dart';

class CharacterArchivePage extends StatefulWidget {
  const CharacterArchivePage({super.key});
  @override
  State<CharacterArchivePage> createState() => _CharacterArchivePageState();
}

class _CharacterArchivePageState extends State<CharacterArchivePage> {
  late Future<CharacterState> data = readCharacterState();
  void reload() {
    setState(() {
      data = readCharacterState();
    });
  }

  Future<void> begin(CharacterState view) async {
    final created = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => _NewCharacterPage(view: view)));
    if (!mounted || created == null) return;
    reload();
    if (created) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Новый персонаж создан. Проверь текущий прогресс и архив.')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Персонаж и архив')),
      body: SafeArea(
          child: FutureBuilder<CharacterState>(
              future: data,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError || snapshot.data == null) {
                  return Center(
                      child: TextButton(
                          onPressed: reload,
                          child: const Text(
                              'Не удалось загрузить персонажа. Повторить')));
                }
                final state = snapshot.data!, current = state.current;
                return ListView(padding: const EdgeInsets.all(16), children: [
                  Text(
                      current == null
                          ? 'Первый персонаж'
                          : state.needsCreation
                              ? 'Прежний прогресс'
                              : 'Текущий персонаж',
                      style: Theme.of(context).textTheme.titleLarge),
                  if (current != null) ...[
                    _CycleSummary(snapshot: current),
                    TextButton.icon(
                        onPressed: () =>
                            _openSnapshot(context, current, archived: false),
                        icon: const Icon(Icons.visibility_outlined),
                        label:
                            const Text('Посмотреть полный текущий прогресс')),
                  ] else
                    const ListTile(
                        title: Text('Персонаж ещё не создан'),
                        subtitle: Text(
                            'Первый персонаж начнёт с уровня 1, ранга F и без накопленного опыта.')),
                  if (state.canStartNew) ...[
                    FilledButton(
                        onPressed: () => begin(state),
                        child: Text(current == null
                            ? 'Создать персонажа'
                            : 'Начать нового персонажа')),
                    Text(state.willArchiveCurrent
                        ? 'Прежний накопленный прогресс останется в архиве.'
                        : 'Пустой архив не создаётся.'),
                  ],
                  const SizedBox(height: 20),
                  Text('Архив персонажей',
                      style: Theme.of(context).textTheme.titleLarge),
                  if (state.archived.isEmpty)
                    const ListTile(title: Text('Архив пока пуст')),
                  for (final archived in state.archived)
                    Card(
                        child: ListTile(
                            title: Text('Персонаж · цикл ${archived.cycleId}'),
                            subtitle: Text(
                                '${_period(context, archived)}\nУровень ${archived.level} · Ранг ${archived.rank}'),
                            trailing: const Icon(Icons.lock_outline),
                            onTap: () => _openSnapshot(context, archived,
                                archived: true))),
                ]);
              })));
}

String _period(BuildContext context, CharacterSnapshot snapshot) {
  final localizations = MaterialLocalizations.of(context);
  final start = snapshot.startedAt;
  final end = snapshot.closedAt;
  final first = start == null
      ? 'Начало цикла неизвестно'
      : localizations.formatMediumDate(start.toLocal());
  return end == null
      ? first
      : '$first — ${localizations.formatMediumDate(end.toLocal())}';
}

Future<void> _openSnapshot(BuildContext context, CharacterSnapshot snapshot,
        {required bool archived}) =>
    Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => Scaffold(
                appBar: AppBar(
                    title: Text(
                        archived ? 'Архив персонажа' : 'Текущий персонаж')),
                body: SafeArea(
                    child:
                        ListView(padding: const EdgeInsets.all(16), children: [
                  if (archived)
                    const Text(
                        'Завершённый цикл. Данные сохранены по тогдашним правилам; доступен только просмотр.'),
                  _CycleSummary(snapshot: snapshot),
                  ExpansionTile(title: const Text('Характеристики'), children: [
                    if (snapshot.traits.isEmpty)
                      const ListTile(title: Text('Нет характеристик')),
                    for (final trait in snapshot.traits)
                      ListTile(
                          title: Text(trait.name),
                          subtitle: Text(
                              '${trait.group} · Начальная оценка ${trait.baseline} · ${trait.trainingXp} XP развития'),
                          trailing: Text('${trait.displayedValue} / 100')),
                  ]),
                  ExpansionTile(title: const Text('Навыки'), children: [
                    if (snapshot.skills.isEmpty)
                      const ListTile(title: Text('Нет навыков')),
                    for (final skill in snapshot.skills)
                      ListTile(
                          title: Text(skill.name),
                          subtitle: Text(skill.group),
                          trailing:
                              Text('${skill.xp} XP · Ступень ${skill.tier}')),
                  ]),
                  ExpansionTile(title: const Text('Достижения'), children: [
                    if (snapshot.achievements.isEmpty)
                      const ListTile(title: Text('Нет достижений')),
                    for (final a in snapshot.achievements)
                      ListTile(
                          leading: const Icon(Icons.emoji_events_outlined),
                          title: Text(a.title),
                          subtitle: Text(a.day)),
                  ]),
                  ExpansionTile(title: const Text('Инвентарь'), children: [
                    if (snapshot.inventory.isEmpty)
                      const ListTile(title: Text('Инвентарь пуст')),
                    for (final item in snapshot.inventory)
                      ListTile(
                          title: Text(item.title),
                          subtitle: Text([
                            if (item.rarity != null) item.rarity!,
                            if (item.day != null) item.day!,
                            if (item.price != null) '${item.price} песет'
                          ].join(' · '))),
                  ]),
                  ExpansionTile(title: const Text('Комната'), children: [
                    if (snapshot.room.isEmpty)
                      const ListTile(title: Text('Комната пуста')),
                    for (final room in snapshot.room)
                      ListTile(
                          title: Text(room.itemName),
                          subtitle: Text('Место ${room.slot}')),
                  ]),
                ])))));

// All metrics come from the frozen snapshot rather than today's balance rules.
class _CycleSummary extends StatelessWidget {
  const _CycleSummary({required this.snapshot});
  final CharacterSnapshot snapshot;
  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_period(context, snapshot)),
            Text('Уровень ${snapshot.level} · Ранг ${snapshot.rank}',
                style: Theme.of(context).textTheme.titleLarge),
            Text('${snapshot.xp} XP'),
            Text(
                'Песеты: ${snapshot.spendablePesetas} · Изотрет: ${snapshot.spendableIsotret}'),
            Text(
                'Получено песет: ${snapshot.earnedPesetas} · Потрачено: ${snapshot.spentPesetas}'),
            if (snapshot.pesetaDeficit > 0)
              Text('Непокрытые расходы: ${snapshot.pesetaDeficit} песет'),
            Text('Получено изотретов: ${snapshot.earnedIsotret}'),
            Text(
                'Выполнено дел: ${snapshot.activities} · Серия: ${snapshot.streak} дн.'),
            Text(
                'Целей: ${snapshot.goals} · Фокус-сессий: ${snapshot.sessions}'),
            Text(
                'Достижения: ${snapshot.achievements.length} · Предметы: ${snapshot.inventory.length}'),
          ])));
}

enum _BaselineChoice { preserve, custom }

class _NewCharacterPage extends StatefulWidget {
  const _NewCharacterPage({required this.view});
  final CharacterState view;
  @override
  State<_NewCharacterPage> createState() => _NewCharacterPageState();
}

class _NewCharacterPageState extends State<_NewCharacterPage> {
  _BaselineChoice? choice;
  late final draft = {
    for (final trait in widget.view.baselineChoices)
      trait.tagId: trait.priorBaseline
  };
  bool busy = false;
  String? error;
  Future<void> confirm() async {
    if (busy || (choice == null && draft.isNotEmpty)) return;
    final preserve = choice != _BaselineChoice.custom;
    final baselines = preserve
        ? {
            for (final trait in widget.view.baselineChoices)
              trait.tagId: trait.priorBaseline
          }
        : Map<int, int>.of(draft);
    final current = widget.view.current;
    final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(current == null
                    ? 'Создать персонажа?'
                    : 'Начать нового персонажа?'),
                scrollable: true,
                content: Text(
                    '${widget.view.willArchiveCurrent ? 'Прежний персонаж и накопленный прогресс сохранится в архиве.' : 'Пустой архив не создаётся.'}\n\n'
                    'Новый старт: уровень 1, ранг F, 0 XP, 0 песет, 0 изотретов. Прежние награды, инвентарь и предметы комнаты не переходят в новый цикл.\n\n'
                    'Личные заметки, календарь, дела, привычки, проекты и сведения о тебе остаются.\n\n'
                    '${preserve ? 'Прежние стартовые самооценки характеристик сохранятся.' : 'Сохранятся выбранные новые стартовые самооценки.'} Рост характеристик и навыков начинается заново.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Подтвердить новый старт'))
                ]));
    if (!mounted || accepted != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await startNewCharacter(
          expectedCycleId: widget.view.expectedCycleId,
          previewToken: widget.view.previewToken,
          baselines: baselines);
      if (mounted) Navigator.pop(context, true);
    } on CharacterCycleProblem catch (problem) {
      if (mounted) {
        setState(() {
          busy = false;
          error = problem.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Не удалось начать нового персонажа. Попробуй ещё раз.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
          appBar: AppBar(title: const Text('Новый персонаж')),
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(16), children: [
            if (widget.view.current != null)
              _CycleSummary(snapshot: widget.view.current!),
            const Text(
                'Новый персонаж начнёт с уровня 1, ранга F и нулевого накопленного опыта и валют.'),
            const Text(
                'Определения характеристик и навыков сохранятся; заработанный прогресс начинается с нуля.'),
            const SizedBox(height: 16),
            Text('Начальные самооценки',
                style: Theme.of(context).textTheme.titleLarge),
            if (draft.isEmpty)
              const Text(
                  'Пока нет заданных подхарактеристик. Их можно добавить позже в профиле.')
            else ...[
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(
                    label: const Text('Сохранить прежние'),
                    selected: choice == _BaselineChoice.preserve,
                    onSelected: busy
                        ? null
                        : (_) =>
                            setState(() => choice = _BaselineChoice.preserve)),
                ChoiceChip(
                    label: const Text('Задать свои 0–100'),
                    selected: choice == _BaselineChoice.custom,
                    onSelected: busy
                        ? null
                        : (_) =>
                            setState(() => choice = _BaselineChoice.custom)),
              ]),
              if (choice == _BaselineChoice.custom) ...[
                TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                              for (final id in draft.keys) {
                                draft[id] = 0;
                              }
                            }),
                    child: const Text('Обнулить все стартовые значения')),
                for (final trait in widget.view.baselineChoices)
                  ListTile(
                      title: Text(trait.name),
                      subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(trait.group),
                            Slider(
                                value: draft[trait.tagId]!.toDouble(),
                                min: 0,
                                max: 100,
                                divisions: 100,
                                semanticFormatterCallback: (v) =>
                                    '${v.round()} из 100',
                                label: '${draft[trait.tagId]}',
                                onChanged: busy
                                    ? null
                                    : (v) => setState(
                                        () => draft[trait.tagId] = v.round()))
                          ]),
                      trailing: Text('${draft[trait.tagId]} / 100')),
              ] else if (choice == _BaselineChoice.preserve)
                const Text(
                    'Сохраняются твои текущие начальные оценки. Накопленный прогресс не переносится.'),
            ],
            if (error != null) ...[
              Semantics(liveRegion: true, child: Text(error!)),
              TextButton(
                  onPressed: busy ? null : () => Navigator.pop(context, false),
                  child: const Text('Обновить данные и начать заново')),
            ],
            FilledButton(
                onPressed: busy || (draft.isNotEmpty && choice == null)
                    ? null
                    : confirm,
                child: const Text('Проверить новый старт')),
            if (busy) const LinearProgressIndicator()
          ]))));
}
