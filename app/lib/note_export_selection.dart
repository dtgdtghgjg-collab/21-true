import 'package:sqflite/sqflite.dart';

import 'note_archive.dart' show checkedNoteArchiveDay;

/// A date range affects only the explicitly selected notes category. Other
/// selected categories remain all-time, and the archive is never restorable.
class NoteExportRange {
  NoteExportRange({this.fromDay, this.throughDay}) {
    if (fromDay != null) checkedNoteArchiveDay(fromDay!);
    if (throughDay != null) checkedNoteArchiveDay(throughDay!);
    if (fromDay != null &&
        throughDay != null &&
        fromDay!.compareTo(throughDay!) > 0) {
      throw const FormatException('Начальная дата заметок позже конечной.');
    }
  }
  final String? fromDay, throughDay;
  bool get limited => fromDay != null || throughDay != null;
  Map<String, String?> toJson() =>
      {'fromDay': fromDay, 'throughDay': throughDay};

  ({String? where, List<Object?> args}) clause(String column) {
    // Only the two actual schema column names and the fixed alias are accepted.
    if (!{'day', 'note_day', 'a.note_day'}.contains(column)) {
      throw ArgumentError.value(column, 'column');
    }
    final parts = <String>[], args = <Object?>[];
    if (fromDay != null) {
      parts.add('$column>=?');
      args.add(fromDay);
    }
    if (throughDay != null) {
      parts.add('$column<=?');
      args.add(throughDay);
    }
    return (where: parts.isEmpty ? null : parts.join(' AND '), args: args);
  }

  String get description => [
        if (fromDay != null) 'с $fromDay',
        if (throughDay != null) 'по $throughDay'
      ].join(' ');
}

Future<List<Map<String, Object?>>> readNoteExportRowsIn(
    DatabaseExecutor tx, String table, NoteExportRange range) {
  if (!{'notes', 'note_metadata', 'note_labels', 'note_attachments'}
      .contains(table)) {
    throw ArgumentError.value(table, 'table');
  }
  final filter = range.clause(
      table == 'notes' || table == 'note_metadata' ? 'day' : 'note_day');
  return tx.query(table, where: filter.where, whereArgs: filter.args);
}

/// Copy only actual media referenced by in-range attached notes. No generic
/// media library query, no sound-pack, wallpaper, item, or other private refs.
Future<List<Map<String, Object?>>> readNoteExportMediaIn(
    DatabaseExecutor tx, NoteExportRange range) {
  final filter = range.clause('a.note_day');
  return tx.rawQuery("""
    SELECT m.* FROM media_assets m
    WHERE EXISTS(SELECT 1 FROM note_attachments a WHERE a.asset_id=m.id
      ${filter.where == null ? '' : 'AND ${filter.where}'})
    ORDER BY m.id
  """, filter.args);
}

/// If both notes and real things explicitly select the same asset, emit the
/// full file once. Preview count for the later category includes new rows only.
({List<Map<String, Object?>> rows, int added}) mergeUniqueExportMedia(
    List<Map<String, Object?>> previous, List<Map<String, Object?>> incoming) {
  final seen = previous.map((row) => row['id']).toSet();
  final added = [
    for (final row in incoming)
      if (seen.add(row['id'])) row
  ];
  return (rows: [...previous, ...added], added: added.length);
}
