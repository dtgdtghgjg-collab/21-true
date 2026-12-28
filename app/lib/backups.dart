import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'reward_sources.dart';
import 'avatar_crop.dart';
import 'boss_image.dart';
import 'media_assets.dart';
import 'wallpaper_validation.dart';
import 'skill_template_links.dart';

// Parents precede their children for restoration with foreign keys enabled.
const _portableV1Tables = [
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
  'project_boss',
  'purchases',
  'room'
];
const _portableV2Tables = [..._portableV1Tables, 'completion_changes'];
const _stage3Tables = ['project_step_links', 'project_step_history'];
const _portableV3Tables = [..._portableV2Tables, ..._stage3Tables];
const _foundationTables = [
  'user_profile',
  'user_profile_fields',
  'reminder_rules',
  'reminder_settings'
];
const _portableV4Tables = [..._portableV3Tables, ..._foundationTables];
const _completionTables = ['completion_details', 'completion_change_details'];
const _portableV5Tables = [..._portableV4Tables, ..._completionTables];
const _scheduleTables = [
  'activity_revisions',
  'activity_occurrence_overrides',
  'activity_schedule_changes'
];
const _portableV6Tables = [..._portableV5Tables, ..._scheduleTables];
const _entryMetadataTables = ['note_metadata', 'measure_metadata'];
const _portableV7Tables = [..._portableV6Tables, ..._entryMetadataTables];
const _characterTables = [
  'character_cycles',
  'progress_tags',
  'character_baselines',
  'character_archive',
  'cycle_purchases',
  'cycle_room',
  'activity_families',
  'activity_reward_modes',
  'revision_reward_modes'
];
const _portableV8Tables = [..._portableV7Tables, ..._characterTables];
const _rewardTables = [
  'cycle_cutoffs',
  'reward_sources',
  'activity_source_details',
  'source_tags',
  'completion_source_links',
  'activity_day_claims',
  'focus_source_links',
  'measure_source_links',
  'measure_day_claims',
  'project_reward_ranks',
  'project_source_links',
  'project_source_details',
  'reward_ledger'
];
const _portableV9Tables = [..._portableV8Tables, ..._rewardTables];
const _stageThreeEvidenceTables = [
  'project_boss_images',
  'project_victory_details',
  'project_step_victory_names',
  'workout_metadata',
  'workout_fields'
];
const _portableV10Tables = [..._portableV9Tables, ..._stageThreeEvidenceTables];
const _calendarFactTables = [
  'calendar_moods',
  'calendar_mood_emotions',
  'calendar_events'
];
const _portableV11Tables = [..._portableV10Tables, ..._calendarFactTables];
const _mediaTables = [
  'media_assets',
  'sound_packs',
  'sound_pack_rules',
  'sound_preferences'
];
const _portableV12Tables = [..._portableV11Tables, ..._mediaTables];
const _wallpaperTables = [
  'wallpaper_choices',
  'wallpaper_settings',
  'wallpaper_rules',
  'visual_preferences'
];
const _portableV13Tables = [..._portableV12Tables, ..._wallpaperTables];
const _realItemTables = ['real_items', 'real_item_uses'];
const _portableV14Tables = [..._portableV13Tables, ..._realItemTables];
const _realItemNoteTables = ['real_item_use_note_links'];
const _portableV15Tables = [..._portableV14Tables, ..._realItemNoteTables];
// daily_event_open_guard is intentionally local installation state only.
const _dailyEventTables = ['daily_event_settings', 'daily_event_rolls'];
const _portableV16Tables = [..._portableV15Tables, ..._dailyEventTables];
const _skillTemplateTables = ['skill_template_links'];
const _portableV17Tables = [..._portableV16Tables, ..._skillTemplateTables];
const _noteAttachmentTables = ['note_attachments', 'note_labels'];
const _tables = [..._portableV17Tables, ..._noteAttachmentTables];

List<String> _tablesForSchema(int version) => [
      for (final table in _tables)
        if (version >= _schemaAdded[table]!) table
    ];

const currentPortableVersion = 18;

const backupIntervals = [1, 3, 7];
const maxBackupBytes = 64 * 1024 * 1024;

