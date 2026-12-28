import 'package:sqflite/sqflite.dart';
import 'journal.dart' show dayKey;

const realItemPageSize = 40;

class RealItemProblem implements Exception {
  const RealItemProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

String checkedRealItemDay(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null ||
      dayKey(parsed) != value ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw const RealItemProblem('Выбери существующую календарную дату.');
  }
  return value;
}

class RealItem {
  const RealItem(this.id, this.title, this.description, this.imageAssetId,
      this.createdAt, this.updatedAt, this.archivedAt, this.usageCount);
  final int id, createdAt, updatedAt, usageCount;
  final String title, description;
  final String? imageAssetId;
  final int? archivedAt;
  bool get archived => archivedAt != null;
  factory RealItem.fromRow(Map<String, Object?> r) => RealItem(
      r['id'] as int,
      r['title'] as String,
      r['description'] as String,
      r['image_asset_id'] as String?,
      r['created_at'] as int,
      r['updated_at'] as int,
      r['archived_at'] as int?,
      r['usage_count'] as int);
}

class RealItemUse {
  const RealItemUse(
      this.id,
      this.itemId,
      this.startDay,
      this.endDay,
      this.eventId,
      this.eventDay,
      this.eventTitle,
      this.details,
      this.createdAt,
      this.updatedAt,
      this.itemTitle,
      [this.noteCount = 0]);
  final int id, itemId, createdAt, updatedAt, noteCount;
  final String startDay, details;
  final String? endDay, eventDay, eventTitle, itemTitle;
  final int? eventId;
  bool get eventOutsideInterval =>
      eventDay != null &&
      (eventDay!.compareTo(startDay) < 0 ||
          (endDay != null && eventDay!.compareTo(endDay!) > 0));
  factory RealItemUse.fromRow(Map<String, Object?> r) => RealItemUse(
      r['id'] as int,
      r['item_id'] as int,
      r['start_day'] as String,
      r['end_day'] as String?,
      r['event_id'] as int?,
      r['event_day'] as String?,
      r['event_title'] as String?,
      r['details'] as String,
      r['created_at'] as int,
      r['updated_at'] as int,
      r['item_title'] as String?,
      r['note_count'] as int);
}

class RealItemEvent {
  const RealItemEvent(this.id, this.day, this.title);
  final int id;
  final String day, title;
}

class RealItemPage<T> {
  const RealItemPage(this.items, this.nextId);
  final List<T> items;
  final int? nextId;
}

typedef AttachRealItemImage = Future<String> Function(DatabaseExecutor tx);
const _itemColumns =
    'i.*, (SELECT COUNT(*) FROM real_item_uses u WHERE u.item_id=i.id) AS usage_count';
const _useColumns = '''
u.*, e.day AS event_day,e.title AS event_title,
(SELECT COUNT(*) FROM real_item_use_note_links l WHERE l.use_id=u.id) AS note_count
''';
Future<RealItem?> readRealItemIn(DatabaseExecutor db, int id) async {
  final rows = await db
      .rawQuery('SELECT $_itemColumns FROM real_items i WHERE i.id=?', [id]);
  return rows.isEmpty ? null : RealItem.fromRow(rows.single);
}

Future<RealItemPage<RealItem>> readRealItems(DatabaseExecutor db,
    {required bool archived, int? afterId}) async {
  final rows = await db.rawQuery('''
    SELECT $_itemColumns FROM real_items i
    WHERE i.archived_at IS ${archived ? 'NOT NULL' : 'NULL'} ${afterId == null ? '' : 'AND i.id<?'}
    ORDER BY i.id DESC LIMIT ?
  ''', [if (afterId != null) afterId, realItemPageSize + 1]);
  final items = rows.take(realItemPageSize).map(RealItem.fromRow).toList();
  return RealItemPage(
      items, rows.length > realItemPageSize ? items.last.id : null);
}

