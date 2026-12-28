import 'package:material_ui/material_ui.dart';

import 'development.dart';
import 'balance_rules.dart';
import 'legacy_progress.dart';
import 'slow_progress.dart';
import 'journal.dart' show openJournal;
import 'skill_catalog_page.dart';
import 'skill_tree_page.dart';

class DevelopmentPage extends StatefulWidget {
  const DevelopmentPage(this.profile, this.history, {this.slow, super.key});
  factory DevelopmentPage.fromProgress(ActivityProgress progress, {Key? key}) =>
      DevelopmentPage(progress.profile, progress.tagHistory,
          slow: progress.slowProgress, key: key);
  final SlowCharacterProgress? slow;
  final List<Map<String, Object?>> profile;
  final Map<(String, String), Map<String, int>> history;
  @override
  State<DevelopmentPage> createState() => _DevelopmentPageState();
}

class _DevelopmentPageState extends State<DevelopmentPage> {
  late final entries = [...widget.profile];
  late var active = widget.slow;
  bool skills = false;

  Future<void> _openCatalog() async {
    var changed = false;
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => SkillCatalogPage(onChanged: () => changed = true)));
    if (!changed || !mounted) return;
    try {
      final current = active;
      if (current == null) {
        final db = await openJournal();
        final configured = await db.query('profile_entries');
        if (!mounted) return;
        setState(() {
          entries
            ..clear()
            ..addAll(configured);
        });
      } else {
        // Use the ordinary development refresh after the explicit add;
        // the template picker itself reads links/XP without reconciliation.
        final refreshed =
            await readCurrentSlowProgress(DateTime.parse(current.asOf));
        if (refreshed == null || !mounted) return;
        setState(() {
          active = refreshed;
          entries
            ..clear()
            ..addAll(refreshed.profile);
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Навык сохранён. Обнови экран развития.')));
      }
    }
  }

  List<SkillTreeNode> _actualTree() {
    final current = active;
    if (current != null) {
      return [
        for (final tag
            in current.tags.where((t) => t.kind == RewardTagKind.skill))
          SkillTreeNode(
            id: 'tag:${tag.id}',
            name: tag.name,
            group: tag.group,
            parentName: tag.parent,
            configured: tag.configured,
            xp: tag.xp,
            tier: skillTierNameV2(tag.xp),
          )
      ];
    }
    final configured = entries.where((r) => r['kind'] == 'skill');
    final names = {
      for (final r in configured) r['name'] as String,
      for (final key in widget.history.keys)
        if (key.$1 == 'skills') key.$2,
    };
    return [for (final name in names) _legacyTreeNode(name, configured)];
  }

  SkillTreeNode _legacyTreeNode(
      String name, Iterable<Map<String, Object?>> configured) {
    final row = configured.where((r) => r['name'] == name).firstOrNull;
    final xp = (widget.history[('skills', name)] ?? const <String, int>{})
        .values
        .fold<int>(0, (a, b) => a + b);
    final id = row?['tag_id'];
    return SkillTreeNode(
      id: id is int ? 'tag:$id' : 'legacy:$name',
      name: name,
      group: row?['group_name'] as String? ?? 'Без группы',
      parentName: row?['parent_skill'] as String?,
      configured: row != null,
      xp: xp,
      tier: skillTier(xp),
    );
  }

  Future<void> add() async {
    final current = active;
    final parents = current == null
        ? [
            for (final r in entries)
              if (r['kind'] == 'skill' &&
                  r['parent_skill'] == null &&
                  (widget.history[('skills', r['name'] as String)]?.values
                              .fold<int>(0, (a, b) => a + b) ??
                          0) >=
                      21)
                r['name'] as String
          ]
        : [
            for (final tag in current.tags)
              if (tag.kind == RewardTagKind.skill &&
                  tag.configured &&
                  tag.parent == null &&
                  tag.xp >= skillThresholds[1])
                tag.name
          ];
    final entry = await Navigator.push<Map<String, Object?>>(context,
        MaterialPageRoute(builder: (_) => _EntryForm(skills, parents)));
    if (entry == null || !mounted) return;
    if (current == null) {
      setState(() => entries.add(entry));
      return;
    }
    try {
      final refreshed =
          await readCurrentSlowProgress(DateTime.parse(current.asOf));
      if (refreshed != null && mounted) {
        setState(() {
          active = refreshed;
          entries
            ..clear()
            ..addAll(refreshed.profile);
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Настройка сохранена. Обнови экран развития.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = skills ? 'skill' : 'trait';
    final field = skills ? 'skills' : 'traits';
    final configured = entries.where((r) => r['kind'] == kind);
    final groups = <String,
        List<
            ({
              String name,
              String? parent,
              int score,
              Map<String, int> history
            })>>{};
    final current = active;
    if (current == null) {
      final names = {
        for (final r in configured) r['name'] as String,
        for (final key in widget.history.keys)
          if (key.$1 == field) key.$2
      };
      for (final name in names) {
        final row = configured.where((r) => r['name'] == name).firstOrNull;
        final group = row?['group_name'] as String? ?? 'Без группы';
        final history = widget.history[(field, name)] ?? {};
        final score = skills
            ? history.values.fold<int>(0, (a, b) => a + b)
            : traitScore(row?['baseline'] as int? ?? 0, history);
        (groups[group] ??= []).add((
          name: name,
          parent: row?['parent_skill'] as String?,
          score: score,
          history: history
        ));
      }
    } else {
      for (final tag in current.tags.where((tag) => tag.kind.name == kind)) {
        (groups[tag.group] ??= []).add((
          name: tag.name,
          parent: tag.parent,
          score: tag.displayedValue,
          history: tag.history
        ));
      }
    }
    return Scaffold(
        appBar: AppBar(title: const Text('Развитие')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(spacing: 8, children: [
            for (final (showSkills, label) in [
              (false, 'Характеристики'),
              (true, 'Навыки')
            ])
              ChoiceChip(
                  label: Text(label),
                  selected: skills == showSkills,
                  onSelected: (_) => setState(() => skills = showSkills))
          ]),
          TextButton.icon(
              onPressed: add,
              icon: const Icon(Icons.add),
              label: Text(
                  skills ? 'Добавить навык' : 'Добавить подхарактеристику')),
          if (skills)
            Wrap(spacing: 8, runSpacing: 4, children: [
              TextButton.icon(
                  onPressed: _openCatalog,
                  icon: const Icon(Icons.search),
                  label: const Text('Каталог навыков (500)')),
              TextButton.icon(
                  onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                          builder: (_) => SkillTreePage(_actualTree(),
                              slowRules: active != null))),
                  icon: const Icon(Icons.account_tree_outlined),
                  label: const Text('Дерево развития')),
            ]),
          Text(current == null
              ? (skills
                  ? 'Практик — с 21 XP, мастер — с 63 XP по навыку. С уровня практика можно добавить свою специализацию.'
                  : 'Пять составляющих формируют характеристику. Каждые 21 XP дают один балл. В рост засчитывается до 21 XP в день.')
              : (skills
                  ? 'Базовый → Ученик (100 XP) → Практик (400) → Специалист (1200) → Мастер (3000). Ветка открывается с Практика.'
                  : 'Каждые 200 профильных XP дают один балл. На каждую подхарактеристику засчитывается до 50 XP в день.')),
          for (final g in groups.entries)
            ExpansionTile(
                initiallyExpanded: true,
                title: Text(g.key),
                subtitle: skills || g.key == 'Без группы'
                    ? null
                    : Text(
                        '${g.value.fold<int>(0, (a, b) => a + b.score) ~/ 5} / 100 · составляющих ${g.value.length}/5'),
                children: [
                  for (final item in g.value)
                    ExpansionTile(
                        title: Text(item.name),
                        subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (item.parent != null)
                                Text('Специализация навыка «${item.parent}»'),
                              Text(skills
                                  ? '${current == null ? skillTier(item.score) : skillTierNameV2(item.score)} · ${item.score} XP'
                                  : '${item.score} / 100'),
                              LinearProgressIndicator(
                                  value: skills
                                      ? (item.score /
                                              (current == null
                                                  ? 63
                                                  : skillThresholds.last))
                                          .clamp(0, 1)
                                      : item.score / 100),
                            ]),
                        children: [
                          if (item.history.isEmpty)
                            const ListTile(title: Text('Выполнений пока нет')),
                          for (final e
                              in item.history.entries.toList().reversed)
                            ListTile(
                                title: Text(e.key),
                                trailing: Text(
                                    '${e.value < 0 ? '' : '+'}${e.value} XP')),
                        ])
                ])
        ])));
  }
}