const _schemaAdded = {
  'notes': 3,
  'activities': 3,
  'completions': 3,
  'pauses': 3,
  'measures': 3,
  'focus': 3,
  'profile_entries': 4,
  'projects': 5,
  'project_steps': 5,
  'workout_entries': 6,
  'project_boss': 7,
  'purchases': 8,
  'room': 9,
  'completion_changes': 10,
  'project_step_links': 11,
  'project_step_history': 11,
  'user_profile': 12,
  'user_profile_fields': 12,
  'reminder_rules': 12,
  'reminder_settings': 12,
  'completion_details': 13,
  'completion_change_details': 13,
  'activity_revisions': 14,
  'activity_occurrence_overrides': 14,
  'activity_schedule_changes': 14,
  'note_metadata': 15,
  'measure_metadata': 15,
  'character_cycles': 16,
  'progress_tags': 16,
  'character_baselines': 16,
  'character_archive': 16,
  'cycle_purchases': 16,
  'cycle_room': 16,
  'activity_families': 16,
  'activity_reward_modes': 16,
  'revision_reward_modes': 16,
  'cycle_cutoffs': 17,
  'reward_sources': 17,
  'activity_source_details': 17,
  'source_tags': 17,
  'completion_source_links': 17,
  'activity_day_claims': 17,
  'focus_source_links': 17,
  'measure_source_links': 17,
  'measure_day_claims': 17,
  'project_reward_ranks': 17,
  'project_source_links': 17,
  'project_source_details': 17,
  'reward_ledger': 17,
  'project_boss_images': 18,
  'project_victory_details': 18,
  'project_step_victory_names': 18,
  'workout_metadata': 18,
  'workout_fields': 18,
  'calendar_moods': 19,
  'calendar_mood_emotions': 19,
  'calendar_events': 19,
  'media_assets': 20,
  'sound_packs': 20,
  'sound_pack_rules': 20,
  'sound_preferences': 20,
  'wallpaper_choices': 21,
  'wallpaper_settings': 21,
  'wallpaper_rules': 21,
  'visual_preferences': 21,
  'real_items': 22,
  'real_item_uses': 22,
  'real_item_use_note_links': 23,
  'daily_event_settings': 24,
  'daily_event_rolls': 24,
  'skill_template_links': 25,
  'note_attachments': 26,
  'note_labels': 26,
};

Future<void> _checkDatabase(DatabaseExecutor db, String schema) async {
  final result = await db.rawQuery('PRAGMA $schema.quick_check');
  if (result.length != 1 ||
      result.single.values.single != 'ok' ||
      (await db.rawQuery('PRAGMA $schema.foreign_key_check')).isNotEmpty) {
    throw const FormatException('Проверка целостности базы не пройдена.');
  }
}

Future<void> _inScratch(Future<void> Function(Transaction) action) async {
  final scratch = await openDatabase(inMemoryDatabasePath,
      singleInstance: false,
      version: journalSchemaVersion,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: createJournalSchema);
  try {
    await scratch.transaction((tx) async {
      // Schema creation may seed a pending character. Validate against
      // the snapshot alone, just like an actual replacement.
      for (final name in _tables.reversed) {
        await tx.delete(name);
      }
      await action(tx);
      await _checkDatabase(tx, 'main');
    });
  } finally {
    await scratch.close();
  }
}

const _dateColumns = {
  'day',
  'start_day',
  'end_day',
  'note_day',
  'offer_day',
  'since',
  'until_day',
  'deadline',
  'won_on',
  'old_day',
  'new_day',
  'effective_day',
  'original_day',
  'closed_day',
  'event_day',
  'first_day',
  'last_day'
};

bool _canonicalDay(String value) {
  if (value.length != 10) return false;
  final date = DateTime.tryParse('${value}T00:00:00Z');
  return date != null && dayKey(date) == value;
}