Future<int> saveRealItem(Database db,
    {int? id,
    int? expectedUpdatedAt,
    required String title,
    required String description,
    String? imageAssetId,
    AttachRealItemImage? attachImage,
    Future<void> Function(DatabaseExecutor tx)? checkBudget,
    DateTime? at}) async {
  final name = title.trim(), desc = description.trim();
  if (name.isEmpty) throw const RealItemProblem('Укажи название вещи.');
  if (imageAssetId != null && attachImage != null) {
    throw const RealItemProblem('Выбери один источник изображения.');
  }
  final now = (at ?? DateTime.now()).millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final old = id == null ? null : await readRealItemIn(tx, id);
    if (id != null &&
        (old == null || old.archived || old.updatedAt != expectedUpdatedAt)) {
      throw const RealItemProblem(
          'Вещь изменилась или перенесена в архив. Открой её снова.');
    }
    final assetId = attachImage == null ? imageAssetId : await attachImage(tx);
    if (assetId != null &&
        (await tx.query('media_assets',
                columns: ['id'],
                where: "id=? AND kind='image'",
                whereArgs: [assetId],
                limit: 1))
            .isEmpty) {
      throw const RealItemProblem('Изображение недоступно.');
    }
    final fields = <String, Object?>{
      'title': name,
      'description': desc,
      'image_asset_id': assetId,
      'updated_at': now
    };
    late final int result;
    if (old == null) {
      result = await tx.insert('real_items', {...fields, 'created_at': now});
    } else {
      result = old.id;
      if (old.title != name ||
          old.description != desc ||
          old.imageAssetId != assetId) {
        await tx.update('real_items', fields, where: 'id=?', whereArgs: [id]);
      }
    }
    // Prepared media + reference + portable-budget check are one transaction.
    if (attachImage != null && checkBudget != null) await checkBudget(tx);
    return result;
  });
}

Future<void> archiveRealItem(Database db, int id,
    {required bool archive,
    required int expectedUpdatedAt,
    DateTime? at}) async {
  final now = (at ?? DateTime.now()).millisecondsSinceEpoch;
  await db.transaction((tx) async {
    final item = await readRealItemIn(tx, id);
    if (item == null || item.updatedAt != expectedUpdatedAt) {
      throw const RealItemProblem('Вещь изменилась. Открой её снова.');
    }
    if (item.archived == archive) return;
    await tx.update(
        'real_items', {'archived_at': archive ? now : null, 'updated_at': now},
        where: 'id=?', whereArgs: [id]);
  });
}

Future<void> deleteArchivedRealItem(Database db, int id,
    {required int expectedUseCount, required int expectedUpdatedAt}) async {
  await db.transaction((tx) async {
    final item = await readRealItemIn(tx, id);
    if (item == null ||
        !item.archived ||
        item.updatedAt != expectedUpdatedAt ||
        item.usageCount != expectedUseCount) {
      throw const RealItemProblem(
          'Архив изменился. Проверь состав перед удалением.');
    }
    await tx.delete('real_items', where: 'id=?', whereArgs: [id]);
    // Only this item's uses cascade. Shared media and calendar events remain.
  });
}

RealItemPage<RealItemUse> _usagePage(List<Map<String, Object?>> rows) {
  final values = rows.take(realItemPageSize).map(RealItemUse.fromRow).toList();
  return RealItemPage(
      values, rows.length > realItemPageSize ? values.last.id : null);
}

Future<RealItemPage<RealItemUse>> readRealItemUses(DatabaseExecutor db, int id,
        {int? afterId}) async =>
    _usagePage(await db.rawQuery('''
    SELECT $_useColumns FROM real_item_uses u LEFT JOIN calendar_events e ON e.id=u.event_id
    WHERE u.item_id=? ${afterId == null ? '' : 'AND u.id<?'} ORDER BY u.id DESC LIMIT ?
  ''', [id, if (afterId != null) afterId, realItemPageSize + 1]));
Future<RealItemPage<RealItemUse>> readRealItemUsesOnDay(
    DatabaseExecutor db, String day,
    {int? afterId}) async {
  checkedRealItemDay(day);
  return _usagePage(await db.rawQuery('''
    SELECT $_useColumns,i.title AS item_title FROM real_item_uses u
    JOIN real_items i ON i.id=u.item_id LEFT JOIN calendar_events e ON e.id=u.event_id
    WHERE u.start_day<=? AND (u.end_day IS NULL OR u.end_day>=?) ${afterId == null ? '' : 'AND u.id<?'}
    ORDER BY u.id DESC LIMIT ?
  ''', [day, day, if (afterId != null) afterId, realItemPageSize + 1]));
}

Future<RealItemPage<RealItemEvent>> readRealItemEvents(
    DatabaseExecutor db, String day,
    {int? afterId}) async {
  checkedRealItemDay(day);
  final rows = await db.query('calendar_events',
      columns: ['id', 'day', 'title'],
      where: 'day=? ${afterId == null ? '' : 'AND id<?'}',
      whereArgs: [day, if (afterId != null) afterId],
      orderBy: 'id DESC',
      limit: realItemPageSize + 1);
  final values = rows
      .take(realItemPageSize)
      .map((r) => RealItemEvent(
          r['id'] as int, r['day'] as String, r['title'] as String))
      .toList();
  return RealItemPage(
      values, rows.length > realItemPageSize ? values.last.id : null);
}

