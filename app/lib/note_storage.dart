import 'package:sqflite/sqflite.dart';

/// The selected day describes the event. The timestamps describe real writes.
Future<void> saveNote(Database db, String day, String body, {DateTime? now}) =>
    db.transaction((tx) async {
      final previous = await tx.query('notes',
          columns: ['body'], where: 'day=?', whereArgs: [day], limit: 1);
      if (previous.isNotEmpty && previous.single['body'] == body) return;

      final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
      if (previous.isEmpty) {
        await tx.insert('notes', {'day': day, 'body': body});
        await tx.insert('note_metadata', {
          'day': day,
          'created_at': timestamp,
          'updated_at': timestamp,
        });
      } else {
        await tx.update('notes', {'body': body},
            where: 'day=?', whereArgs: [day]);
        // Old notes have no known creation time. Never manufacture one.
        await tx.execute(
            'INSERT INTO note_metadata(day,created_at,updated_at) '
            'VALUES (?,NULL,?) ON CONFLICT(day) DO UPDATE SET '
            'updated_at=excluded.updated_at',
            [day, timestamp]);
      }
    });