void _checkDomain(String table, Map<String, Object?> row) {
  if (table == 'note_labels') {
    final canonical = normalizedRewardName(row['label'] as String);
    if (canonical.isEmpty || row['canonical_label'] != canonical) {
      throw const FormatException('Неверная или пустая метка заметки.');
    }
  }
  if (table == 'real_items' && (row['title'] as String).trim().isEmpty) {
    throw const FormatException('Укажите название реальной вещи.');
  }
  if (table == 'calendar_events' && (row['title'] as String).trim().isEmpty) {
    throw const FormatException('Событие календаря должно иметь название.');
  }
  if (table == 'character_archive') {
    final snapshot = row['snapshot_json'] as String;
    if (jsonDecode(snapshot) is! Map ||
        sha256.convert(utf8.encode(snapshot)).toString() !=
            row['snapshot_sha256']) {
      throw const FormatException(
          'Неверная контрольная сумма архива персонажа.');
    }
  }
  for (final key in [
    'created_at',
    'updated_at',
    'started_at',
    'closed_at',
    'archived_at',
    'confirmed_at',
    'purchased_at',
    'recorded_at',
    'rolled_at',
    'decided_at',
    'changed_at',
    'started',
    'ends'
  ]) {
    final value = row[key];
    if (value != null &&
        (value is! int ||
            value < -8640000000000000 ||
            value > 8640000000000000)) {
      throw const FormatException('Недопустимое фактическое время записи.');
    }
  }
  for (final name in _dateColumns) {
    final value = row[name];
    if (value == null) continue;
    if (table == 'reminder_rules' &&
        name == 'day' &&
        row['repeat'] == 1 &&
        value == '') {
      continue;
    }
    if (value is! String || !_canonicalDay(value)) {
      throw const FormatException('Неверная дата в копии.');
    }
  }
  if (['activities', 'completion_details', 'completion_change_details']
          .contains(table) &&
      (!ranks.contains(row['rank']) ||
          (row['habit'] != 0 && row['habit'] != 1))) {
    throw const FormatException('Неверные поля дела.');
  }
  if (table == 'activity_revisions' && !ranks.contains(row['rank'])) {
    throw const FormatException('Неверный ранг в истории расписания.');
  }
  if (table == 'measures' &&
      (!['water', 'sleep', 'steps'].contains(row['kind']) ||
          (row['amount'] as int) < 0)) {
    throw const FormatException('Неверная запись дневного показателя.');
  }
  if (table == 'focus' &&
      ((row['active'] != 0 && row['active'] != 1) ||
          (row['ends'] as int) <= (row['started'] as int))) {
    throw const FormatException('Неверная запись таймера.');
  }
}

Future<void> _insertCheckedRows(Transaction tx, String table,
    List<Map<String, Object?>> columns, Iterable<Object?> rows) async {
  final batch = tx.batch();
  var count = 0;
  for (final value in rows) {
    if (value is! Map<String, dynamic> || value.length != columns.length) {
      throw const FormatException('Неверный состав записи.');
    }
    final row = Map<String, Object?>.of(value);
    for (final column in columns) {
      final key = column['name'] as String;
      final field = row[key];
      final valid = switch (field) {
        null => column['notnull'] == 0 && column['pk'] == 0,
        int() => column['type'] == 'INTEGER' || column['type'] == 'REAL',
        double() => column['type'] == 'REAL' && field.isFinite,
        String() => column['type'] == 'TEXT',
        _ => false,
      };
      if (!row.containsKey(key) || !valid) {
        throw const FormatException('Неверное поле записи.');
      }
    }
    _checkDomain(table, row);
    if (table == 'user_profile' &&
        !await isValidAvatar(row['avatar_base64'] as String)) {
      throw const FormatException('Неверный формат аватара.');
    }
    if (table == 'project_boss_images' &&
        !await isValidBossImage(row['image_base64'] as String)) {
      throw const FormatException('Неверный формат изображения босса.');
    }
    if (table == 'media_assets') {
      await validateMediaRow(row);
    }
    batch.insert(table, row);
    count++;
  }
  if (count > 0) await batch.commit(noResult: true);
}

