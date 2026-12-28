import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:app21/backups.dart';
import 'package:app21/category_export.dart';
import 'package:app21/journal.dart';
import 'package:app21/media_assets.dart';
import 'package:app21/real_items.dart';
import 'package:app21/project_progress.dart';
import 'package:app21/projects.dart' show createProject;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> _content(CategoryArchive archive) =>
    jsonDecode(utf8.decode(archive.bytes)) as Map<String, dynamic>;

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  final scrollable = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, 150, scrollable: scrollable);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late Database db;
  final at = DateTime(2028, 6, 12, 14);
  final key = dayKey(at);
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-category-archive-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  test(
      'Выбор категории оставляет остальные данные вне файла; полный restore отвергает архив',
      () async {
    await db.insert('notes', {'day': key, 'body': 'Моя заметка'});
    await db.insert('user_profile', {'id': 1, 'first_name': 'Личное имя'});
    await createActivity(
        db,
        {
          'title': 'Частное задание',
          'habit': 0,
          'start_day': key,
          'interval_days': 1
        },
        at: at);
    final archive =
        await prepareCategoryArchive(db, {ArchiveCategory.notes}, at: at);
    final data = _content(archive);
    expect(data['format'], 'archive/category-export');
    expect(data['categories'], ['notes']);
    expect(data['schemaVersion'], journalSchemaVersion);
    final tables = data['tables'] as Map<String, dynamic>;
    expect(tables['notes'], [
      {'day': key, 'body': 'Моя заметка'}
    ]);
    expect(tables.keys.toSet(), {
      'notes',
      'note_metadata',
      'note_labels',
      'note_attachments',
      'media_assets'
    });
    expect(tables['note_labels'], isEmpty);
    expect(tables['note_attachments'], isEmpty);
    expect(tables['media_assets'], isEmpty);
    expect(utf8.decode(archive.bytes), isNot(contains('Личное имя')));
    expect(utf8.decode(archive.bytes), isNot(contains('Частное задание')));
    expect(archive.counts[ArchiveCategory.notes]!['notes'], 1);
    expect(
        archive.tableRows,
        tables.values
            .fold<int>(0, (total, rows) => total + (rows as List).length));
    expect(archive.referenceRows, 0);
    expect(() => JournalBackup.read(archive.bytes), throwsFormatException);
    expect((await db.query('user_profile')).single['first_name'], 'Личное имя');
    expect((await db.query('notes')).single['body'], 'Моя заметка');
    await expectLater(prepareCategoryArchive(db, {}), throwsFormatException);
  });

  test(
      'Зависимости проекта и напоминаний только справочные; архив дейликов включает v14 историю',
      () async {
    Future<int> task(String title) => createActivity(
        db, {'title': title, 'habit': 0, 'start_day': key, 'interval_days': 1},
        at: at);
    final linked = await task('Связанное дело'),
        target = await task('Цель напоминания');
    await task('Не выбранное частное дело');
    final boss = await createProject(db, 'Цель', at, ['Этап']);
    final step = (await db
            .query('project_steps', where: 'project_id=?', whereArgs: [boss]))
        .single['id'] as int;
    expect(await setProjectLink(db, step, linked, at, at), isTrue);
    await setCompletion(db, linked, key, true);
    await editActivity(db, linked, {'title': 'Новое название'}, at: at);
    await db.insert('reminder_rules', {
      'category': 'daily',
      'entity_id': target,
      'day': key,
      'hour': 9,
      'minute': 0,
      'repeat': 0
    });
    await db.insert('notes', {'day': key, 'body': 'Не выбранная заметка'});
    final archive = await prepareCategoryArchive(
        db, {ArchiveCategory.projects, ArchiveCategory.reminders},
        at: at);
    final data = _content(archive);
    final tables = data['tables'] as Map<String, dynamic>;
    expect(
        tables.keys,
        containsAll([
          'projects',
          'project_steps',
          'project_boss',
          'project_step_links',
          'project_step_history',
          'reminder_rules',
          'reminder_settings'
        ]));
    expect(tables.containsKey('activities'), isFalse);
    expect(tables.containsKey('completions'), isFalse);
    final refs = data['references'] as Map<String, dynamic>;
    expect(refs['linked_activity_names'], [
      {
        'step_id': step,
        'activity_id': linked,
        'day': key,
        'title': 'Связанное дело'
      }
    ]);
    expect(refs['reminder_activity_names'], [
      {
        'category': 'daily',
        'entity_id': target,
        'day': key,
        'title': 'Цель напоминания'
      }
    ]);
    expect(archive.referenceRows, 2);
    final text = utf8.decode(archive.bytes);
    expect(text, isNot(contains('Не выбранное частное дело')));
    expect(text, isNot(contains('Не выбранная заметка')));
    final both = _content(await prepareCategoryArchive(
        db,
        {
          ArchiveCategory.dailies,
          ArchiveCategory.projects,
          ArchiveCategory.reminders
        },
        at: at));
    expect(both['references'], isEmpty);
    expect(
        (both['tables'] as Map<String, dynamic>).keys,
        containsAll([
          'activities',
          'activity_revisions',
          'activity_occurrence_overrides',
          'activity_schedule_changes',
          'pauses',
          'completions',
          'completion_details',
          'completion_changes',
          'completion_change_details'
        ]));
    expect((await db.query('activities')).length, 3);
  });

  test('Календарь и настроение экспортируются только при явном выборе',
      () async {
    await db.insert('notes', {'day': key, 'body': 'Только заметка'});
    await db.insert('calendar_moods',
        {'day': key, 'level': 7, 'custom_text': 'Лично о настроении'});
    await db.insert('calendar_mood_emotions', {'day': key, 'emotion': 'calm'});
    await db.insert('calendar_events', {
      'day': key,
      'kind': 'personal',
      'title': 'Личная встреча',
      'details': 'Детали события'
    });
    final notes =
        await prepareCategoryArchive(db, {ArchiveCategory.notes}, at: at);
    expect(utf8.decode(notes.bytes), isNot(contains('Лично о настроении')));
    expect(utf8.decode(notes.bytes), isNot(contains('Личная встреча')));
    final calendar =
        await prepareCategoryArchive(db, {ArchiveCategory.calendar}, at: at);
    final data = _content(calendar);
    expect((data['tables'] as Map<String, dynamic>).keys.toSet(),
        {'calendar_moods', 'calendar_mood_emotions', 'calendar_events'});
    expect(data['references'], isEmpty);
    expect(calendar.tableRows, 3);
    expect(utf8.decode(calendar.bytes), contains('Лично о настроении'));
    expect(utf8.decode(calendar.bytes), contains('Личная встреча'));
    expect(utf8.decode(calendar.bytes), isNot(contains('Только заметка')));
  });

  test(
      'Реальные вещи: только прикреплённое фото, без текста связанных событий или заметок',
      () async {
    Future<MediaAssetInfo> image(ui.Color color, String label) async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
          const ui.Rect.fromLTWH(0, 0, 2, 3), ui.Paint()..color = color);
      final picture = recorder.endRecording(),
          rendered = await picture.toImage(2, 3);
      try {
        final data =
            (await rendered.toByteData(format: ui.ImageByteFormat.png))!;
        final bytes =
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        return await db.transaction((tx) => saveMediaAssetIn(tx, bytes,
            mime: 'image/png', durationMs: null, label: label, at: at));
      } finally {
        rendered.dispose();
        picture.dispose();
      }
    }

    final photo = await image(const ui.Color(0xff336699), 'Фото блокнота');
    final unrelated =
        await image(const ui.Color(0xff995522), 'Чужое изображение');
    final item = await saveRealItem(db,
        title: 'Блокнот',
        description: 'Моя вещь',
        imageAssetId: photo.id,
        at: at);
    final event = await db.insert('calendar_events', {
      'day': key,
      'kind': 'personal',
      'title': 'Личное название события',
      'details': 'Личные детали события'
    });
    await db.insert('notes', {'day': key, 'body': 'Частная заметка'});
    await saveRealItemUse(db,
        itemId: item,
        startDay: key,
        endDay: key,
        eventId: event,
        details: 'Запись использования',
        noteDays: {key},
        at: at);
    final archive =
        await prepareCategoryArchive(db, {ArchiveCategory.realThings}, at: at);
    final data = _content(archive);
    final tables = data['tables'] as Map<String, dynamic>;
    expect(tables.keys.toSet(), {
      'real_items',
      'real_item_uses',
      'real_item_use_note_links',
      'media_assets'
    });
    expect((tables['media_assets'] as List).single['id'], photo.id);
    expect((tables['real_item_uses'] as List).single['event_id'], event);
    expect(
        (tables['real_item_use_note_links'] as List).single['note_day'], key);
    expect((tables['media_assets'] as List).single['data_base64'], isNotEmpty);
    expect(archive.counts[ArchiveCategory.realThings]!['media_assets'], 1);
    expect(archive.tableRows, 4);
    expect(data['references'], isEmpty);
    final text = utf8.decode(archive.bytes);
    expect(text, isNot(contains(unrelated.id)));
    expect(text, isNot(contains('Чужое изображение')));
    expect(text, isNot(contains('Личное название события')));
    expect(text, isNot(contains('Личные детали события')));
    expect(text, isNot(contains('Частная заметка')));
    final both = _content(await prepareCategoryArchive(
        db, {ArchiveCategory.realThings, ArchiveCategory.calendar},
        at: at));
    expect((both['tables']['calendar_events'] as List).single['id'], event);
    expect(jsonEncode(both), isNot(contains('Частная заметка')));
    final withNotes = _content(await prepareCategoryArchive(
        db, {ArchiveCategory.realThings, ArchiveCategory.notes},
        at: at));
    expect((withNotes['tables']['notes'] as List).single['body'],
        'Частная заметка');
    final calendarOnly = _content(
        await prepareCategoryArchive(db, {ArchiveCategory.calendar}, at: at));
    expect((calendarOnly['tables'] as Map).containsKey('real_items'), isFalse);
    expect(
        (calendarOnly['tables'] as Map).containsKey('media_assets'), isFalse);
  });

  testWidgets(
      'Пользователь выбирает категории и получает ровно просмотренный архив',
      (tester) async {
    await tester.runAsync(() =>
        db.insert('notes', {'day': key, 'body': 'Версия при предпросмотре'}));
    CategoryArchive? saved;
    await tester.pumpWidget(MaterialApp(
        home: CategoryExportPage(
            openArchiveDatabase: () async => db,
            saveArchive: (archive) async {
              saved = archive;
              return true;
            })));
    await tester.pumpAndSettle();
    final preview = find.text('Проверить состав');
    await _tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Заметки'));
    await _tapVisible(tester, preview);
    expect(find.text('Состав архива'), findsOneWidget);
    final expectedRows = await tester.runAsync(() async {
      final hasMetadata = (await db.query('sqlite_master',
              where: "type='table' AND name='note_metadata'"))
          .isNotEmpty;
      return 1 + (hasMetadata ? (await db.query('note_metadata')).length : 0);
    });
    expect(find.text('Строк данных: ${expectedRows!} · Справочных строк: 0'),
        findsOneWidget);
    expect(saved, isNull);
    await tester.runAsync(() => db.update(
        'notes', {'body': 'Последующая правка'},
        where: 'day=?', whereArgs: [key]));
    await _tapVisible(tester, find.text('Выбрать место и сохранить'));
    expect(saved, isNotNull);
    expect((_content(saved!)['tables'] as Map<String, dynamic>)['notes'], [
      {'day': key, 'body': 'Версия при предпросмотре'}
    ]);
    expect((await tester.runAsync(() => db.query('notes')))!.single['body'],
        'Последующая правка');
    await tester.pumpWidget(const SizedBox());
  });
}
