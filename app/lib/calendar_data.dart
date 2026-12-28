import 'package:sqflite/sqflite.dart';

import 'journal.dart';

// Local, manually chosen labels. No inference, diagnosis, rewards or debuffs.
const moodMin = 0, moodMax = 10;
const calendarEmotions = {
  'joy': 'Радость',
  'calm': 'Спокойствие',
  'interest': 'Интерес',
  'gratitude': 'Благодарность',
  'energy': 'Бодрость',
  'sadness': 'Грусть',
  'irritation': 'Раздражение',
  'worry': 'Беспокойство',
  'tiredness': 'Усталость',
  'surprise': 'Удивление',
  'confusion': 'Растерянность',
  'boredom': 'Скука',
  'neutral': 'Нейтрально',
};

const calendarEventKinds = {
  'birthday': 'День рождения',
  'holiday': 'Праздник',
  'personal': 'Личная дата',
};

class MoodEntry {
  const MoodEntry(this.day, this.level, this.emotions, this.customText,
      this.createdAt, this.updatedAt);
  final String day, customText;
  final int? level, createdAt, updatedAt;
  final List<String> emotions;

  factory MoodEntry.row(Map<String, Object?> row, List<String> emotions) =>
      MoodEntry(
          row['day'] as String,
          row['level'] as int?,
          emotions,
          row['custom_text'] as String,
          row['created_at'] as int?,
          row['updated_at'] as int?);
}

Future<List<MoodEntry>> _readMoods(DatabaseExecutor db,
    {String? day, int limit = 30, int offset = 0}) async {
  final rows = await db.query('calendar_moods',
      where: day == null ? null : 'day=?',
      whereArgs: day == null ? null : [day],
      orderBy: 'day DESC',
      limit: limit,
      offset: offset);
  if (rows.isEmpty) return [];
  final days = rows.map((r) => r['day'] as String).toList();
  final choices = await db.query('calendar_mood_emotions',
      where: 'day IN (${List.filled(days.length, '?').join(',')})',
      whereArgs: days,
      orderBy: 'day,emotion');
  final grouped = <String, List<String>>{};
  for (final row in choices) {
    (grouped[row['day'] as String] ??= []).add(row['emotion'] as String);
  }
  return rows.map((r) => MoodEntry.row(r, grouped[r['day']] ?? [])).toList();
}

Future<MoodEntry?> readCalendarMood(DatabaseExecutor db, DateTime day) async =>
    (await _readMoods(db, day: dayKey(day), limit: 1)).firstOrNull;

Future<List<MoodEntry>> readMoodHistory(DatabaseExecutor db,
        {int limit = 30, int offset = 0}) =>
    _readMoods(db, limit: limit, offset: offset);

Future<bool> saveCalendarMood(Database db, DateTime eventDay, int? level,
    Iterable<String> emotions, String custom,
    {DateTime? at}) async {
  final observed = at ?? DateTime.now();
  final day = dayKey(eventDay);
  if (day.compareTo(dayKey(observed.toLocal())) > 0) {
    throw ArgumentError('Настроение нельзя записать за будущий день.');
  }
  if (level != null && (level < moodMin || level > moodMax)) {
    throw ArgumentError('Уровень настроения вне шкалы.');
  }
  final codes = emotions.toSet().toList()..sort();
  if (codes.any((c) => !calendarEmotions.containsKey(c))) {
    throw ArgumentError('Неизвестный вариант эмоции.');
  }
  final text = custom.trim();
  if (level == null && codes.isEmpty && text.isEmpty) {
    throw ArgumentError('Выбери хотя бы одну эмоцию, оценку или свой вариант.');
  }
  final stamp = observed.toUtc().millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final old = await readCalendarMood(tx, eventDay);
    if (old != null &&
        old.level == level &&
        old.customText == text &&
        old.emotions.join('|') == codes.join('|')) {
      return false;
    }
    if (old == null) {
      await tx.insert('calendar_moods', {
        'day': day,
        'level': level,
        'custom_text': text,
        'created_at': stamp,
        'updated_at': stamp
      });
    } else {
      await tx.update('calendar_moods',
          {'level': level, 'custom_text': text, 'updated_at': stamp},
          where: 'day=?', whereArgs: [day]);
      await tx
          .delete('calendar_mood_emotions', where: 'day=?', whereArgs: [day]);
    }
    for (final code in codes) {
      await tx.insert('calendar_mood_emotions', {'day': day, 'emotion': code});
    }
    return true;
  });
}

Future<bool> clearCalendarMood(Database db, DateTime day) async =>
    (await db
        .delete('calendar_moods', where: 'day=?', whereArgs: [dayKey(day)])) >
    0;

class CalendarDateEvent {
  const CalendarDateEvent(this.id, this.day, this.kind, this.title, this.minute,
      this.details, this.createdAt, this.updatedAt);
  final int id;
  final String day, kind, title, details;
  final int? minute, createdAt, updatedAt;
  factory CalendarDateEvent.row(Map<String, Object?> row) => CalendarDateEvent(
      row['id'] as int,
      row['day'] as String,
      row['kind'] as String,
      row['title'] as String,
      row['event_minute'] as int?,
      row['details'] as String,
      row['created_at'] as int?,
      row['updated_at'] as int?);
}

Future<List<CalendarDateEvent>> readCalendarEvents(
        DatabaseExecutor db, DateTime day) async =>
    (await db.query('calendar_events',
            where: 'day=?',
            whereArgs: [dayKey(day)],
            orderBy: 'event_minute IS NOT NULL,event_minute,id'))
        .map(CalendarDateEvent.row)
        .toList();

Future<int> saveCalendarEvent(Database db,
    {int? id,
    required DateTime day,
    required String kind,
    required String title,
    int? minute,
    String details = '',
    DateTime? at}) async {
  final name = title.trim(), text = details.trim(), date = dayKey(day);
  if (name.isEmpty ||
      !calendarEventKinds.containsKey(kind) ||
      (minute != null && (minute < 0 || minute >= 1440))) {
    throw ArgumentError('Укажи название, категорию и допустимое время.');
  }
  final stamp = (at ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final values = <String, Object?>{
      'day': date,
      'kind': kind,
      'title': name,
      'event_minute': minute,
      'details': text
    };
    if (id == null) {
      return tx.insert('calendar_events',
          {...values, 'created_at': stamp, 'updated_at': stamp});
    }
    final old = (await tx.query('calendar_events',
            where: 'id=?', whereArgs: [id], limit: 1))
        .firstOrNull;
    if (old == null) throw StateError('Событие больше не существует.');
    if (values.entries.every((e) => old[e.key] == e.value)) return id;
    await tx.update('calendar_events', {...values, 'updated_at': stamp},
        where: 'id=?', whereArgs: [id]);
    return id;
  });
}

Future<bool> deleteCalendarEvent(Database db, int id) async =>
    (await db.delete('calendar_events', where: 'id=?', whereArgs: [id])) > 0;

Future<({Set<String> moodDays, Map<String, int> eventCounts})>
    readCalendarMarkers(
        DatabaseExecutor db, String firstDay, String lastDay) async {
  final moods = await db.query('calendar_moods',
      columns: ['day'],
      where: 'day BETWEEN ? AND ?',
      whereArgs: [firstDay, lastDay]);
  final events = await db.rawQuery('''
    SELECT day,count(*) AS n FROM calendar_events
    WHERE day BETWEEN ? AND ? GROUP BY day
  ''', [firstDay, lastDay]);
  return (
    moodDays: moods.map((r) => r['day'] as String).toSet(),
    eventCounts: {for (final r in events) r['day'] as String: r['n'] as int},
  );
}
