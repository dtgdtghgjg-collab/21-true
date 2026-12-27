import 'package:sqflite/sqflite.dart';

import 'journal.dart';

// Parents precede their children for restoration with foreign keys enabled.
const _tables = [
  'notes',
  'activities',
  'completions',
  'pauses',
  'measures',
  'focus',
  'profile_entries',
  'projects',
  'project_steps',
  'workout_entries',
  'project_boss'
];
const backupIntervals = [1, 3, 7];

Future<Database> _openBackups() async {
  final journal = await openJournal();
  return openDatabase('app21-backups.db', version: 1, onConfigure: (db) async {
    await db.execute('PRAGMA foreign_keys = ON');
    await db.execute('ATTACH DATABASE ? AS journal', [journal.path]);
  }, onCreate: (db, _) async {
    await db.execute('CREATE TABLE settings(days INTEGER NOT NULL)');
    await db.insert('settings', {'days': 1});
    await db.execute('CREATE TABLE copies(slot INTEGER PRIMARY KEY, '
        'created INTEGER NOT NULL, version INTEGER NOT NULL)');
  });
}

Future<({int days, List<DateTime> copies})> backupSettings() async {
  final db = await _openBackups();
  return db.transaction((tx) async {
    final days = (await tx.query('settings')).single['days'] as int;
    final copies = await tx.query('copies', orderBy: 'created DESC');
    return (
      days: days,
      copies: [
        for (final row in copies)
          DateTime.fromMillisecondsSinceEpoch(row['created'] as int)
      ]
    );
  });
}

Future<void> setBackupInterval(int days) async {
  if (!backupIntervals.contains(days)) throw ArgumentError.value(days);
  await (await _openBackups()).update('settings', {'days': days});
}

Future<void> backupIfDue({DateTime? at}) async {
  final db = await _openBackups();
  await db.transaction((tx) async {
    final now = (at ?? DateTime.now()).millisecondsSinceEpoch;
    final days = (await tx.query('settings')).single['days'] as int;
    final last = (await tx.query('copies', orderBy: 'created DESC', limit: 1))
        .firstOrNull;
    if (last != null &&
        now - (last['created'] as int) < Duration(days: days).inMilliseconds) {
      return;
    }
    final hasEntries = _tables.map((t) => 'EXISTS(SELECT 1 FROM journal.$t)');
    if (Sqflite.firstIntValue(
            await tx.rawQuery('SELECT ${hasEntries.join(' OR ')}')) ==
        0) {
      return;
    }
    final slot = last == null ? 0 : 1 - (last['slot'] as int);
    for (final table in _tables) {
      await tx.execute('DROP TABLE IF EXISTS main.${table}_$slot');
      await tx.execute(
          'CREATE TABLE main.${table}_$slot AS SELECT * FROM journal.$table');
    }
    final version =
        Sqflite.firstIntValue(await tx.rawQuery('PRAGMA journal.user_version'));
    await tx.insert(
        'copies', {'slot': slot, 'created': now, 'version': version},
        conflictAlgorithm: ConflictAlgorithm.replace);
  });
}

Future<void> restoreBackup(DateTime created) async {
  final db = await _openBackups();
  await db.transaction((tx) async {
    final rows = await tx.query('copies',
        where: 'created = ?', whereArgs: [created.millisecondsSinceEpoch]);
    final version =
        Sqflite.firstIntValue(await tx.rawQuery('PRAGMA journal.user_version'));
    final source = rows.singleOrNull?['version'];
    if (source is! int || source < 3 || source > 7 || version != 7) {
      throw StateError('Копия недоступна для текущей версии журнала.');
    }
    final slot = rows.single['slot'];
    if (slot != 0 && slot != 1) throw StateError('Повреждён номер копии.');
    for (final table in _tables.reversed) {
      await tx.execute('DELETE FROM journal.$table');
    }
    for (final table in _tables) {
      if (source < 4 && table == 'profile_entries') continue;
      if (source < 6 && table == 'workout_entries') continue;
      if (source < 7 && table == 'project_boss') continue;
      if (source < 5 && (table == 'projects' || table == 'project_steps')) {
        continue;
      }
      await tx.execute(
          'INSERT INTO journal.$table SELECT * FROM main.${table}_$slot');
    }
  });
}
