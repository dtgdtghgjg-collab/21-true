import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'balance_rules.dart' show skillThresholds;
import 'journal.dart' show openJournal;
import 'reward_sources.dart' show hasActiveSlowCycle;
import 'skill_catalog.dart';
import 'skill_template_links.dart';
import 'skill_template_service.dart';

class CatalogActualSkill {
  const CatalogActualSkill({
    required this.tagId,
    required this.name,
    required this.parentName,
    required this.xp,
  });

  final int? tagId;
  final String name;
  final String? parentName;
  final int xp;
}

class SkillCatalogSnapshot {
  SkillCatalogSnapshot({
    required this.activeSlow,
    required Map<String, int> links,
    required Iterable<CatalogActualSkill> actualSkills,
  })  : links = Map.unmodifiable(links),
        actualSkills = List.unmodifiable(actualSkills);

  final bool activeSlow;
  final Map<String, int> links;
  final List<CatalogActualSkill> actualSkills;

  CatalogActualSkill? associated(String templateId) {
    final tagId = links[templateId];
    if (tagId == null) return null;
    return actualSkills.where((s) => s.tagId == tagId).firstOrNull;
  }
}

/// Authoritative readonly status, independent of progress reconciliation.
/// The backend transaction verifies the same prerequisite again on add.
Future<SkillCatalogSnapshot> readSkillCatalogSnapshot() async {
  final db = await openJournal();
  return db.transaction((tx) async {
    final links = await readSkillTemplateLinks(tx);
    final activeSlow = await hasActiveSlowCycle(tx);
    final rows = await tx.rawQuery('''
      SELECT t.id,p.name,p.parent_skill,COALESCE(SUM(l.delta),0) AS xp
      FROM profile_entries p
      LEFT JOIN progress_tags t ON t.kind=p.kind AND t.profile_name=p.name
      LEFT JOIN character_cycles c ON c.status='active' AND c.rule_version='slow_v2'
      LEFT JOIN reward_ledger l ON l.cycle_id=c.id AND l.target_tag_id=t.id
        AND l.asset='skill_xp'
      WHERE p.kind='skill'
      GROUP BY t.id,p.name,p.parent_skill
      ORDER BY p.name
    ''');
    return SkillCatalogSnapshot(
      activeSlow: activeSlow,
      links: links,
      actualSkills: [
        for (final row in rows)
          CatalogActualSkill(
            tagId: row['id'] as int?,
            name: row['name'] as String,
            parentName: row['parent_skill'] as String?,
            xp: row['xp'] as int,
          )
      ],
    );
  });
}

typedef SkillTemplateStatus = ({
  bool available,
  bool added,
  String description,
});

SkillTemplateStatus skillTemplateStatus(
    SkillTemplate template, SkillCatalogSnapshot snapshot) {
  final root = skillTemplateById(template.rootId)!;
  final rootSkill = snapshot.associated(root.id);
  final name = rootSkill?.name ?? root.name;
  final prerequisite = 'Условие: «$name» · Практик (${skillThresholds[1]} XP).';
  final actual = snapshot.associated(template.id);
  if (snapshot.links.containsKey(template.id)) {
    return (
      available: false,
      added: true,
      description:
          '${actual == null ? 'Связь уже сохранена.' : 'Добавлен: ${actual.name}.'}'
              '${template.isRoot ? '' : ' $prerequisite'}',
    );
  }
  // Detect collisions only to prevent duplicate creation, never auto-link.
  final sameName = snapshot.actualSkills
      .any((s) => s.name.toLowerCase() == template.name.toLowerCase());
  if (sameName) {
    return (
      available: false,
      added: false,
      description: 'Навык с таким названием уже есть. Он не связан с шаблоном.'
          '${template.isRoot ? '' : ' $prerequisite'}',
    );
  }
  if (template.isRoot) {
    return (
      available: true,
      added: false,
      description: 'Самостоятельный корневой навык.',
    );
  }

  if (!snapshot.activeSlow) {
    return (
      available: false,
      added: false,
      description: '$prerequisite Нужен активный новый персонаж.',
    );
  }
  if (rootSkill == null || rootSkill.parentName != null) {
    return (
      available: false,
      added: false,
      description: '$prerequisite Сначала добавь корневой шаблон.',
    );
  }
  if (rootSkill.xp < skillThresholds[1]) {
    return (
      available: false,
      added: false,
      description:
          '$prerequisite Сейчас: ${rootSkill.xp} / ${skillThresholds[1]} XP.',
    );
  }
  return (
    available: true,
    added: false,
    description: '$prerequisite Условие выполнено.',
  );
}

String _normalized(String input) => input
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'\s+'), ' ');