Future<int> saveRealItemUse(Database db,
    {int? id,
    int? expectedUpdatedAt,
    required int itemId,
    required String startDay,
    required String? endDay,
    required int? eventId,
    required String details,
    Set<String>? noteDays,
    DateTime? at}) async {
  checkedRealItemDay(startDay);
  if (endDay != null) {
    checkedRealItemDay(endDay);
    if (endDay.compareTo(startDay) < 0) {
      throw const RealItemProblem(
          'Конец использования не может быть раньше начала.');
    }
  }
  final now = (at ?? DateTime.now()).millisecondsSinceEpoch;
  return db.transaction((tx) async {
    final item = await readRealItemIn(tx, itemId);
    if (item == null || item.archived) {
      throw const RealItemProblem(
          'Для изменения использования восстанови вещь из архива.');
    }
    final existing = id == null
        ? <Map<String, Object?>>[]
        : await tx.query('real_item_uses',
            where: 'id=? AND item_id=?', whereArgs: [id, itemId], limit: 1);
    final old = existing.singleOrNull;
    if (id != null && (old == null || old['updated_at'] != expectedUpdatedAt)) {
      throw const RealItemProblem(
          'Запись использования изменилась. Открой её снова.');
    }
    if (eventId != null) {
      final linked = await tx.query('calendar_events',
          columns: ['day'], where: 'id=?', whereArgs: [eventId], limit: 1);
      if (linked.isEmpty) {
        throw const RealItemProblem(
            'Событие удалено. Сними связь или выбери другое.');
      }
      final day = linked.single['day'] as String;
      final changed = old == null ||
          old['event_id'] != eventId ||
          old['start_day'] != startDay ||
          old['end_day'] != endDay;
      if (changed &&
          (day.compareTo(startDay) < 0 ||
              (endDay != null && day.compareTo(endDay) > 0))) {
        throw const RealItemProblem(
            'Дата события должна входить в период использования.');
      }
    }
    final notePlan = await _planRealItemNoteLinksIn(tx,
        useId: id, start: startDay, end: endDay, requested: noteDays);
    // Explicit user removals precede range changes, so the SQL guard can
    // reject any retained out-of-range note without silently dropping it.
    if (old != null) {
      await _removeRealItemNoteLinksIn(tx, id!, notePlan);
    }
    final text = details.trim();
    final fields = <String, Object?>{
      'start_day': startDay,
      'end_day': endDay,
      'event_id': eventId,
      'details': text,
      'updated_at': now
    };
    late final int savedId;
    if (old == null) {
      savedId = await tx.insert(
          'real_item_uses', {...fields, 'item_id': itemId, 'created_at': now});
    } else {
      savedId = id!;
      if (old['start_day'] != startDay ||
          old['end_day'] != endDay ||
          old['event_id'] != eventId ||
          old['details'] != text ||
          notePlan.changed) {
        await tx.update('real_item_uses', fields,
            where: 'id=? AND item_id=?', whereArgs: [savedId, itemId]);
      }
    }
    await _insertRealItemNoteLinksIn(tx, savedId, notePlan);
    return savedId;
  });
}

Future<void> deleteRealItemUse(Database db, int itemId, int useId,
    {required int expectedUpdatedAt}) async {
  await db.transaction((tx) async {
    final item = await readRealItemIn(tx, itemId);
    if (item == null || item.archived) {
      throw const RealItemProblem(
          'Для удаления записи восстанови вещь из архива.');
    }
    final changed = await tx.delete('real_item_uses',
        where: 'id=? AND item_id=? AND updated_at=?',
        whereArgs: [useId, itemId, expectedUpdatedAt]);
    if (changed != 1) {
      throw const RealItemProblem('Запись использования уже изменилась.');
    }
  });
}

// Explicit links to existing dated notes. No notes are created or modified.
class RealItemNoteChoice {
  const RealItemNoteChoice(this.day, this.empty);
  final String day;
  final bool empty;
}

class RealItemNotePage {
  const RealItemNotePage(this.notes, this.nextDay);
  final List<RealItemNoteChoice> notes;
  final String? nextDay;
}

RealItemNotePage _notePage(List<Map<String, Object?>> rows) {
  final values = rows
      .take(realItemPageSize)
      .map((r) => RealItemNoteChoice(r['day'] as String, r['empty'] == 1))
      .toList();
  return RealItemNotePage(
      values, rows.length > realItemPageSize ? values.last.day : null);
}

