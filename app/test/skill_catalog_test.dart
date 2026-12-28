import 'package:app21/skill_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

String _key(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

void main() {
  test(
      'catalog v1 has exactly 500 stable unique templates and 20 taxonomy roots',
      () {
    expect(skillCatalogVersion, 1);
    expect(skillTemplates, hasLength(500));
    expect(skillTemplates.map((s) => s.id).toSet(), hasLength(500));
    expect(skillTemplates.map((s) => _key(s.name)).toSet(), hasLength(500));
    expect(skillTemplates.map((s) => s.category).toSet(), hasLength(20));
    final roots = skillTemplates.where((s) => s.isRoot).toList();
    expect(roots, hasLength(20));
    for (final root in roots) {
      final group = skillTemplates.where((s) => s.rootId == root.id).toList();
      expect(group, hasLength(25));
      expect(group.every((s) => s.category == root.category), isTrue);
      final branches = group.where((s) => s.parentId == root.id).toList();
      expect(branches, hasLength(4));
      final branchIds = branches.map((s) => s.id).toSet();
      expect(group.where((s) => branchIds.contains(s.parentId)), hasLength(20));
      for (final template in group) {
        expect(skillTemplateById(template.id), same(template));
        expect(skillTemplateRootId(template.id), root.id);
        var cursor = template;
        final visited = <String>{cursor.id};
        var depth = 0;
        while (cursor.parentId != null) {
          cursor = skillTemplateById(cursor.parentId!)!;
          expect(visited.add(cursor.id), isTrue);
          depth++;
        }
        expect(cursor.id, root.id);
        expect(depth, inInclusiveRange(0, 2));
      }
    }
    expect(skillTemplateById('unknown-template'), isNull);
    expect(skillTemplateRootId('unknown-template'), isNull);
  });
}