final _roots = skillTemplates.where((t) => t.isRoot).toList(growable: false);
final _ordered = [
  for (final root in _roots) ...[
    root,
    for (final branch
        in skillTemplates.where((t) => t.parentId == root.id)) ...[
      branch,
      ...skillTemplates.where((t) => t.parentId == branch.id)
    ],
  ]
];

String _taxonomy(SkillTemplate template) {
  final root = skillTemplateById(template.rootId)!;
  if (template.isRoot) return root.name;
  final parent = skillTemplateById(template.parentId!)!;
  return parent.isRoot ? root.name : '${root.name} · ${parent.name}';
}

class SkillCatalogPage extends StatefulWidget {
  const SkillCatalogPage({
    super.key,
    this.load = readSkillCatalogSnapshot,
    this.add = addSkillTemplate,
    this.onChanged,
  });

  final Future<SkillCatalogSnapshot> Function() load;
  final Future<int> Function(String) add;
  final VoidCallback? onChanged;

  @override
  State<SkillCatalogPage> createState() => _SkillCatalogPageState();
}

class _SkillCatalogPageState extends State<SkillCatalogPage> {
  final _scroll = ScrollController();
  String _query = '', _category = '';
  SkillCatalogSnapshot? _snapshot;
  bool _loading = true, _saving = false;
  String? _error;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final generation = ++_loadGeneration;
    if (mounted) setState(() => _loading = true);
    try {
      final result = await widget.load();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _snapshot = result;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _snapshot = null;
        _error = 'Не удалось прочитать состояние навыков.';
      });
    }
  }

  Future<void> _add(SkillTemplate template) async {
    final snapshot = _snapshot;
    if (_saving ||
        _loading ||
        snapshot == null ||
        !skillTemplateStatus(template, snapshot).available) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.add(template.id);
      widget.onChanged?.call();
      if (!mounted) return;
      await _reload();
      if (mounted && _error == null) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Добавлен навык «${template.name}».')));
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Не удалось добавить навык.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _top() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _item(SkillTemplate t, SkillCatalogSnapshot? snapshot) {
    final status = snapshot == null ? null : skillTemplateStatus(t, snapshot);
    final depth = t.isRoot
        ? 0
        : t.parentId == t.rootId
            ? 1
            : 2;
    return Padding(
      padding: EdgeInsets.only(left: depth * 10, bottom: 6),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(
                  status?.added == true
                      ? Icons.check_circle_outline
                      : t.isRoot
                          ? Icons.account_tree_outlined
                          : Icons.subdirectory_arrow_right,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(t.name,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
              ]),
              Text(
                t.isRoot
                    ? 'Корень категории'
                    : 'Группа каталога: ${_taxonomy(t)}',
              ),
              const SizedBox(height: 4),
              Text(
                status?.description ?? 'Проверяем профиль…',
                key: ValueKey('skill-template-status-${t.id}'),
              ),
              if (status?.available == true)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey('skill-template-add-${t.id}'),
                    onPressed: _loading || _saving ? null : () => _add(t),
                    icon: const Icon(Icons.add),
                    label: const Text('Добавить навык'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _normalized(_query);
    final filtered = _ordered
        .where((t) =>
            (_category.isEmpty || t.category == _category) &&
            (query.isEmpty ||
                _normalized('${t.name} ${_taxonomy(t)}').contains(query)))
        .toList();
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Каталог навыков (${skillTemplates.length})'),
          actions: [
            IconButton(
                tooltip: 'Обновить состояние',
                onPressed:
                    _loading || _saving ? null : () => unawaited(_reload()),
                icon: const Icon(Icons.refresh))
          ],
        ),
        body: SafeArea(
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                          'Группы каталога помогают найти навык. Все дочерние шаблоны открываются от корня своей категории с уровня Практик (400 XP). Добавление не начисляет опыт.'),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('skill-catalog-search'),
                        decoration: const InputDecoration(
                          labelText: 'Поиск навыка',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (value) {
                          setState(() => _query = value);
                          _top();
                        },
                      ),
                      const SizedBox(height: 8),
                      DropdownButton<String>(
                        key: const ValueKey('skill-catalog-category'),
                        isExpanded: true,
                        value: _category,
                        items: [
                          const DropdownMenuItem(
                              value: '', child: Text('Все категории')),
                          for (final root in _roots)
                            DropdownMenuItem(
                              value: root.category,
                              child: Text(root.name,
                                  overflow: TextOverflow.ellipsis),
                            )
                        ],
                        onChanged: (value) {
                          setState(() => _category = value ?? '');
                          _top();
                        },
                      ),
                      Text(
                          'Найдено: ${filtered.length} из ${skillTemplates.length}'),
                      if (_loading || _saving) const LinearProgressIndicator(),
                      if (_error != null)
                        Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      if (filtered.isEmpty) const Text('Ничего не найдено.'),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                      (context, index) => _item(filtered[index], _snapshot),
                      childCount: filtered.length),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
