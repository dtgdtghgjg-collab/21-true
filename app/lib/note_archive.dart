import 'package:sqflite/sqflite.dart';

import 'journal.dart' show dayKey, normalizedRewardName;

enum NoteArchiveLabelKind { tag, category }

String checkedNoteArchiveDay(String key) {
  final date = DateTime.tryParse(key);
  if (date == null ||
      dayKey(date) != key ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) {
    throw const FormatException('Выбери существующую календарную дату.');
  }
  return key;
}

String? _optionalCanonical(String? value) {
  if (value == null) return null;
  final normalized = normalizedRewardName(value);
  return normalized.isEmpty ? null : normalized;
}

class NoteArchiveFilter {
  NoteArchiveFilter(
      {this.fromDay,
      this.throughDay,
      this.query = '',
      this.tag,
      this.category,
      this.kind}) {
    if (fromDay != null) checkedNoteArchiveDay(fromDay!);
    if (throughDay != null) checkedNoteArchiveDay(throughDay!);
    if (fromDay != null &&
        throughDay != null &&
        fromDay!.compareTo(throughDay!) > 0) {
      throw const FormatException('Начальная дата позже конечной.');
    }
  }
  final String? fromDay, throughDay, tag, category;
  final String query;
  final NoteArchiveLabelKind? kind; // null searches body and all labels.
  String get canonicalQuery => normalizedRewardName(query);
  String? get canonicalTag => _optionalCanonical(tag);
  String? get canonicalCategory => _optionalCanonical(category);
}

class NoteArchiveLabel {
  const NoteArchiveLabel(this.kind, this.label, this.canonical);
  final String kind, label, canonical;
  factory NoteArchiveLabel.row(Map<String, Object?> r) => NoteArchiveLabel(
      r['kind'] as String,
      r['label'] as String,
      r['canonical_label'] as String);
}

class NoteArchiveEntry {
  const NoteArchiveEntry(this.day, this.excerpt, this.labels,
      this.attachmentCount, this.createdAt, this.updatedAt);
  final String day, excerpt;
  final List<NoteArchiveLabel> labels;
  final int attachmentCount;
  final int? createdAt, updatedAt;
}

class NoteArchivePageData {
  const NoteArchivePageData(this.entries, this.nextDay);
  final List<NoteArchiveEntry> entries;
  final String? nextDay;
}

String _excerpt(String body) {
  final chars = body.runes.take(161).toList();
  return chars.length > 160
      ? '${String.fromCharCodes(chars.take(160))}…'
      : body;
}

/// Keyset scan bounded by a finite candidate window and optional date/label
/// filters. SQLite LOWER/LIKE are ASCII-only by default; Dart normalizes the
/// actual body for Cyrillic matching. An empty page may still have a cursor
/// during a rare search. Unconsumed dates are never skipped.
Future<NoteArchivePageData> readNoteArchivePage(
    Database db, NoteArchiveFilter filter,
    {String? beforeDay, int limit = 40}) async {
  if (beforeDay != null) checkedNoteArchiveDay(beforeDay);
  if (limit < 1 || limit > 100) throw ArgumentError.value(limit, 'limit');
  final query = filter.canonicalQuery, kind = filter.kind;
  final bodySearch = query.isNotEmpty && kind == null;
  final scan = bodySearch ? (limit * 4).clamp(limit, 200).toInt() : limit;
  return db.transaction((tx) async {
    final where = <String>[], args = <Object?>[];
    if (filter.fromDay != null) {
      where.add('n.day>=?');
      args.add(filter.fromDay);
    }
    if (filter.throughDay != null) {
      where.add('n.day<=?');
      args.add(filter.throughDay);
    }
    if (beforeDay != null) {
      where.add('n.day<?');
      args.add(beforeDay);
    }
    final tag = filter.canonicalTag, category = filter.canonicalCategory;
    if (tag != null) {
      where.add(
          "EXISTS(SELECT 1 FROM note_labels l WHERE l.note_day=n.day AND l.kind='tag' AND l.canonical_label=?)");
      args.add(tag);
    }
    if (category != null) {
      where.add(
          "EXISTS(SELECT 1 FROM note_labels l WHERE l.note_day=n.day AND l.kind='category' AND l.canonical_label=?)");
      args.add(category);
    }
    if (kind != null) {
      where.add(
          'EXISTS(SELECT 1 FROM note_labels l WHERE l.note_day=n.day AND l.kind=?'
          '${query.isEmpty ? '' : ' AND instr(l.canonical_label,?)>0'})');
      args.add(kind.name);
      if (query.isNotEmpty) args.add(query);
    }
    // Only search reads complete text; ordinary browsing uses a short preview.
    final rows = await tx.rawQuery("""
      SELECT n.day,${bodySearch ? 'n.body' : 'substr(n.body,1,161)'} AS body,m.created_at,m.updated_at,
        (SELECT COUNT(*) FROM note_attachments a WHERE a.note_day=n.day) AS attachment_count
      FROM notes n LEFT JOIN note_metadata m ON m.day=n.day
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY n.day DESC LIMIT ?
    """, [...args, scan + 1]);
    final candidates = rows.take(scan).toList();
    if (candidates.isEmpty) return const NoteArchivePageData([], null);
    final days = candidates.map((r) => r['day'] as String).toList();
    final labelRows = await tx.query('note_labels',
        columns: ['note_day', 'kind', 'label', 'canonical_label'],
        where: 'note_day IN (${List.filled(days.length, '?').join(',')})',
        whereArgs: days,
        orderBy: 'note_day,kind,canonical_label');
    final grouped = <String, List<NoteArchiveLabel>>{};
    for (final row in labelRows) {
      grouped
          .putIfAbsent(row['note_day'] as String, () => [])
          .add(NoteArchiveLabel.row(row));
    }
    final entries = <NoteArchiveEntry>[];
    var consumed = 0;
    for (final row in candidates) {
      consumed++;
      final day = row['day'] as String, body = row['body'] as String;
      final labels = grouped[day] ?? const <NoteArchiveLabel>[];
      if (bodySearch &&
          !normalizedRewardName(body).contains(query) &&
          !labels.any((label) => label.canonical.contains(query))) {
        continue;
      }
      entries.add(NoteArchiveEntry(
          day,
          _excerpt(body),
          List<NoteArchiveLabel>.unmodifiable(labels),
          row['attachment_count'] as int,
          row['created_at'] as int?,
          row['updated_at'] as int?));
      if (entries.length == limit) break;
    }
    return NoteArchivePageData(
        entries, consumed < rows.length ? days[consumed - 1] : null);
  });
}

/// Full body is loaded only when the user explicitly opens an existing note.
/// No database row is created, including when a date no longer exists.
Future<String?> readArchivedNoteBody(DatabaseExecutor db, String day) async {
  checkedNoteArchiveDay(day);
  final rows = await db.query('notes',
      columns: ['body'], where: 'day=?', whereArgs: [day], limit: 1);
  return rows.isEmpty ? null : rows.single['body'] as String;
}