// A field name is a human label, not two distinct fields because of
// case or extra whitespace (including Cyrillic). Validate across pages.
Future<void> _checkWorkoutFieldLabels(
    DatabaseExecutor db, String schema) async {
  int? current;
  final labels = <String>{};
  final rows = await db.rawQuery(
      'SELECT entry_id,name,value FROM $schema.workout_fields ORDER BY entry_id,name');
  for (final row in rows) {
    final id = row['entry_id'] as int;
    if (current != id) {
      labels.clear();
      current = id;
    }
    final name = normalizedRewardName(row['name'] as String);
    if (name.isEmpty ||
        !labels.add(name) ||
        (row['value'] as String).trim().isEmpty) {
      throw const FormatException('Повторяющееся или пустое поле тренировки.');
    }
  }
}

Future<void> _checkCalendarMoodContents(
    DatabaseExecutor db, String schema) async {
  final rows = await db.rawQuery('''
    SELECT m.custom_text FROM $schema.calendar_moods m
    WHERE m.level IS NULL AND NOT EXISTS (
      SELECT 1 FROM $schema.calendar_mood_emotions e WHERE e.day=m.day)
  ''');
  if (rows.any((row) => (row['custom_text'] as String).trim().isEmpty)) {
    throw const FormatException('Пустая запись настроения в копии журнала.');
  }
}

Future<void> _loadPortable(Transaction tx, Map<String, dynamic> tables) async {
  for (final table in _tables) {
    final columns = await tx.rawQuery('PRAGMA table_info($table)');
    final rows = (tables[table] as List).cast<Object?>();
    for (var offset = 0; offset < rows.length; offset += 256) {
      await _insertCheckedRows(tx, table, columns,
          rows.getRange(offset, (offset + 256).clamp(0, rows.length).toInt()));
    }
  }
  await backfillLegacyCompletionDetails(tx);
  await backfillLegacyActivityRevisions(tx);
  await backfillLegacyEntryMetadata(tx);
  await backfillLegacyWorkoutMetadata(tx);
  await _checkWorkoutFieldLabels(tx, 'main');
  await _checkCalendarMoodContents(tx, 'main');
  await checkMediaSettingsIn(tx, schema: 'main');
  await checkWallpaperSettingsIn(tx, schema: 'main');
  await ensureCharacterFoundation(tx);
  await checkSkillTemplateLinksIn(tx);
  await backfillHistoricalRewardSources(tx);
}

Future<void> _markRestored(Transaction tx, [String schema = 'main']) =>
    tx.execute("INSERT OR REPLACE INTO $schema.reminder_meta(key,value) "
        "VALUES ('legacy_migrated','1'),('reset_needed','1')");

class _DigestSink implements Sink<Digest> {
  late Digest digest;
  @override
  void add(Digest value) => digest = value;
  @override
  void close() {}
}

Future<String> _snapshotDigest(
    Transaction source, int slot, int version, int created,
    {Transaction? scratch}) async {
  final output = _DigestSink();
  final sink = sha256.startChunkedConversion(output);
  void append(Object value) => sink.add(utf8.encode('${jsonEncode(value)}\n'));
  append([slot, version, created]);
  for (final table in _tablesForSchema(version)) {
    final snapshot = '${table}_$slot';
    final columns = await source.rawQuery('PRAGMA main.table_info($snapshot)');
    final expected = await source.rawQuery('PRAGMA journal.table_info($table)');
    final names = columns.map((c) => c['name']).toList();
    final required = expected.map((c) => c['name']).toList();
    if (names.isEmpty || names.join('\u0000') != required.join('\u0000')) {
      throw const FormatException(
          'Неполная или несовместимая локальная копия.');
    }
    append([table, names]);
    int? after;
    // The version is part of the hash. Preserve the original 256-row
    // grouping for v20 and older; new media rows may be many MiB each.
    final pageSize = version >= 21 && table == 'media_assets' ? 1 : 256;
    while (true) {
      final page = await source.rawQuery(
          'SELECT rowid AS __snapshot_rowid, * FROM main.$snapshot '
          '${after == null ? "" : "WHERE rowid>? "}ORDER BY rowid LIMIT $pageSize',
          after == null ? null : [after]);
      if (page.isEmpty) break;
      after = page.last['__snapshot_rowid'] as int;
      append([
        for (final row in page)
          [row['__snapshot_rowid'], for (final name in names) row[name]]
      ]);
      if (scratch != null) {
        final data = page.map(
            (row) => Map<String, Object?>.of(row)..remove('__snapshot_rowid'));
        await _insertCheckedRows(scratch, table, expected, data);
      }
    }
  }
  sink.close();
  return output.digest.toString();
}

