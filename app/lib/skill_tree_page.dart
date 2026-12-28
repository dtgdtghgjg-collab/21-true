import 'package:material_ui/material_ui.dart';

import 'balance_rules.dart' show skillThresholds;

class SkillTreeNode {
  const SkillTreeNode({
    required this.id,
    required this.name,
    required this.group,
    required this.parentName,
    required this.configured,
    required this.xp,
    required this.tier,
  });

  /// Stable tag ID in the active cycle; actual configured name for V1 display.
  final String id, name, group, tier;
  final String? parentName;
  final bool configured;
  final int xp;
}

class SkillTreeRow {
  const SkillTreeRow(this.node,
      {this.parent,
      this.childCount = 0,
      this.lastChild = false,
      this.disconnected = false});
  final SkillTreeNode node;
  final SkillTreeNode? parent;
  final int childCount;
  final bool lastChild, disconnected;
  bool get isChild => parent != null;
}

/// Actual configured parent relationships, not the template taxonomy.
/// Backend permits a configured root and one child level; impossible or
/// ambiguous imported links are shown disconnected instead of invented.
List<SkillTreeRow> buildSkillTreeRows(Iterable<SkillTreeNode> input) {
  final nodes = input.toList(growable: false);
  final roots = nodes.where((node) => node.parentName == null).toList();
  final rootsByName = <String, List<SkillTreeNode>>{};
  for (final root in roots.where((node) => node.configured)) {
    (rootsByName[root.name] ??= []).add(root);
  }
  final children = <String, List<SkillTreeNode>>{};
  final disconnected = <SkillTreeNode>[];
  for (final node in nodes.where((node) => node.parentName != null)) {
    final parents = rootsByName[node.parentName];
    if (parents == null ||
        parents.length != 1 ||
        parents.single.id == node.id) {
      disconnected.add(node);
    } else {
      (children[parents.single.id] ??= []).add(node);
    }
  }
  return [
    for (final root in roots) ...[
      SkillTreeRow(root, childCount: children[root.id]?.length ?? 0),
      for (final (index, child)
          in (children[root.id] ?? const <SkillTreeNode>[]).indexed)
        SkillTreeRow(child,
            parent: root, lastChild: index == children[root.id]!.length - 1),
    ],
    for (final node in disconnected) SkillTreeRow(node, disconnected: true),
  ];
}

class SkillTreePage extends StatelessWidget {
  const SkillTreePage(this.nodes, {required this.slowRules, super.key});

  final List<SkillTreeNode> nodes;
  final bool slowRules;

  @override
  Widget build(BuildContext context) {
    final rows = buildSkillTreeRows(nodes);
    final threshold = slowRules ? skillThresholds[1] : 21;
    return Scaffold(
      appBar: AppBar(title: const Text('Дерево развития')),
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  rows.isEmpty
                      ? 'Настроенных навыков и опыта пока нет. Добавь навык вручную или из каталога.'
                      : 'Здесь показаны только реальные навыки профиля и их связи. Условие новой специализации: корневой навык на уровне Практик ($threshold XP).',
                ),
              );
            }
            final row = rows[index - 1];
            final node = row.node;
            final theme = Theme.of(context);
            final parent = row.parent;
            final card = Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(node.name, style: theme.textTheme.titleMedium),
                    Text('${node.group} · ${node.tier} · ${node.xp} XP'),
                    if (!node.configured)
                      const Text('Получен опыт; навык не настроен в профиле.'),
                    if (parent != null) ...[
                      Text('Специализация: «${parent.name}»'),
                      Text(
                          'Условие новой ветки: Практик ($threshold XP). Корень сейчас: ${parent.xp} XP.'),
                    ] else if (row.disconnected)
                      Text(
                          'Связь с «${node.parentName}» недоступна; навык показан отдельно.')
                    else if (node.configured)
                      Text(
                        node.xp >= threshold
                            ? 'Можно добавить специализацию.'
                            : 'Для новой специализации: ${node.xp} / $threshold XP.',
                      ),
                    if (row.childCount > 0) Text('Ветвей: ${row.childCount}'),
                  ],
                ),
              ),
            );
            final content = Padding(
              padding: EdgeInsets.only(
                left: row.isChild ? 32 : 0,
                bottom: 8,
              ),
              child: card,
            );
            return Semantics(
              key: ValueKey('skill-tree-node-${node.id}'),
              container: true,
              child: CustomPaint(
                painter: (row.isChild || row.childCount > 0)
                    ? _BranchPainter(
                        color: theme.colorScheme.outline,
                        child: row.isChild,
                        last: row.lastChild)
                    : null,
                child: content,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Tree lines use text-independent positional branches on a narrow phone.
class _BranchPainter extends CustomPainter {
  const _BranchPainter({
    required this.color,
    required this.child,
    required this.last,
  });

  final Color color;
  final bool child, last;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    const x = 12.0;
    if (child) {
      final middle = (size.height - 8) / 2;
      canvas.drawLine(
          Offset(x, 0), Offset(x, last ? middle : size.height), paint);
      canvas.drawLine(Offset(x, middle), Offset(32, middle), paint);
    } else {
      canvas.drawLine(
          Offset(x, (size.height - 8).clamp(0, size.height).toDouble()),
          Offset(x, size.height),
          paint);
    }
  }

  @override
  bool shouldRepaint(_BranchPainter oldDelegate) =>
      color != oldDelegate.color ||
      child != oldDelegate.child ||
      last != oldDelegate.last;
}
