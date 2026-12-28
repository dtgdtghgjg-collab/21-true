import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/skill_catalog.dart';
import 'package:app21/skill_catalog_page.dart';
import 'package:app21/skill_template_service.dart';
import 'package:app21/skill_tree_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const rootId = 'skill-a01-01',
    branchId = 'skill-a01-02',
    leafId = 'skill-a01-06';

void main() {
  test('Read-only catalog status and explicit root creation award no XP',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final folder = await Directory.systemTemp.createTemp('app21-skill-picker-');
    await databaseFactory.setDatabasesPath(folder.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final before = await db.query('reward_ledger');
    final empty = await readSkillCatalogSnapshot();
    expect(empty.links, isEmpty);
    expect(empty.actualSkills, isEmpty);
    expect(await db.query('profile_entries'), isEmpty);
    expect(await db.query('reward_ledger'), before);
    expect(skillTemplateStatus(skillTemplateById(rootId)!, empty).available,
        isTrue);
    expect(skillTemplateStatus(skillTemplateById(branchId)!, empty).available,
        isFalse);
    final tag = await addSkillTemplate(rootId);
    final snapshot = await readSkillCatalogSnapshot();
    expect(snapshot.links, {rootId: tag});
    expect(snapshot.associated(rootId)?.xp, 0);
    expect(snapshot.actualSkills, hasLength(1));
    expect(skillTemplateStatus(skillTemplateById(rootId)!, snapshot).added,
        isTrue);
    expect(skillTemplateStatus(skillTemplateById(leafId)!, snapshot).available,
        isFalse);
    expect(await db.query('reward_ledger'), before);
  });

  testWidgets(
      '500 catalog filters, one explicit root, exact root unlock and leaf',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = skillTemplateById(rootId)!;
    final leaf = skillTemplateById(leafId)!;
    final links = <String, int>{};
    final added = <String>[];
    var rootXp = 0;
    SkillCatalogSnapshot snapshot() =>
        SkillCatalogSnapshot(activeSlow: true, links: links, actualSkills: [
          if (links.containsKey(rootId))
            CatalogActualSkill(
                tagId: 11, name: root.name, parentName: null, xp: rootXp),
          if (links.containsKey(leafId))
            CatalogActualSkill(
                tagId: 12, name: leaf.name, parentName: root.name, xp: 0),
        ]);
    await tester.pumpWidget(MaterialApp(
        home: SkillCatalogPage(
            load: () async => snapshot(),
            add: (id) async {
              added.add(id);
              final tag = id == rootId ? 11 : 12;
              links[id] = tag;
              return tag;
            })));
    await tester.pumpAndSettle();
    expect(find.text('Каталог навыков (500)'), findsOneWidget);
    expect(find.text('Найдено: 500 из 500'), findsOneWidget);

    final list = find
        .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable))
        .first;
    final search = find.byKey(const ValueKey('skill-catalog-search'));
    Future<void> findSkill(String name) async {
      await tester.scrollUntilVisible(search, -180, scrollable: list);
      await tester.enterText(search, name);
      await tester.pumpAndSettle();
    }

    Future<void> tapVisible(Finder finder) async {
      await tester.scrollUntilVisible(finder, 180, scrollable: list);
      await tester.ensureVisible(finder);
      await tester.tap(finder.hitTestable());
      await tester.pumpAndSettle();
    }

    expect(added, isEmpty);
    await findSkill(root.name);
    await tapVisible(
        find.byKey(const ValueKey('skill-template-add-skill-a01-01')));
    expect(added, [rootId]);
    expect(links.keys, [rootId]);
    await findSkill(leaf.name);
    expect(find.textContaining('Тяговая сила'), findsOneWidget);
    final status =
        find.byKey(const ValueKey('skill-template-status-skill-a01-06'));
    await tester.scrollUntilVisible(status, 180, scrollable: list);
    expect(tester.widget<Text>(status).data, contains(root.name));
    expect(tester.widget<Text>(status).data, contains('0 / 400 XP'));
    expect(find.byKey(const ValueKey('skill-template-add-skill-a01-06')),
        findsNothing);
    rootXp = 400;
    await tester.tap(find.byTooltip('Обновить состояние'));
    await tester.pumpAndSettle();
    await tapVisible(
        find.byKey(const ValueKey('skill-template-add-skill-a01-06')));
    expect(added, [rootId, leafId]);
    expect(links.containsKey(branchId), isFalse);
    expect(snapshot().associated(leafId)?.xp, 0);
    expect(tester.takeException(), isNull);
  });

  const root = SkillTreeNode(
      id: 'tag:1',
      name: 'Реальный корень',
      group: 'Реальная группа',
      parentName: null,
      configured: true,
      xp: 100,
      tier: 'Ученик');
  const first = SkillTreeNode(
      id: 'tag:2',
      name: 'Первая ветвь',
      group: 'Реальная группа',
      parentName: 'Реальный корень',
      configured: true,
      xp: 25,
      tier: 'Базовый');
  const second = SkillTreeNode(
      id: 'tag:3',
      name: 'Вторая ветвь',
      group: 'Реальная группа',
      parentName: 'Реальный корень',
      configured: true,
      xp: 0,
      tier: 'Базовый');
  const orphan = SkillTreeNode(
      id: 'tag:4',
      name: 'Отдельный навык',
      group: 'Реальная группа',
      parentName: 'Отсутствующий корень',
      configured: true,
      xp: 0,
      tier: 'Базовый');

  test('Tree preserves actual edges and shows unavailable parent separately',
      () {
    final rows = buildSkillTreeRows([first, orphan, root, second]);
    expect(rows.map((r) => r.node.id), ['tag:1', 'tag:2', 'tag:3', 'tag:4']);
    expect(rows.first.childCount, 2);
    expect(rows[1].parent?.id, root.id);
    expect(rows[1].lastChild, isFalse);
    expect(rows[2].lastChild, isTrue);
    expect(rows.last.disconnected, isTrue);
    expect(rows.last.parent, isNull);
  });

  testWidgets('Actual tree narrow screen, clear branch and conditions',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
        home: SkillTreePage([root, first, second, orphan], slowRules: true)));
    await tester.pumpAndSettle();
    expect(find.text('Дерево развития'), findsOneWidget);
    expect(find.text('Реальный корень'), findsOneWidget);
    expect(find.text('Ветвей: 2'), findsOneWidget);
    final firstNode = find.byKey(const ValueKey('skill-tree-node-tag:2'));
    expect(find.descendant(of: firstNode, matching: find.byType(CustomPaint)),
        findsWidgets);
    expect(find.text('Специализация: «Реальный корень»'), findsWidgets);
    final missing = find.byKey(const ValueKey('skill-tree-node-tag:4'));
    await tester.scrollUntilVisible(missing, 160);
    expect(find.textContaining('Связь с «Отсутствующий корень» недоступна'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