typedef _Snapshot = ({int slot, int version, int created, String? digest});

Future<_Snapshot> _readSnapshot(Transaction tx, DateTime created) async {
  final copies = await tx.query('copies',
      where: 'created=?', whereArgs: [created.millisecondsSinceEpoch]);
  final current =
      Sqflite.firstIntValue(await tx.rawQuery('PRAGMA journal.user_version'));
  final copy = copies.singleOrNull;
  final version = copy?['version'];
  final slot = copy?['slot'];
  final digest = copy?['sha256'];
  if (version is! int ||
      version < 3 ||
      version > journalSchemaVersion ||
      current != journalSchemaVersion ||
      (slot != 0 && slot != 1)) {
    throw StateError('Копия недоступна для текущей версии журнала.');
  }
  if ((digest != null &&
          (digest is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest))) ||
      (version >= 12 && digest == null)) {
    throw const FormatException(
        'Контрольная сумма локальной копии отсутствует.');
  }
  return (
    slot: slot as int,
    version: version,
    created: created.millisecondsSinceEpoch,
    digest: digest as String?
  );
}

Future<void> _validateSnapshot(Transaction tx, _Snapshot snapshot) async {
  await _checkDatabase(tx, 'main');
  await _inScratch((scratch) async {
    final actual = await _snapshotDigest(
        tx, snapshot.slot, snapshot.version, snapshot.created,
        scratch: scratch);
    if (snapshot.digest != null && actual != snapshot.digest) {
      throw const FormatException(
          'Контрольная сумма локальной копии не совпала.');
    }
    await backfillLegacyCompletionDetails(scratch);
    await backfillLegacyActivityRevisions(scratch);
    await backfillLegacyEntryMetadata(scratch);
    await backfillLegacyWorkoutMetadata(scratch);
    await _checkWorkoutFieldLabels(scratch, 'main');
    await _checkCalendarMoodContents(scratch, 'main');
    await checkMediaSettingsIn(scratch, schema: 'main');
    await checkWallpaperSettingsIn(scratch, schema: 'main');
    await ensureCharacterFoundation(scratch);
    await checkSkillTemplateLinksIn(scratch);
    await backfillHistoricalRewardSources(scratch);
  });
}

Future<void> validateLocalBackup(DateTime created) async {
  final db = await _openBackups();
  await db.transaction((tx) async {
    await _validateSnapshot(tx, await _readSnapshot(tx, created));
  });
}

/// Measure the complete prospective JSON envelope, not just the new
/// files. Rows are encoded one at a time so the guard need not construct
/// another full portable copy in memory. Maximum timestamp precision
/// leaves enough room for a later export's UTC creation timestamp.
Future<void> assertPortableBudgetIn(DatabaseExecutor tx,
    {int limit = maxBackupBytes}) async {
  if (limit <= 0 || limit > maxBackupBytes) {
    throw ArgumentError.value(limit, 'limit');
  }
  var size = utf8
      .encode(jsonEncode({
        'payload': {
          'format': '21-journal',
          'version': currentPortableVersion,
          'created': DateTime.utc(2000, 1, 1, 0, 0, 0, 0, 1).toIso8601String(),
          'tables': <String, Object?>{}
        },
        'sha256': List.filled(64, '0').join()
      }))
      .length;
  void add(int count) {
    size += count;
    if (size > limit) {
      throw const FormatException(
          'Полная переносимая копия с новым медиа превысит 64 МиБ. Освободите место в медиатеке.');
    }
  }

  for (var i = 0; i < _tables.length; i++) {
    final name = _tables[i];
    add(utf8.encode(jsonEncode(name)).length +
        3 +
        (i == 0 ? 0 : 1)); // key, colon, [] and comma
    final pageSize = [
      'media_assets',
      'notes',
      'character_archive',
      'project_boss_images'
    ].contains(name)
        ? 1
        : 64;
    int? last;
    var first = true;
    while (true) {
      final page = await tx.rawQuery(
          'SELECT rowid AS _size_rowid,* FROM $name '
          '${last == null ? '' : 'WHERE rowid>? '}ORDER BY rowid LIMIT $pageSize',
          last == null ? [] : [last]);
      for (final row in page) {
        final data = Map<String, Object?>.of(row)..remove('_size_rowid');
        add(utf8.encode(jsonEncode(data)).length + (first ? 0 : 1));
        first = false;
      }
      if (page.length < pageSize) break;
      last = page.last['_size_rowid'] as int;
    }
  }
}

