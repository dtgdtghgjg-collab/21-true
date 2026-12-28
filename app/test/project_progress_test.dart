import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/project_progress.dart';
import 'package:app21/projects.dart'
    show createProject, ProjectCalendarCard, ProjectsPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late Directory folder;
  final planned = DateTime(2028, 4, 10), deadline = DateTime(2028, 4, 12);
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-project-stage3-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });
  Future<int> task(String name, {int habit = 0}) => db.insert('activities', {
        'title': name,
        'start_day': dayKey(planned),
        'interval_days': 1,
        'habit': habit
      });
  Future<void> mark(int id, DateTime day) =>
      setCompletion(db, id, dayKey(day), true);
  Future<void> undo(int id, DateTime day) =>
      setCompletion(db, id, dayKey(day), false);

  test('Связь выбирает только обычное дело и его дату; перенос, отмена и Флешн',
      () async {
    final boss =
        await createProject(db, 'Экзамен', deadline, ['Лекции', 'Практика']);
    final steps = await projectSteps(db, deadline);
    final first = steps.first['id'] as int, second = steps.last['id'] as int;
    final id = await task('Лекции'), other = await task('Лекции');
    final habit = await task('Привычка', habit: 1);
    final after = deadline.add(const Duration(days: 1));
    expect(await setProjectLink(db, first, habit, planned, planned), isFalse);
    expect(await setProjectLink(db, first, id, after, planned), isFalse);
    expect(await setProjectLink(db, first, id, planned, planned), isTrue);
    expect(await setProjectLink(db, second, id, planned, planned), isFalse);
    expect(await markManualProjectStep(db, first, true, planned), isFalse);
    expect(await markManualProjectStep(db, second, true, planned), isTrue);
    await mark(other, planned); // duplicate titles are not identities
    expect((await projectSteps(db, deadline)).first['done'], 0);
    await mark(id, planned);
    await mark(id, planned); // a repeated tap must not duplicate history
    expect((await projectSteps(db, deadline)).first['done'], 1);
    expect(projectHp(2, 0, false, false), 1);
    expect(await moveCompletion(db, id, dayKey(planned), dayKey(deadline)),
        isTrue);
    expect((await projectSteps(db, deadline)).first['done'], 0);
    expect(await finishProject(db, boss, deadline, 'нет'), isFalse);
    expect(await moveCompletion(db, id, dayKey(deadline), dayKey(planned)),
        isTrue);
    expect(await finishProject(db, boss, after, 'просрочено'), isFalse);
    expect(await finishProject(db, boss, deadline, 'Сдал'), isTrue);
    await undo(id, planned);
    expect(
        await db.query('completion_changes',
            where: 'activity_id=?', whereArgs: [id]),
        hasLength(4));
    expect((await projectSteps(db, after)).map((s) => s['done']), [1, 1]);
    expect(await setProjectLink(db, first, null, planned, deadline), isFalse);
    expect(await markManualProjectStep(db, second, false, deadline), isFalse);
    expect(await finishProject(db, boss, deadline, 'повтор'), isFalse);
    expect(
        (await calendarProjects(db, deadline, after)).single['memory'], 'Сдал');
    expect((await calendarProjectSteps(db, planned, after)).length, 2);
    expect((await db.query('project_step_history')).length, 2);
  });

  test('Ручной этап обратим; старой отметке не придумывается дата', () async {
    await createProject(db, 'План', deadline, ['А', 'Б']);
    final steps = await projectSteps(db, deadline);
    final first = steps.first['id'] as int, second = steps.last['id'] as int;
    await db.update('project_steps', {'done': 1},
        where: 'id=?', whereArgs: [first]);
    expect(await calendarProjects(db, planned, planned), isEmpty);
    expect(await markManualProjectStep(db, second, true, planned), isTrue);
    expect((await calendarProjectSteps(db, planned, planned)).single['title'],
        'Б');
    final id = await task('Дело');
    expect(await setProjectLink(db, second, id, deadline, planned), isTrue);
    expect(await calendarProjectSteps(db, planned, planned), isEmpty);
    expect((await projectSteps(db, planned)).last['done'], 0);
    await mark(id, deadline);
    expect((await projectSteps(db, planned)).last['done'], 0); // not due today
    expect((await projectSteps(db, deadline)).last['done'], 1);
    await undo(id, deadline);
    expect((await projectSteps(db, deadline)).last['done'], 0);
    expect(await setProjectLink(db, second, null, planned, planned), isTrue);
    expect((await projectSteps(db, planned)).last['done'], 1);
    expect(await markManualProjectStep(db, second, false, planned), isTrue);
    expect(await calendarProjects(db, planned, planned), isEmpty);
    expect(
        (await calendarProjects(db, deadline, planned)).single['remaining'], 1);
  });

  testWidgets('Календарная карточка показывает этап и открывает нужный проект',
      (tester) async {
    final now = DateUtils.dateOnly(DateTime.now()),
        due = DateTime(now.year, now.month, now.day + 2);
    await tester.runAsync(() async {
      final id = await createProject(db, 'Курсовая', due, ['Сдать главу']);
      final step = (await db
              .query('project_steps', where: 'project_id=?', whereArgs: [id]))
          .single['id'] as int;
      final task = await db.insert('activities', {
        'title': 'Читать статью',
        'start_day': dayKey(now),
        'interval_days': 1,
        'habit': 0
      });
      await setProjectLink(db, step, task, now, now);
    });
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ProjectCalendarCard(day: now))));
    await tester.pumpAndSettle();
    expect(find.text('Проекты на эту дату'), findsOneWidget);
    expect(find.textContaining('Сдать главу · Читать статью'), findsOneWidget);
    await tester.tap(find.text('Курсовая'));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectsPage), findsOneWidget);
    expect(find.text('Сдать главу'), findsOneWidget);
    expect(find.text('Дело: Читать статью · ${dayKey(now)}'), findsOneWidget);
    await tester.tap(find.byTooltip('Действия с этапом'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Изменить или снять связь'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Снять связь'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Дело: Читать статью'), findsNothing);
  });
}