class _EntryForm extends StatefulWidget {
  const _EntryForm(this.skills, this.parents);
  final bool skills;
  final List<String> parents;
  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  final group = TextEditingController(),
      name = TextEditingController(),
      baseline = TextEditingController(text: '0');
  bool busy = false;
  String? error;
  String? parent;
  @override
  void dispose() {
    group.dispose();
    name.dispose();
    baseline.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final kind = widget.skills ? 'skill' : 'trait';
      final value = widget.skills ? 0 : int.tryParse(baseline.text) ?? -1;
      final entry = await addProfileEntry(kind, group.text, name.text, value,
          parentSkill: parent);
      if (mounted) Navigator.pop(context, entry);
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Не удалось сохранить. Попробуй ещё раз.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title:
              Text(widget.skills ? 'Новый навык' : 'Новая подхарактеристика')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
            controller: group,
            decoration: InputDecoration(
                labelText:
                    widget.skills ? 'Направление' : 'Главная характеристика',
                hintText: widget.skills
                    ? 'Например, музыка'
                    : 'Например, интеллект')),
        TextField(
            controller: name,
            decoration: InputDecoration(
                labelText: widget.skills
                    ? 'Навык или специализация'
                    : 'Подхарактеристика',
                hintText: widget.skills
                    ? 'Например, импровизация'
                    : 'Например, память')),
        if (widget.skills && widget.parents.isNotEmpty)
          DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: '',
              decoration: const InputDecoration(labelText: 'Ветка навыка'),
              items: [
                const DropdownMenuItem(
                    value: '', child: Text('Самостоятельный навык')),
                for (final p in widget.parents)
                  DropdownMenuItem(value: p, child: Text(p))
              ],
              onChanged: (v) => parent = v == '' ? null : v),
        if (!widget.skills)
          TextField(
              controller: baseline,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Начальное значение (0–100)')),
        if (error != null) Text(error!),
        FilledButton(
            onPressed: busy ? null : save, child: const Text('Сохранить')),
      ])));
}
