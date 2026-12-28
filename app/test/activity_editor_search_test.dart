import 'dart:io';

import 'package:app21/activity_editor.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label);

Future<void> reveal(WidgetTester tester, Finder target, double delta) async {
  final list = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, delta, scrollable: list);
  await tester.pumpAndSettle();
}

void main() {
  test(
      'Каталоги содержат 2000 уникальных шаблонов и 500 значков, сохраняют оригиналы',
      () {
    const originalIcons =
        '✓ ⭐ 📘 📚 📝 ✏️ 🎨 🖌️ 🎹 🎸 📷 🎧 🧩 🎲 🎯 🏆 🌱 🌿 🌳 🌻 ☀️ 🌙 💧 🥗 🍎 🥕 🍲 ☕ 🏃 🚶 🚴 🏊 🧘 💪 🧹 🏡 🧺 🔧 🔬 💻 🧠 📅 ⏱️ 💬 ❤️ 🐈 🐕 🗺️ 🪴';
    String key(String value) => value
        .trim()
        .toLowerCase()
        .replaceAll('ё', 'е')
        .replaceAll(RegExp(r'\s+'), ' ');
    String iconKey(String value) =>
        value.trim().replaceAll('\uFE0E', '').replaceAll('\uFE0F', '');
    final original = baseTemplates.values.expand((group) => group).toSet();
    expect(original, hasLength(48));
    final names = templates.values.expand((group) => group).toList();
    expect(names, hasLength(2000));
    expect(names.map(key).toSet(), hasLength(2000));
    expect(names.toSet(), containsAll(original));
    final icons = activityIcons.values.expand((group) => group.keys).toList();
    expect(baseActivityIcons.values.expand((group) => group.keys).toSet(),
        originalIcons.split(' ').toSet());
    expect(icons, hasLength(500));
    expect(icons.map(iconKey).toSet(), hasLength(500));
    expect(icons.toSet(), containsAll(originalIcons.split(' ')));

    final picked = <String>{};
    for (var day = 1; day <= 31; day++) {
      final date = DateTime(2027, 1, day);
      final choices = offers(date);
      expect(choices.toSet(), hasLength(3));
      expect(offers(DateTime(2027, 1, day, 20)), choices);
      expect(choices.every(names.contains), isTrue);
      picked.addAll(choices);
    }
    expect(picked.any((name) => !original.contains(name)), isTrue);
  });

  test('Уже выбранное предложение не подменяется при расширении каталога',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-catalog-offer-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    final date = DateTime(2027, 1, 3), day = dayKey(date);
    const original = 'Прочитать главу';
    final id = await db.insert('activities', {
      'title': original,
      'habit': 0,
      'start_day': day,
      'interval_days': 1,
      'offer_day': day,
    });
    await setCompletion(db, id, day, true);
    for (final choice in offers(date)) {
      await db.insert(
          'activities',
          {
            'title': choice,
            'habit': 0,
            'start_day': day,
            'interval_days': 1,
            'offer_day': day,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    final saved = (await db.rawQuery(activitiesForDay, [day])).single;
    expect(saved['id'], id);
    expect(saved['title'], original);
    expect(saved['done'], 1);
    expect((await db.query('completion_details')).single['title'], original);
  });

  testWidgets('Поиск шаблонов и значков сохраняет категории и свой ввод',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-editor-search-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = (await tester.runAsync(openJournal))!;
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });

    Map<String, Object?>? result;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    child: const Text('Открыть редактор'),
                    onPressed: () async {
                      result = await Navigator.push<Map<String, Object?>>(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  ActivityEditor(DateTime(2027, 1, 1), false)));
                    })))));
    await tester.tap(find.text('Открыть редактор'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Выбрать из шаблонов'));
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 2000'), findsOneWidget);
    expect(find.byType(ListTile).evaluate().length, lessThan(100));
    final category = find.byType(DropdownButton<String>);
    await tester.tap(category);
    await tester.pumpAndSettle();
    final study = find.text('Учёба').hitTestable();
    expect(study, findsOneWidget);
    await tester.tap(study);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<String>>(category).value, 'Учёба');
    await tester.enterText(field('Найти шаблон'), 'УЧЕБА');
    await tester.pumpAndSettle();
    expect(find.text('Прочитать главу'), findsOneWidget);
    await tester.enterText(field('Найти шаблон'), 'неизвестный запрос xyz123');
    await tester.pumpAndSettle();
    expect(find.text('Шаблоны не найдены'), findsOneWidget);
    await tester.enterText(field('Найти шаблон'), 'карточки');
    await tester.pumpAndSettle();
    expect(find.text('Прочитать главу'), findsNothing);
    final template = find.widgetWithText(ListTile, 'Повторить карточки');
    await reveal(tester, template, 150);
    expect(find.descendant(of: template, matching: find.text('Учёба')),
        findsOneWidget);
    await tester.tap(template.hitTestable());
    await tester.pumpAndSettle();
    await reveal(tester, field('Название'), 150);
    expect(tester.widget<TextField>(field('Название')).controller!.text,
        'Повторить карточки');

    final iconsTile = find.text('Выбрать значок');
    await reveal(tester, iconsTile, 150);
    await tester.tap(iconsTile);
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 500'), findsOneWidget);
    expect(find.byType(ListTile).evaluate().length, lessThan(100));
    final search = field('Найти значок');
    await tester.enterText(search, 'книг');
    await tester.pumpAndSettle();
    expect(find.text('Учёба и работа'), findsWidgets);
    expect(find.text('🎸'), findsNothing);
    final book = find.text('📘');
    await reveal(tester, book, 150);
    await tester.tap(book.hitTestable());
    await tester.pumpAndSettle();

    final customIcon = field('Значок или эмодзи');
    await reveal(tester, customIcon, -150);
    expect(tester.widget<TextField>(customIcon).controller!.text, '📘');
    await tester.enterText(customIcon, '🍄');
    await reveal(tester, field('Название'), -150);
    await tester.enterText(field('Название'), 'Своё задание');
    final interval = field('Интервал в днях');
    await reveal(tester, interval, 200);
    await tester.enterText(interval, '7');
    final limit = field('Время на задание, мин (по желанию)');
    await reveal(tester, limit, 150);
    await tester.enterText(limit, '37');
    // Dismiss the text editor before scrolling, so it cannot request that
    // its caret be revealed again and virtualize the save button.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Создать');
    await reveal(tester, save, 180);
    expect(save.hitTestable(), findsOneWidget);
    await tester.tap(save.hitTestable());
    await tester.pumpAndSettle();
    expect(result?['title'], 'Своё задание');
    expect(result?['symbol'], '🍄');
    expect(result?['rank'], 'F');
    expect(result?['reward'], 1);
    expect(result?['interval_days'], 7);
    expect(result?['minutes'], 37);
  });
}
