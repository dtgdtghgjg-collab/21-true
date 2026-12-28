import 'dart:io';

import 'package:app21/activities.dart';
import 'package:app21/activity_progress.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Finder editorField(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label);

Future<void> chooseAction(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Действия с заданием'));
  await tester.pumpAndSettle();
  final action = find.text(label).hitTestable();
  expect(action, findsOneWidget);
  await tester.tap(action);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Правка, архив и восстановление не переписывают завершённые дела',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = Directory.systemTemp.createTempSync('app21-revision-ui-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = (await tester.runAsync(openJournal))!;
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final id = await createActivity(
        db,
        {
          'title': 'Старое задание',
          'habit': 0,
          'start_day': dayKey(yesterday),
          'interval_days': 1,
          'reward': 4,
          'rank': 'E',
          'traits': 'Память',
          'skills': 'Чтение',
        },
        at: now);
    await setCompletion(db, id, dayKey(yesterday), true);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: Activities(day: today)))));
    await tester.pumpAndSettle();

    await chooseAction(tester, 'Редактировать');
    expect(find.text('Изменения действуют с сегодняшнего дня'), findsOneWidget);
    final title = editorField('Название');
    expect(tester.widget<TextField>(title).controller!.text, 'Старое задание');
    await tester.enterText(title, 'Новое задание');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Сохранить');
    final list = find
        .descendant(
            of: find.byType(ListView), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(save, 180, scrollable: list);
    await tester.pumpAndSettle();
    await tester.tap(save.hitTestable());
    await tester.pumpAndSettle();
    final current = (await activityDefinitions(db, today))
        .where((row) => row['id'] == id)
        .single;
    expect(current['title'], 'Новое задание');
    expect(current['reward'], 4);
    expect(current['rank'], 'E');
    expect(current['traits'], 'Память');
    final old = await readProgress(yesterday);
    expect(old.xp, 4);
    expect(old.pesetaHistory.single.title, 'Старое задание');
    expect(find.textContaining('Новое задание'), findsOneWidget);

    await chooseAction(tester, 'В архив');
    await tester.tap(find.widgetWithText(FilledButton, 'В архив'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Новое задание'), findsNothing);
    expect((await readProgress(yesterday)).xp, 4);
    final past =
        (await db.rawQuery(activitiesForDay, [dayKey(yesterday)])).single;
    expect(past['title'], 'Старое задание');
    expect(past['done'], 1);
    await tester.tap(find.widgetWithText(ActionChip, 'Все задания'));
    await tester.pumpAndSettle();
    expect(find.textContaining('В архиве'), findsOneWidget);
    await tester.tap(find.text('Новое задание').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Вернуть из архива?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Вернуть'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Новое задание'), findsOneWidget);
    expect((await db.query('completion_details')).single['title'],
        'Старое задание');
    expect((await readProgress(yesterday)).xp, 4);
    await tester.pumpWidget(const SizedBox());
  });
}