Future<Uint8List> exportJournal() async {
  final db = await openJournal();
  final tables = await db.transaction((tx) async {
    await _checkDatabase(tx, 'main');
    return {for (final name in _tables) name: await tx.query(name)};
  });
  final payload = {
    'format': '21-journal',
    'version': currentPortableVersion,
    'created': DateTime.now().toUtc().toIso8601String(),
    'tables': tables,
  };
  final bytes = utf8.encode(jsonEncode({
    'payload': payload,
    'sha256': sha256.convert(utf8.encode(jsonEncode(payload))).toString(),
  }));
  if (bytes.length > maxBackupBytes) {
    throw const FormatException('Размер копии превышает 64 МиБ.');
  }
  return bytes;
}

class JournalBackup {
  final DateTime created;
  final Map<String, dynamic> _tablesByName;
  JournalBackup._(this.created, this._tablesByName);

  int get noteCount => (_tablesByName['notes'] as List).length;

  factory JournalBackup.read(Uint8List bytes) {
    if (bytes.length > maxBackupBytes) {
      throw const FormatException('Размер копии превышает 64 МиБ.');
    }
    final document = jsonDecode(utf8.decode(bytes));
    if (document is Map && document['format'] == 'archive/category-export') {
      throw const FormatException(
          'Это экспорт выбранных категорий, не полная резервная копия журнала.');
    }
    if (document is! Map || document['payload'] is! Map<String, dynamic>) {
      throw const FormatException('Выберите копию журнала «21».');
    }
    final payload = document['payload'] as Map<String, dynamic>;
    final version = payload['version'];
    if (payload['format'] != '21-journal' ||
        version is! int ||
        version < 1 ||
        version > currentPortableVersion) {
      throw const FormatException('Формат копии не поддерживается.');
    }
    if (sha256.convert(utf8.encode(jsonEncode(payload))).toString() !=
        document['sha256']) {
      throw const FormatException('Контрольная сумма копии не совпала.');
    }
    final created = DateTime.tryParse(payload['created'].toString());
    final tables = payload['tables'];
    final expected = switch (version) {
      1 => _portableV1Tables,
      2 => _portableV2Tables,
      3 => _portableV3Tables,
      4 => _portableV4Tables,
      5 => _portableV5Tables,
      6 => _portableV6Tables,
      7 => _portableV7Tables,
      8 => _portableV8Tables,
      9 => _portableV9Tables,
      10 => _portableV10Tables,
      11 => _portableV11Tables,
      12 => _portableV12Tables,
      13 => _portableV13Tables,
      14 => _portableV14Tables,
      15 => _portableV15Tables,
      16 => _portableV16Tables,
      17 => _portableV17Tables,
      _ => _tables,
    };
    if (created == null ||
        tables is! Map<String, dynamic> ||
        tables.length != expected.length ||
        !expected.every((t) => tables[t] is List)) {
      throw const FormatException('Неполная копия журнала.');
    }
    return JournalBackup._(created.toLocal(), {
      for (final name in _tables) name: tables[name] ?? const [],
    });
  }

  Future<void>? _verified;
  Future<void> validate() =>
      _verified ??= _inScratch((tx) => _loadPortable(tx, _tablesByName));

  Future<void> restore() async {
    await validate();
    final db = await openJournal();
    await db.transaction((tx) async {
      for (final name in _tables.reversed) {
        await tx.delete(name);
      }
      await _loadPortable(tx, _tablesByName);
      await _checkDatabase(tx, 'main');
      await _markRestored(tx);
    });
  }
}

