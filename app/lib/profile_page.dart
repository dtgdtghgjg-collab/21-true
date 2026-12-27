import 'package:material_ui/material_ui.dart';

import 'development.dart';

class DevelopmentPage extends StatefulWidget {
  const DevelopmentPage(this.profile, this.history, {super.key});
  final List<Map<String, Object?>> profile;
  final Map<(String, String), Map<String, int>> history;
  @override
  State<DevelopmentPage> createState() => _DevelopmentPageState();
}

class _DevelopmentPageState extends State<DevelopmentPage> {
  late final entries = [...widget.profile];
  bool skills = false;

  Future<void> add() async {
    final entry = await Navigator.push<Map<String, Object?>>(
        context,
        MaterialPageRoute(
            builder: (_) => _EntryForm(skills, [
                  for (final r in entries)
                    if (r['kind'] == 'skill' &&
                        r['parent_skill'] == null &&
                        (widget.history[('skills', r['name'] as String)]?.values
                                    .fold<int>(0, (a, b) => a + b) ??
                                0) >=
                            21)
                      r['name'] as String
                ])));
    if (entry != null && mounted) setState(() => entries.add(entry));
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
          Text(skills
              ? 'Практик — с 21 XP, мастер — с 63 XP по навыку. С уровня практика можно добавить свою специализацию.'
              : 'Пять составляющих формируют характеристику. Каждые 21 XP дают один балл. В рост засчитывается до 21 XP в день.'),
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
                                  ? '${skillTier(item.score)} · ${item.score} XP'
                                  : '${item.score} / 100'),
                              LinearProgressIndicator(
                                  value: skills
                                      ? (item.score / 63).clamp(0, 1)
                                      : item.score / 100),
                            ]),
                        children: [
                          if (item.history.isEmpty)
                            const ListTile(title: Text('Выполнений пока нет')),
                          for (final e
                              in item.history.entries.toList().reversed)
                            ListTile(
                                title: Text(e.key),
                                trailing: Text('+${e.value} XP')),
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
        if (widget.skills)
          ExpansionTile(title: const Text('Каталог специализаций'), children: [
            for (final g in skillCatalog.entries)
              ExpansionTile(title: Text(g.key), children: [
                for (final n in g.value)
                  ListTile(
                      title: Text(n),
                      onTap: () {
                        group.text = g.key;
                        name.text = n;
                      })
              ])
          ]),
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
