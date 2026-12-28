import 'dart:math';

import 'package:sqflite/sqflite.dart';

class DailyEventDefinition {
  const DailyEventDefinition(this.title, this.description);
  final String title, description;
}

// Only the four explicitly approved local suggestions.
const dailyEventDefinitions = <String, DailyEventDefinition>{
  'quiet_pause':
      DailyEventDefinition('Тихая пауза', '10 минут отдыха без экрана.'),
  'letter_to_self':
      DailyEventDefinition('Письмо себе', 'Короткая запись о сегодняшнем дне.'),
  'small_discovery': DailyEventDefinition(
      'Маленькое открытие', 'Отметить одну новую замеченную вещь.'),
  'random_challenge': DailyEventDefinition(
      'Случайный вызов', 'Выбрать одно небольшое полезное дело.'),
};

enum DailyEventStatus {
  disabled('disabled'),
  notOffered('not_offered'),
  offered('offered'),
  accepted('accepted'),
  skipped('skipped');

  const DailyEventStatus(this.storage);
  final String storage;

  static DailyEventStatus fromStorage(String value) =>
      values.firstWhere((status) => status.storage == value);
}

enum DailyEventDecision {
  accept('accepted'),
  skip('skipped');

  const DailyEventDecision(this.storage);
  final String storage;
}

class DailyEventRoll {
  const DailyEventRoll(
      this.day, this.eventKey, this.status, this.rolledAt, this.decidedAt);
  final String day;
  final String? eventKey;
  final DailyEventStatus status;
  final int rolledAt;
  final int? decidedAt;

  DailyEventDefinition? get definition => dailyEventDefinitions[eventKey];

  factory DailyEventRoll.fromRow(Map<String, Object?> row) => DailyEventRoll(
        row['day'] as String,
        row['event_key'] as String?,
        DailyEventStatus.fromStorage(row['status'] as String),
        row['rolled_at'] as int,
        row['decided_at'] as int?,
      );
}

class DailyEventState {
  const DailyEventState(this.day, this.enabled, this.roll);
  final String day;
  final bool enabled;

  // Null only when today's preserved local guard says an older restore erased
  // the original roll. Never invent another roll or offer in that case.
  final DailyEventRoll? roll;
}

String _civilDay(DateTime at) =>
    at.toLocal().toIso8601String().split('T').first;

Future<bool> readDailyEventsEnabled(DatabaseExecutor db) async {
  final rows = await db.query('daily_event_settings',
      columns: ['enabled'], where: 'id=1', limit: 1);
  return rows.isEmpty || rows.single['enabled'] == 1;
}

Future<DailyEventRoll?> _readRoll(DatabaseExecutor db, String day) async {
  final rows = await db.query('daily_event_rolls',
      where: 'day=?', whereArgs: [day], limit: 1);
  return rows.isEmpty ? null : DailyEventRoll.fromRow(rows.single);
}

Future<bool> _guardExists(DatabaseExecutor db, String day) async =>
    (await db.query('daily_event_open_guard',
            columns: ['day'], where: 'day=?', whereArgs: [day], limit: 1))
        .isNotEmpty;

Future<void> _markOpened(DatabaseExecutor db, String day, int stamp) async {
  await db.insert('daily_event_open_guard', {'day': day, 'opened_at': stamp},
      conflictAlgorithm: ConflictAlgorithm.ignore);
}

Future<DailyEventRoll> _writeRoll(DatabaseExecutor db, String day,
    String? eventKey, DailyEventStatus status, int stamp) async {
  await db.insert('daily_event_rolls', {
    'day': day,
    'event_key': eventKey,
    'status': status.storage,
    'rolled_at': stamp,
    'decided_at': null,
  });
  return DailyEventRoll(day, eventKey, status, stamp, null);
}

/// First actual foreground opening of the local civil day. The optional time
/// and random source are deterministic test hooks; production never supplies
/// a selected calendar/diary date. No loop over missed days or cycle IDs.
Future<DailyEventState> ensureDailyEvent(Database db,
    {DateTime? at, int Function(int upperExclusive)? nextInt}) {
  final opened = at ?? DateTime.now();
  final day = _civilDay(opened), stamp = opened.millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final enabled = await readDailyEventsEnabled(tx);
    final existing = await _readRoll(tx, day);
    if (existing != null) {
      // A restored roll is authoritative; record this device's actual opening.
      await _markOpened(tx, day, stamp);
      return DailyEventState(day, enabled, existing);
    }
    if (await _guardExists(tx, day)) {
      return DailyEventState(day, enabled, null);
    }
    // Guard + decision are atomic. Concurrent app/hub openings cannot reroll.
    await _markOpened(tx, day, stamp);
    if (!enabled) {
      return DailyEventState(day, false,
          await _writeRoll(tx, day, null, DailyEventStatus.disabled, stamp));
    }
    final draw = nextInt ?? Random().nextInt;
    int checkedDraw(int upper) {
      final result = draw(upper);
      if (result < 0 || result >= upper) {
        throw RangeError.range(result, 0, upper - 1, 'random draw');
      }
      return result;
    }

    if (checkedDraw(10) != 0) {
      return DailyEventState(day, true,
          await _writeRoll(tx, day, null, DailyEventStatus.notOffered, stamp));
    }
    final keys = dailyEventDefinitions.keys.toList(growable: false);
    final eventKey = keys[checkedDraw(keys.length)];
    return DailyEventState(day, true,
        await _writeRoll(tx, day, eventKey, DailyEventStatus.offered, stamp));
  });
}

/// Opting out hides, but never rewrites, an existing roll. If today has never
/// opened while disabled, remember the disabled day before enabling so
/// toggles cannot create a fresh chance. A restore guard remains authoritative.
Future<void> setDailyEventsEnabled(Database db, bool enabled, {DateTime? at}) {
  final opened = at ?? DateTime.now();
  final day = _civilDay(opened), stamp = opened.millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final wasEnabled = await readDailyEventsEnabled(tx);
    if (!wasEnabled || !enabled) {
      final existing = await _readRoll(tx, day);
      if (existing != null) {
        await _markOpened(tx, day, stamp);
      } else if (!await _guardExists(tx, day)) {
        await _markOpened(tx, day, stamp);
        await _writeRoll(tx, day, null, DailyEventStatus.disabled, stamp);
      }
    }
    await tx.insert(
        'daily_event_settings', {'id': 1, 'enabled': enabled ? 1 : 0},
        conflictAlgorithm: ConflictAlgorithm.replace);
  });
}

/// A stale card, a disabled feature or an already recorded choice cannot
/// change another day or decision. Acceptance/skip never creates facts,
/// currency, XP, punishments or completion records.
Future<bool> decideDailyEvent(Database db, String expectedDay, String eventKey,
    DailyEventDecision decision,
    {DateTime? at}) async {
  final opened = at ?? DateTime.now();
  final day = _civilDay(opened);
  if (expectedDay != day || !dailyEventDefinitions.containsKey(eventKey)) {
    return false;
  }
  final stamp = opened.millisecondsSinceEpoch;
  return db.transaction((tx) async {
    if (!await readDailyEventsEnabled(tx)) return false;
    final changed = await tx.update(
      'daily_event_rolls',
      {'status': decision.storage, 'decided_at': stamp},
      where: "day=? AND event_key=? AND status='offered'",
      whereArgs: [day, eventKey],
    );
    if (changed != 1) return false;
    await _markOpened(tx, day, stamp);
    return true;
  });
}