Future<Database> _openBackups() async {
  final journal = await openJournal();
  return openDatabase('app21-backups.db', version: 2, onConfigure: (db) async {
    await db.execute('PRAGMA foreign_keys = ON');
    await db.execute('ATTACH DATABASE ? AS journal', [journal.path]);
  }, onCreate: (db, _) async {
    await db.execute('CREATE TABLE settings(days INTEGER NOT NULL)');
    await db.insert('settings', {'days': 1});
    await db.execute('CREATE TABLE copies(slot INTEGER PRIMARY KEY, '
        'created INTEGER NOT NULL, version INTEGER NOT NULL, sha256 TEXT)');
  }, onUpgrade: (db, oldVersion, _) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE copies ADD COLUMN sha256 TEXT');
    }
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

Future<bool> backupIfDue({DateTime? at, bool manual = false}) async {
  final db = await _openBackups();
  return db.transaction((tx) async {
    final now = (at ?? DateTime.now()).millisecondsSinceEpoch;
    final days = (await tx.query('settings')).single['days'] as int;
    final last = (await tx.query('copies', orderBy: 'created DESC', limit: 1))
        .firstOrNull;
    if (!manual &&
        last != null &&
        now - (last['created'] as int) < Duration(days: days).inMilliseconds) {
      return false;
    }
    final hasEntries = _tables.map((t) => t == 'character_cycles'
        ? "EXISTS(SELECT 1 FROM journal.character_cycles WHERE status!='pending')"
        : 'EXISTS(SELECT 1 FROM journal.$t)');
    if (Sqflite.firstIntValue(
            await tx.rawQuery('SELECT ${hasEntries.join(' OR ')}')) ==
        0) {
      return false;
    }
    await _checkDatabase(tx, 'journal');
    final slot = switch (last) {
      null => 0,
      {'slot': int index, 'created': final created} when created == now =>
        index,
      _ => 1 - (last['slot'] as int),
    };
    for (final table in _tables) {
      await tx.execute('DROP TABLE IF EXISTS main.${table}_$slot');
      await tx.execute(
          'CREATE TABLE main.${table}_$slot AS SELECT * FROM journal.$table');
    }
    final version = Sqflite.firstIntValue(
        await tx.rawQuery('PRAGMA journal.user_version'))!;
    final digest = await _snapshotDigest(tx, slot, version, now);
    await tx.insert('copies',
        {'slot': slot, 'created': now, 'version': version, 'sha256': digest},
        conflictAlgorithm: ConflictAlgorithm.replace);
    await _checkDatabase(tx, 'main');
    return true;
  });
}

Future<void> restoreBackup(DateTime created) async {
  final db = await _openBackups();
  await db.transaction((tx) async {
    final snapshot = await _readSnapshot(tx, created);
    await _validateSnapshot(tx, snapshot);
    for (final table in _tables.reversed) {
      await tx.execute('DELETE FROM journal.$table');
    }
    for (final table in _tablesForSchema(snapshot.version)) {
      await tx.execute(
          'INSERT INTO journal.$table SELECT * FROM main.${table}_${snapshot.slot}');
    }
    await backfillLegacyCompletionDetails(tx, schema: 'journal');
    await backfillLegacyActivityRevisions(tx, schema: 'journal');
    await backfillLegacyEntryMetadata(tx, schema: 'journal');
    await backfillLegacyWorkoutMetadata(tx, schema: 'journal');
    await _checkWorkoutFieldLabels(tx, 'journal');
    await _checkCalendarMoodContents(tx, 'journal');
    await checkMediaSettingsIn(tx, schema: 'journal');
    await checkWallpaperSettingsIn(tx, schema: 'journal');
    await ensureCharacterFoundation(tx, schema: 'journal');
    await checkSkillTemplateLinksIn(tx, schema: 'journal');
    await backfillHistoricalRewardSources(tx, schema: 'journal');
    await _checkDatabase(tx, 'journal');
    await _markRestored(tx, 'journal');
  });
}
