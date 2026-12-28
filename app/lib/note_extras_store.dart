import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'backups.dart' show assertPortableBudgetIn;
import 'journal.dart' show normalizedRewardName;
import 'media_assets.dart';

const noteLabelKinds = <String, String>{
  'tag': 'Тег',
  'category': 'Категория',
};

String normalizeNoteLabel(String value) => normalizedRewardName(value);

String _displayLabel(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ');

void _checkDay(String day) {
  final date = DateTime.tryParse(day);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day) || date == null) {
    throw const FormatException('Некорректная дата заметки.');
  }
  final roundTrip =
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  if (date.year < 1 || roundTrip != day) {
    throw const FormatException('Некорректная дата заметки.');
  }
}

class NoteLabel {
  const NoteLabel({
    required this.day,
    required this.kind,
    required this.label,
    required this.canonicalLabel,
    required this.createdAt,
  });
  final String day;
  final String kind;
  final String label;
  final String canonicalLabel;
  final int createdAt;

  factory NoteLabel.fromRow(Map<String, Object?> row) => NoteLabel(
        day: row['note_day'] as String,
        kind: row['kind'] as String,
        label: row['label'] as String,
        canonicalLabel: row['canonical_label'] as String,
        createdAt: row['created_at'] as int,
      );
}

class NoteAttachment {
  const NoteAttachment({
    required this.day,
    required this.asset,
    required this.createdAt,
  });
  final String day;
  final MediaAssetInfo asset;
  final int createdAt;

  factory NoteAttachment.fromRow(Map<String, Object?> row) => NoteAttachment(
        day: row['note_day'] as String,
        asset: MediaAssetInfo.fromRow(row),
        createdAt: row['attached_at'] as int,
      );
}

class NoteExtrasSnapshot {
  const NoteExtrasSnapshot({
    this.noteExists = false,
    this.body,
    this.attachments = const [],
    this.labels = const [],
  });
  final bool noteExists;
  final String? body;
  final List<NoteAttachment> attachments;
  final List<NoteLabel> labels;
}

/// Read metadata only. Opening a date with no note never creates a row.
Future<NoteExtrasSnapshot> readNoteExtras(
    DatabaseExecutor db, String day) async {
  _checkDay(day);
  final notes = await db.query(
    'notes',
    columns: ['day', 'body'],
    where: 'day=?',
    whereArgs: [day],
    limit: 1,
  );
  final attachments = await db.rawQuery('''
SELECT n.note_day, n.created_at AS attached_at,
       a.id, a.kind, a.mime, a.byte_length, a.duration_ms,
       a.width, a.height, a.frame_count, a.created_at, a.label
FROM note_attachments n
JOIN media_assets a ON a.id=n.asset_id
WHERE n.note_day=?
ORDER BY n.created_at, a.id
''', [day]);
  final labels = await db.query(
    'note_labels',
    where: 'note_day=?',
    whereArgs: [day],
    orderBy: 'kind,canonical_label',
  );
  return NoteExtrasSnapshot(
    noteExists: notes.isNotEmpty,
    body: notes.isEmpty ? null : notes.single['body'] as String,
    attachments: List.unmodifiable(attachments.map(NoteAttachment.fromRow)),
    labels: List.unmodifiable(labels.map(NoteLabel.fromRow)),
  );
}

/// Only explicit successful additions may create a blank note. Existing note
/// body and actual/unknown creation timestamp are never overwritten.
Future<bool> _ensureNoteIn(DatabaseExecutor tx, String day, int stamp) async {
  final rows = await tx.query(
    'notes',
    columns: ['day'],
    where: 'day=?',
    whereArgs: [day],
    limit: 1,
  );
  if (rows.isNotEmpty) return false;
  await tx.insert('notes', {'day': day, 'body': ''});
  await tx.insert('note_metadata', {
    'day': day,
    'created_at': stamp,
    'updated_at': stamp,
  });
  return true;
}

Future<void> _touchExistingIn(
    DatabaseExecutor tx, String day, int stamp) async {
  final count = await tx.update(
    'note_metadata',
    {'updated_at': stamp},
    where: 'day=?',
    whereArgs: [day],
  );
  if (count == 0) {
    // A pre-metadata legacy body may exist. Its creation remains unknown.
    await tx.insert('note_metadata', {
      'day': day,
      'created_at': null,
      'updated_at': stamp,
    });
  }
}