Future<Set<String>> readRealItemNoteDays(
        DatabaseExecutor db, int useId) async =>
    (await db.query('real_item_use_note_links',
            columns: ['note_day'],
            where: 'use_id=?',
            whereArgs: [useId],
            orderBy: 'note_day DESC'))
        .map((r) => r['note_day'] as String)
        .toSet();

Future<RealItemNotePage> readRealItemNoteChoices(
    DatabaseExecutor db, String start, String? end,
    {String? beforeDay}) async {
  checkedRealItemDay(start);
  if (end != null) {
    checkedRealItemDay(end);
    if (end.compareTo(start) < 0) {
      throw const RealItemProblem('Сначала исправь даты периода.');
    }
  }
  if (beforeDay != null) checkedRealItemDay(beforeDay);
  return _notePage(await db.rawQuery('''
    SELECT day, CASE WHEN length(body)=0 THEN 1 ELSE 0 END AS empty
    FROM notes WHERE day>=? ${end == null ? '' : 'AND day<=?'} ${beforeDay == null ? '' : 'AND day<?'}
    ORDER BY day DESC LIMIT ?
  ''', [
    start,
    if (end != null) end,
    if (beforeDay != null) beforeDay,
    realItemPageSize + 1
  ]));
}

Future<RealItemNotePage> readLinkedRealItemNotes(DatabaseExecutor db, int useId,
    {String? beforeDay}) async {
  if (beforeDay != null) checkedRealItemDay(beforeDay);
  return _notePage(await db.rawQuery('''
    SELECT n.day,CASE WHEN length(n.body)=0 THEN 1 ELSE 0 END AS empty
    FROM real_item_use_note_links l JOIN notes n ON n.day=l.note_day
    WHERE l.use_id=? ${beforeDay == null ? '' : 'AND n.day<?'}
    ORDER BY n.day DESC LIMIT ?
  ''', [useId, if (beforeDay != null) beforeDay, realItemPageSize + 1]));
}

// Called only when the user explicitly opens one linked note.
Future<String?> readRealItemNoteBody(
    DatabaseExecutor db, int useId, String day) async {
  checkedRealItemDay(day);
  final rows = await db.rawQuery('''
    SELECT n.body FROM real_item_use_note_links l
    JOIN notes n ON n.day=l.note_day WHERE l.use_id=? AND n.day=?
  ''', [useId, day]);
  return rows.isEmpty ? null : rows.single['body'] as String;
}

class _RealItemNotePlan {
  const _RealItemNotePlan(this.remove, this.add);
  final Set<String> remove, add;
  bool get changed => remove.isNotEmpty || add.isNotEmpty;
}

Future<_RealItemNotePlan> _planRealItemNoteLinksIn(
  DatabaseExecutor tx, {
  required int? useId,
  required String start,
  required String? end,
  required Set<String>? requested,
}) async {
  final stored =
      useId == null ? <String>{} : await readRealItemNoteDays(tx, useId);
  final desired = requested == null ? stored : Set<String>.of(requested);
  final sorted = desired.toList()..sort();
  for (final day in sorted) {
    checkedRealItemDay(day);
    if (day.compareTo(start) < 0 || (end != null && day.compareTo(end) > 0)) {
      throw const RealItemProblem(
          'Связанная заметка вне периода. Исправь даты или явно сними связь.');
    }
  }
  // Read only date keys, never note text; bounded IN lists avoid SQLite limit.
  const chunkSize = 300;
  for (var i = 0; i < sorted.length; i += chunkSize) {
    final endIndex = (i + chunkSize).clamp(0, sorted.length).toInt();
    final dates = sorted.sublist(i, endIndex);
    final rows = await tx.query('notes',
        columns: ['day'],
        where: 'day IN (${List.filled(dates.length, '?').join(',')})',
        whereArgs: dates);
    if (rows.length != dates.length) {
      throw const RealItemProblem(
          'Связанная заметка удалена. Сними связь или выбери другую.');
    }
  }
  return _RealItemNotePlan(
      stored.difference(desired), desired.difference(stored));
}

Future<void> _removeRealItemNoteLinksIn(
    DatabaseExecutor tx, int useId, _RealItemNotePlan plan) async {
  for (final day in plan.remove) {
    await tx.delete('real_item_use_note_links',
        where: 'use_id=? AND note_day=?', whereArgs: [useId, day]);
  }
}

Future<void> _insertRealItemNoteLinksIn(
    DatabaseExecutor tx, int useId, _RealItemNotePlan plan) async {
  for (final day in plan.add) {
    await tx
        .insert('real_item_use_note_links', {'use_id': useId, 'note_day': day});
  }
}
