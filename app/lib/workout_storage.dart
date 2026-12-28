import 'package:sqflite/sqflite.dart';

import 'journal.dart' show normalizedRewardName;

String workoutFieldKey(String label) => normalizedRewardName(label);

/// Optional field labels and values are free text; no units or scoring rules.
Map<String, String> validatedWorkoutFields(Map<String, String> fields) {
  final result = <String, String>{};
  final seen = <String>{};
  for (final field in fields.entries) {
    final name = field.key.trim(), value = field.value.trim();
    if (name.isEmpty || value.isEmpty) {
      throw ArgumentError('Параметры требуют названия и значения.');
    }
    if (!seen.add(workoutFieldKey(name))) {
      throw ArgumentError('Названия параметров не должны повторяться.');
    }
    result[name] = value;
  }
  return result;
}

Future<int> saveWorkoutEntry(
  Database db, {
  int? id,
  required String day,
  required String exercise,
  required int sets,
  required int reps,
  double? weightKg,
  Map<String, String> fields = const {},
  DateTime? now,
}) async {
  final name = exercise.trim();
  final date = DateTime.tryParse('${day}T00:00:00Z');
  if (date == null ||
      date.toIso8601String().split('T').first != day ||
      name.isEmpty ||
      sets < 1 ||
      reps < 1 ||
      (weightKg != null && (!weightKg.isFinite || weightKg <= 0))) {
    throw ArgumentError('Проверь параметры упражнения.');
  }
  final checked = validatedWorkoutFields(fields);
  final values = <String, Object?>{
    'day': day,
    'exercise': name,
    'sets': sets,
    'reps': reps,
    'weight_kg': weightKg,
  };

  return db.transaction((tx) async {
    final int entryId;
    bool replaceFields = true;
    if (id == null) {
      entryId = await tx.insert('workout_entries', values);
      final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
      await tx.insert('workout_metadata', {
        'entry_id': entryId,
        'created_at': timestamp,
        'updated_at': timestamp,
      });
    } else {
      entryId = id;
      final previous = (await tx
              .query('workout_entries', where: 'id=?', whereArgs: [entryId]))
          .single;
      // Editing settings of a dated workout must not move the event.
      if (previous['day'] != day) {
        throw StateError('Дата существующей тренировки не изменяется.');
      }
      final previousFields = {
        for (final row in await tx
            .query('workout_fields', where: 'entry_id=?', whereArgs: [entryId]))
          row['name'] as String: row['value'] as String
      };
      final changed =
          values.entries.any((entry) => previous[entry.key] != entry.value);
      replaceFields = previousFields.length != checked.length ||
          checked.entries
              .any((entry) => previousFields[entry.key] != entry.value);
      if (!changed && !replaceFields) return entryId;
      if (changed) {
        await tx.update('workout_entries', values,
            where: 'id=?', whereArgs: [entryId]);
      }
      final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
      // Old records have no known creation time.
      await tx.execute(
          'INSERT INTO workout_metadata(entry_id,created_at,updated_at) '
          'VALUES (?,NULL,?) ON CONFLICT(entry_id) DO UPDATE SET '
          'updated_at=excluded.updated_at',
          [entryId, timestamp]);
    }
    if (replaceFields) {
      if (id != null) {
        await tx.delete('workout_fields',
            where: 'entry_id=?', whereArgs: [entryId]);
      }
      for (final field in checked.entries) {
        await tx.insert('workout_fields', {
          'entry_id': entryId,
          'name': field.key,
          'value': field.value,
        });
      }
    }
    return entryId;
  });
}