Future<bool> addNoteLabel(
  Database db,
  String day,
  String kind,
  String value, {
  DateTime? at,
}) async {
  _checkDay(day);
  final display = _displayLabel(value);
  final canonical = normalizeNoteLabel(value);
  if (!noteLabelKinds.containsKey(kind) || canonical.isEmpty) {
    throw const FormatException('Введите название тега или категории.');
  }
  final stamp = (at ?? DateTime.now()).millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final existing = await tx.query(
      'note_labels',
      columns: ['note_day'],
      where: 'note_day=? AND kind=? AND canonical_label=?',
      whereArgs: [day, kind, canonical],
      limit: 1,
    );
    if (existing.isNotEmpty) return false;
    final created = await _ensureNoteIn(tx, day, stamp);
    await tx.insert('note_labels', {
      'note_day': day,
      'kind': kind,
      'label': display,
      'canonical_label': canonical,
      'created_at': stamp,
    });
    if (!created) await _touchExistingIn(tx, day, stamp);
    return true;
  });
}

Future<bool> removeNoteLabel(
  Database db,
  String day,
  String kind,
  String value, {
  DateTime? at,
}) async {
  _checkDay(day);
  if (!noteLabelKinds.containsKey(kind)) {
    throw ArgumentError.value(kind, 'kind');
  }
  final canonical = normalizeNoteLabel(value);
  if (canonical.isEmpty) return false;
  final stamp = (at ?? DateTime.now()).millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final count = await tx.delete(
      'note_labels',
      where: 'note_day=? AND kind=? AND canonical_label=?',
      whereArgs: [day, kind, canonical],
    );
    if (count == 0) return false;
    await _touchExistingIn(tx, day, stamp);
    return true;
  });
}

Future<bool> _hasAttachmentIn(
  DatabaseExecutor tx,
  String day,
  String assetId,
) async {
  final rows = await tx.query(
    'note_attachments',
    columns: ['note_day'],
    where: 'note_day=? AND asset_id=?',
    whereArgs: [day, assetId],
    limit: 1,
  );
  return rows.isNotEmpty;
}

Future<bool> _attachIn(
  DatabaseExecutor tx,
  String day,
  String assetId,
  int stamp,
) async {
  if (await _hasAttachmentIn(tx, day, assetId)) return false;
  final created = await _ensureNoteIn(tx, day, stamp);
  await tx.insert('note_attachments', {
    'note_day': day,
    'asset_id': assetId,
    'created_at': stamp,
  });
  if (!created) await _touchExistingIn(tx, day, stamp);
  return true;
}

/// Explicitly attach already imported media. It must still be a valid,
/// bounded user-local image or sound. This does not re-charge byte quota.
Future<bool> attachExistingNoteMedia(
  Database db,
  String day,
  String assetId, {
  DateTime? at,
}) async {
  _checkDay(day);
  final stamp = (at ?? DateTime.now()).millisecondsSinceEpoch;
  return db.transaction((tx) async {
    if (await _hasAttachmentIn(tx, day, assetId)) return false;
    final rows = await tx.query(
      'media_assets',
      columns: ['kind'],
      where: 'id=?',
      whereArgs: [assetId],
      limit: 1,
    );
    if (rows.isEmpty ||
        !const ['image', 'audio'].contains(rows.single['kind'])) {
      throw const FormatException('Изображение или звук недоступны.');
    }
    await readMediaAssetBytes(tx, assetId);
    return _attachIn(tx, day, assetId, stamp);
  });
}

/// User-selected, already prepared bytes only. New asset, hash deduplication,
/// link, first note and timestamps all commit atomically. If the final envelope
/// exceeds the portable cap, rollback everything. The quota applies only to
/// genuinely new media bytes, not labels or reuse of an existing asset.
Future<bool> importNoteMedia(
  Database db,
  String day,
  Uint8List bytes, {
  required String mime,
  required int? durationMs,
  String label = '',
  DateTime? at,
}) async {
  _checkDay(day);
  final clock = at ?? DateTime.now();
  final stamp = clock.millisecondsSinceEpoch;
  if (bytes.isEmpty || bytes.length > maxMediaAssetRawBytes) {
    throw const FormatException('Медиафайл должен быть не больше 8 МиБ.');
  }
  final id = sha256.convert(bytes).toString();
  return db.transaction((tx) async {
    final previous = await tx.query(
      'media_assets',
      columns: ['id'],
      where: 'id=?',
      whereArgs: [id],
      limit: 1,
    );
    final asset = await saveMediaAssetIn(tx, bytes,
        mime: mime, durationMs: durationMs, label: label, at: clock);
    final linked = await _attachIn(tx, day, asset.id, stamp);
    if (previous.isEmpty) await assertPortableBudgetIn(tx);
    return linked;
  });
}

/// Detach the relationship only. The shared asset may be used for other note
/// days, wallpapers, sounds, or real items. Never remove the note's body.
Future<bool> removeNoteAttachment(
  Database db,
  String day,
  String assetId, {
  DateTime? at,
}) async {
  _checkDay(day);
  final stamp = (at ?? DateTime.now()).millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final count = await tx.delete(
      'note_attachments',
      where: 'note_day=? AND asset_id=?',
      whereArgs: [day, assetId],
    );
    if (count == 0) return false;
    await _touchExistingIn(tx, day, stamp);
    return true;
  });
}
