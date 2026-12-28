import 'dart:io';

import 'package:app21/calendar_data.dart';
import 'package:app21/chronicle_history.dart';
import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> _db() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final dir = await Directory.systemTemp.createTemp('app21-chronicle-');
  await databaseFactory.setDatabasesPath(dir.path);
  final db = await openJournal();
  addTearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  return db;
}

void main() {
  test(
      'Хроника использует даты фактов, снимки, выбранные эмоции и подтверждённые события',
      () async {
    final db = await _db();
    final at = DateTime(2027, 1, 7, 12);
    const day = '2001-01-02';
    final date = DateTime.parse(day);
    await db.insert('notes', {'day': day, 'body': 'Давняя запись'});
    final id = await createActivity(
        db,
        {
          'title': 'Ёлка',
          'habit': 1,
          'start_day': day,
          'interval_days': 1,
          'rank': 'F',
          'reward': 1,
        },
        at: date);
    await setCompletion(db, id, day, true, eventMinute: 615);
    // The captured historical title, not a later mutable label.
    await db.update('activities', {'title': 'Новое имя'},
        where: 'id=?', whereArgs: [id]);
    await saveCalendarMood(db, date, null, ['joy', 'calm'], 'Свой вариант',
        at: at);
    await saveCalendarEvent(db,
        day: date,
        kind: 'birthday',
        title: 'Старый праздник',
        minute: 15,
        at: at);
    await saveCalendarEvent(db,
        day: DateTime(2050, 1, 1),
        kind: 'personal',
        title: 'Будущий план',
        at: at);
    await db.insert(
        'measures', {'kind': 'water', 'day': day, 'amount': 200, 'goal': 500});
    final workout = await db.insert('workout_entries', {
      'day': day,
      'exercise': 'Жим',
      'sets': 2,
      'reps': 4,
      'weight_kg': 20.0,
    });
    await db.insert('workout_fields',
        {'entry_id': workout, 'name': 'Темп', 'value': 'Медленный'});
    await db.insert('focus', {
      'day': day,
      'task': 'Законченный',
      'started': at.millisecondsSinceEpoch - 1500000,
      'ends': at.millisecondsSinceEpoch,
      'active': 0
    });
    await db.insert('focus', {
      'day': day,
      'task': 'Ещё идёт',
      'started': at.millisecondsSinceEpoch,
      'ends': at.millisecondsSinceEpoch + 1500000,
      'active': 1
    });
    await db.insert('projects', {
      'title': 'Проект',
      'deadline': day,
      'won_on': day,
      'memory': 'Победа'
    });
    await db.insert('purchases', {'item': 'bookmark', 'day': day, 'price': 3});

    final result = await readHistoryPageIn(
        db, HistoryFilter(fromDay: day, throughDay: day),
        at: at);
    final rows = result.entries;
    expect(rows.where((r) => r.kind == HistoryKind.note).single.recordedAt,
        isNull);
    final check = rows.where((r) => r.kind == HistoryKind.habit).single;
    expect(check.title, 'Ёлка');
    expect(check.eventMinute, 615);
    expect(check.recordedAt, isNotNull);
    final mood = rows.where((r) => r.kind == HistoryKind.mood).single;
    expect(mood.details, contains('Радость'));
    expect(mood.details, contains('Спокойствие'));
    expect(mood.details, contains('Свой вариант'));
    expect(mood.details, isNot(contains('Оценка')));
    final event = rows.where((r) => r.kind == HistoryKind.event).single;
    expect(event.title, 'Старый праздник');
    expect(event.eventMinute, 15);
    expect(event.details, contains('День рождения'));
    expect(rows.where((r) => r.kind == HistoryKind.measure).single.details,
        contains('200 из 500 мл'));
    expect(rows.where((r) => r.kind == HistoryKind.workout).single.details,
        contains('Темп: Медленный'));
    expect(rows.where((r) => r.kind == HistoryKind.focus).single.title,
        'Законченный');
    expect(rows.where((r) => r.kind == HistoryKind.victory).single.title,
        'Проект');
    final receipt = rows.where((r) => r.kind == HistoryKind.purchase).single;
    expect(receipt.title, 'Янтарная закладка');
    expect(receipt.amount, -3);
    expect(receipt.recordedAt, isNull);
    final future = await readHistoryPageIn(
        db, HistoryFilter(fromDay: '2050-01-01', throughDay: '2050-01-01'),
        at: at);
    expect(future.entries.single.title, 'Будущий план');
    expect(await db.query('reward_ledger'), isEmpty);
  });

  test('Поиск кириллицы проходит дальние страницы, курсор не теряет совпадения',
      () async {
    final db = await _db(), at = DateTime(2026, 12, 28, 12);
    final stamp = at.millisecondsSinceEpoch;
    final batch = db.batch();
    for (var index = 0; index < 4; index++) {
      batch.insert('calendar_events', {
        'day': '1999-12-31',
        'kind': 'personal',
        'title': 'ЁЖИК $index',
        'details': 'Старая запись',
        'created_at': stamp,
      });
    }
    for (var index = 0; index < 80; index++) {
      batch.insert('calendar_events', {
        'day': '2020-01-01',
        'kind': 'personal',
        'title': 'Другой $index',
        'created_at': stamp,
      });
    }
    batch.insert('notes', {'day': '1999-12-31', 'body': 'Ёжик в заметке'});
    await batch.commit(noResult: true);
    final filter = HistoryFilter(
        categories: {HistoryKind.event},
        query: 'ежик',
        throughDay: '2020-01-01');
    final first = await readHistoryPageIn(db, filter, limit: 2, at: at);
    expect(first.entries.length, 2);
    expect(first.hasMore, isTrue);
    final second = await readHistoryPageIn(db, filter,
        cursor: first.nextCursor, limit: 2, at: at);
    expect(second.entries.length, 2);
    expect(second.hasMore, isFalse);
    final all = [...first.entries, ...second.entries];
    expect(all.map((r) => r.key).toSet().length, 4);
    expect(all.every((r) => r.day == '1999-12-31'), isTrue);
    final filtered = await readHistoryPageIn(
        db, HistoryFilter(categories: {HistoryKind.note}, query: 'ЁЖИК'),
        at: at);
    expect(filtered.entries.single.details, 'Ёжик в заметке');
  });

  test(
      'Подписанные начисления и отмены читаются из журнала, фильтр цикла сохраняется',
      () async {
    final db = await _db();
    final now = DateTime.now(), day = dayKey(now);
    final cycle =
        (await db.query('character_cycles', where: "status='pending'"))
            .single['id'] as int;
    await db.update(
        'character_cycles',
        {
          'status': 'active',
          'started_at':
              DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'start_day': day,
        },
        where: 'id=?',
        whereArgs: [cycle]);
    await db.insert('cycle_cutoffs', {'cycle_id': cycle, 'start_minute': 0});
    final id = await createActivity(
        db,
        {
          'title': 'Чтение',
          'habit': 0,
          'start_day': day,
          'interval_days': 1,
          'rank': 'F',
          'reward': 5,
          'reward_mode': 'rank',
        },
        at: now);
    await setCompletion(db, id, day, true, eventMinute: 600);
    await setCompletion(db, id, day, false);
    final before = await db.query('reward_ledger', orderBy: 'id');
    final result = await readHistoryPageIn(
        db,
        HistoryFilter(
            cycleId: cycle,
            fromDay: day,
            throughDay: day,
            categories: ledgerHistoryKinds));
    expect(
        result.entries.every((e) => e.cycleId == cycle && e.isLedger), isTrue);
    final xp = result.entries
        .where((e) => e.asset == 'xp')
        .map((e) => e.amount)
        .toList()
      ..sort((a, b) => a!.compareTo(b!));
    final p = result.entries
        .where((e) => e.asset == 'peseta')
        .map((e) => e.amount)
        .toList()
      ..sort((a, b) => a!.compareTo(b!));
    expect(xp, [-5, 5]);
    expect(p, [-25, 25]);
    final correction = await readHistoryPageIn(
        db,
        HistoryFilter(
            categories: {HistoryKind.correction},
            cycleId: cycle,
            query: 'чтение'));
    expect(correction.entries.single.details, contains('Отметка отменена'));
    expect(correction.entries.single.recordedAt, isNotNull);
    final factual = await readHistoryPageIn(
        db,
        HistoryFilter(
            categories: {HistoryKind.daily}, fromDay: day, throughDay: day));
    expect(factual.entries, isEmpty);
    expect(await db.query('reward_ledger', orderBy: 'id'), before);
  });
}
