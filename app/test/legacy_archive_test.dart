import 'dart:convert';
import 'dart:io';

import 'package:app21/journal.dart';
import 'package:app21/legacy_archive.dart';
import 'package:app21/legacy_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('Архив фиксирует V1 прогресс в одной транзакции и точное время среза',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('app21-legacy-archive-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = await openJournal();
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    const days = ['2027-01-04', '2027-01-05', '2027-01-06'];
    final cutoff = DateTime(2027, 1, 6, 12);
    await db.insert('profile_entries', {
      'kind': 'trait',
      'name': 'Память',
      'group_name': 'Интеллект',
      'baseline': 60
    });
    await db.insert('profile_entries', {
      'kind': 'skill',
      'name': 'Чтение',
      'group_name': 'Учёба',
      'baseline': 0
    });
    final id = await db.insert('activities', {
      'title': 'Чтение',
      'habit': 0,
      'start_day': days.first,
      'interval_days': 1,
      'rank': 'A',
      'reward': 21,
      'traits': 'Память',
      'skills': 'Чтение',
    });
    for (final day in days) {
      await setCompletion(db, id, day, true);
    }
    await db.insert('measures',
        {'kind': 'steps', 'day': days.first, 'amount': 5000, 'goal': 5000});
    await db.insert('focus', {
      'task': 'Книга',
      'started':
          cutoff.subtract(const Duration(minutes: 2)).millisecondsSinceEpoch,
      'ends':
          cutoff.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
      'day': days.last,
      'active': 0,
    });
    await db.insert('focus', {
      'task': 'Ещё глава',
      'started':
          cutoff.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
      'ends': cutoff.add(const Duration(minutes: 1)).millisecondsSinceEpoch,
      'day': days.last,
      'active': 1,
    });
    await db.insert(
        'purchases', {'item': 'bookmark', 'day': days.last, 'price': 3});
    await db.insert('room', {'slot': 1, 'item': 'bookmark'});

    final snapshot = await db.transaction((tx) async {
      final progress =
          await readLegacyProgressIn(tx, cutoff, cutoffNow: cutoff);
      expect(progress.xp, 68);
      expect(progress.level, 4);
      expect(progress.levelXp, 5);
      expect(progress.crystals, 4);
      expect(progress.sessions, 1);
      final later = await readLegacyProgressIn(tx, cutoff,
          cutoffNow: cutoff.add(const Duration(minutes: 2)));
      expect(later.sessions, 2);
      expect(later.xp, 69);
      return buildLegacyArchiveSnapshot(tx, cycleId: 1, closedAt: cutoff);
    });
    expect(snapshot['format'], '21-character-archive');
    expect(snapshot['ruleVersion'], 1);
    expect(snapshot['closedDay'], days.last);
    expect(snapshot['startedAt'], isNull);
    expect(snapshot['xp'], 68);
    expect(snapshot['level'], 4);
    expect(snapshot['rank'], 'F');
    expect(snapshot['levelXp'], 5);
    expect(snapshot['xpForNextLevel'], 21);
    expect(snapshot['pesetasEarned'], 3);
    expect(snapshot['pesetasSpent'], 3);
    expect(snapshot['pesetasSpendable'], 0);
    expect(snapshot['isotretEarned'], 4);
    expect(snapshot['streak'], 3);
    expect(snapshot['xpByDay'], {days[0]: 22, days[1]: 22, days[2]: 24});
    final trait = (snapshot['traits'] as List).single as Map;
    expect(trait['baseline'], 60);
    expect(trait['trainingXp'], 63);
    expect(trait['displayedValue'], 63);
    final skill = (snapshot['skills'] as List).single as Map;
    expect(skill['xp'], 63);
    expect(skill['tier'], 'Мастер');
    final itemKeys = (snapshot['inventory'] as List).map((r) => r['itemKey']);
    expect(
        itemKeys,
        containsAll([
          'Первое выполненное дело',
          'Первая цель по шагам',
          'Первая фокус-сессия',
          'winter2026/3',
          'bookmark'
        ]));
    expect((snapshot['room'] as List).single['name'], 'Янтарная закладка');
    expect((snapshot['purchases'] as List).single['price'], 3);
    final encoded = jsonEncode(snapshot);
    expect(jsonDecode(encoded)['xp'], 68);

    await db.update('profile_entries', {'baseline': 0},
        where: 'kind=?', whereArgs: ['trait']);
    await db.delete('room');
    expect((snapshot['traits'] as List).single['displayedValue'], 63);
    expect((snapshot['room'] as List).single['itemKey'], 'bookmark');
  });
}
