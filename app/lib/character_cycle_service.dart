import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'legacy_archive.dart';
import 'reward_sources.dart';
import 'slow_progress.dart';

class CharacterCycleProblem implements Exception {
  const CharacterCycleProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

class TraitBaselineChoice {
  const TraitBaselineChoice(
      this.tagId, this.name, this.group, this.priorBaseline);
  final int tagId, priorBaseline;
  final String name, group;
  Map<String, Object?> toJson() => {
        'tagId': tagId,
        'name': name,
        'group': group,
        'priorBaseline': priorBaseline
      };
}

class TraitSnapshot {
  TraitSnapshot(Map<String, dynamic> value)
      : tagId = value['tagId'] as int?,
        name = value['name'] as String,
        group = value['group'] as String,
        baseline = value['baseline'] as int,
        trainingXp = value['trainingXp'] as int,
        displayedValue = value['displayedValue'] as int;
  final int? tagId;
  final String name, group;
  final int baseline, trainingXp, displayedValue;
}

class SkillSnapshot {
  SkillSnapshot(Map<String, dynamic> value)
      : tagId = value['tagId'] as int?,
        name = value['name'] as String,
        group = value['group'] as String,
        parent = value['parent'] as String?,
        xp = value['xp'] as int,
        tier = value['tier'] as String;
  final int? tagId;
  final String name, group, tier;
  final String? parent;
  final int xp;
}

class AchievementSnapshot {
  AchievementSnapshot(Map<String, dynamic> value)
      : key = value['key'] as String,
        title = value['title'] as String,
        day = value['day'] as String;
  final String key, title, day;
}

class InventorySnapshot {
  InventorySnapshot(Map<String, dynamic> value)
      : itemKey = value['itemKey'] as String,
        title = value['title'] as String,
        rarity = value['rarity'] as String?,
        day = value['day'] as String?,
        price = value['price'] as int?;
  final String itemKey, title;
  final String? rarity, day;
  final int? price;
}

class RoomSnapshot {
  RoomSnapshot(Map<String, dynamic> value)
      : slot = value['slot'] as int,
        itemKey = value['itemKey'] as String,
        itemName =
            (value['name'] ?? value['itemName'] ?? value['itemKey']) as String;
  final int slot;
  final String itemKey, itemName;
}

DateTime? _timestamp(Object? value) => value == null
    ? null
    : DateTime.fromMillisecondsSinceEpoch(value as int, isUtc: true);

List<T> _rows<T>(Object? value, T Function(Map<String, dynamic>) decode) =>
    List<T>.unmodifiable((value as List)
        .map((r) => decode(Map<String, dynamic>.from(r as Map))));

class CharacterSnapshot {
  CharacterSnapshot.fromMap(Map<String, Object?> value, {bool preview = false})
      : cycleId = value['cycleId'] as int,
        ruleVersion = switch (value['ruleVersion']) {
          1 => 'legacy_v1',
          2 => 'slow_v2',
          String v => v,
          _ => throw const CharacterCycleProblem('Неверная версия персонажа.')
        },
        startedAt = _timestamp(value['startedAt']),
        closedAt = preview ? null : _timestamp(value['closedAt']),
        closedDay = preview ? null : value['closedDay'] as String?,
        xp = value['xp'] as int,
        level = value['level'] as int,
        rank = value['rank'] as String,
        levelXp = value['levelXp'] as int,
        xpForNextLevel = value['xpForNextLevel'] as int,
        earnedPesetas = value['pesetasEarned'] as int,
        spentPesetas = value['pesetasSpent'] as int,
        spendablePesetas = value['pesetasSpendable'] as int,
        pesetaDeficit = value['pesetaDeficit'] as int,
        earnedIsotret = value['isotretEarned'] as int,
        spendableIsotret = value['isotretSpendable'] as int,
        activities = value['activities'] as int,
        goals = value['goals'] as int,
        sessions = value['sessions'] as int,
        streak = value['streak'] as int,
        traits = _rows(value['traits'], TraitSnapshot.new),
        skills = _rows(value['skills'], SkillSnapshot.new),
        achievements = _rows(value['achievements'], AchievementSnapshot.new),
        inventory = _rows(value['inventory'], InventorySnapshot.new),
        room = _rows(value['room'], RoomSnapshot.new),
        data = Map<String, Object?>.unmodifiable(value);
  final int cycleId,
      xp,
      level,
      levelXp,
      xpForNextLevel,
      earnedPesetas,
      spentPesetas,
      spendablePesetas,
      pesetaDeficit,
      earnedIsotret,
      spendableIsotret,
      activities,
      goals,
      sessions,
      streak;
  final String ruleVersion, rank;
  final DateTime? startedAt, closedAt;
  final String? closedDay;
  final List<TraitSnapshot> traits;
  final List<SkillSnapshot> skills;
  final List<AchievementSnapshot> achievements;
  final List<InventorySnapshot> inventory;
  final List<RoomSnapshot> room;
  final Map<String, Object?> data;
}

class CharacterState {
  const CharacterState(
      {required this.current,
      required this.expectedCycleId,
      required this.archived,
      required this.baselineChoices,
      required this.previewToken,
      required this.needsCreation,
      required this.willArchiveCurrent,
      required this.canStartNew});
  final CharacterSnapshot? current;
  final int? expectedCycleId;
  final List<CharacterSnapshot> archived;
  final List<TraitBaselineChoice> baselineChoices;
  final String previewToken;
  final bool needsCreation, willArchiveCurrent, canStartNew;
}

DateTime _now(DateTime? at) => (at ?? DateTime.now()).toLocal();

Future<Map<String, Object?>> _currentCycle(DatabaseExecutor tx) async =>
    (await tx.rawQuery(
            "SELECT * FROM character_cycles WHERE status IN('pending','active')"))
        .single;

Future<bool> _hasLegacyFacts(DatabaseExecutor tx) async =>
    Sqflite.firstIntValue(await tx.rawQuery("""
    SELECT EXISTS(SELECT 1 FROM completions)
      OR EXISTS(SELECT 1 FROM completion_changes)
      OR EXISTS(SELECT 1 FROM focus)
      OR EXISTS(SELECT 1 FROM measures)
      OR EXISTS(SELECT 1 FROM projects WHERE won_on IS NOT NULL)
      OR EXISTS(SELECT 1 FROM purchases)
      OR EXISTS(SELECT 1 FROM room)
  """)) == 1;

Future<List<TraitBaselineChoice>> _baselineChoices(
        DatabaseExecutor tx, int id) async =>
    (await tx.rawQuery("""
    SELECT t.id,p.name,p.group_name,
      CASE WHEN c.rule_version='slow_v2' AND c.status='active'
      THEN COALESCE(b.value,p.baseline) ELSE p.baseline END AS baseline
    FROM profile_entries p JOIN progress_tags t
      ON t.kind=p.kind AND t.profile_name=p.name
    LEFT JOIN character_baselines b ON b.tag_id=t.id AND b.cycle_id=?
    JOIN character_cycles c ON c.id=?
    WHERE p.kind='trait' ORDER BY p.group_name,p.name,t.id
  """, [id, id]))
        .map((r) => TraitBaselineChoice(r['id'] as int, r['name'] as String,
            r['group_name'] as String, r['baseline'] as int))
        .toList(growable: false);

Future<CharacterSnapshot> _readArchive(
    DatabaseExecutor tx, Map<String, Object?> cycle) async {
  final id = cycle['id'] as int;
  final rows =
      await tx.query('character_archive', where: 'cycle_id=?', whereArgs: [id]);
  if (rows.length != 1) {
    throw const CharacterCycleProblem('Архив персонажа не найден.');
  }
  final row = rows.single, json = row['snapshot_json'] as String;
  if (row['format_version'] != 1 ||
      sha256.convert(utf8.encode(json)).toString() != row['snapshot_sha256']) {
    throw const CharacterCycleProblem('Нарушена целостность архива персонажа.');
  }
  try {
    final map = Map<String, Object?>.from(jsonDecode(json) as Map);
    final snapshot = CharacterSnapshot.fromMap(map);
    if (map['format'] != '21-character-archive' ||
        map['version'] != 1 ||
        snapshot.cycleId != id ||
        snapshot.ruleVersion != cycle['rule_version'] ||
        map['closedAt'] != cycle['closed_at'] ||
        map['closedDay'] != cycle['closed_day'] ||
        map['startedAt'] != cycle['started_at']) {
      throw const CharacterCycleProblem('Архив не соответствует персонажу.');
    }
    return snapshot;
  } on CharacterCycleProblem {
    rethrow;
  } catch (_) {
    throw const CharacterCycleProblem('Неверный формат архива персонажа.');
  }
}

/// Read the owned cycle inside the caller's transaction.
Future<CharacterSnapshot> readCycleSnapshotIn(DatabaseExecutor tx, int cycleId,
    {DateTime? at}) async {
  final rows =
      await tx.query('character_cycles', where: 'id=?', whereArgs: [cycleId]);
  if (rows.isEmpty) throw const CharacterCycleProblem('Персонаж не найден.');
  final cycle = rows.single;
  if (cycle['status'] == 'archived') return _readArchive(tx, cycle);
  if (cycle['status'] == 'pending') {
    throw const CharacterCycleProblem('Сначала создайте персонажа.');
  }
  final now = _now(at);
  final snapshot = cycle['rule_version'] == 'slow_v2'
      ? await buildSlowCycleSnapshotIn(tx, cycleId: cycleId, at: now)
      : await buildLegacyArchiveSnapshot(tx,
          cycleId: cycleId,
          closedAt: now,
          startedAt: _timestamp(cycle['started_at']));
  return CharacterSnapshot.fromMap(snapshot, preview: true);
}

class _DigestSink implements Sink<Digest> {
  Digest? digest;
  @override
  void add(Digest data) {
    digest = data;
  }

  @override
  void close() {}
}

// Hash exact game facts and profile/schedule definitions, not just XP.
// Pages avoid constructing a second in-memory copy of the journal.
Future<String> _previewToken(DatabaseExecutor tx, Map<String, Object?> cycle,
    DateTime now, Map<String, Object?>? preview) async {
  final digest = _DigestSink();
  final sink = sha256.startChunkedConversion(digest);
  void add(Object? value) => sink.add(utf8.encode('${jsonEncode(value)}\n'));
  add(dayKey(now));
  add(cycle);
  if (preview != null) {
    add(Map.of(preview)..remove('closedAt'));
  }
  for (final table in const [
    'character_cycles',
    'character_archive',
    'character_baselines',
    'cycle_purchases',
    'cycle_room',
    'cycle_cutoffs',
    'progress_tags',
    'profile_entries',
    'user_profile',
    'user_profile_fields',
    'activities',
    'activity_revisions',
    'activity_families',
    'activity_reward_modes',
    'revision_reward_modes',
    'activity_occurrence_overrides',
    'activity_schedule_changes',
    'pauses',
    'completions',
    'completion_details',
    'completion_changes',
    'completion_change_details',
    'focus',
    'measures',
    'measure_metadata',
    'projects',
    'project_steps',
    'project_boss',
    'project_step_links',
    'project_step_history',
    'project_reward_ranks',
    'purchases',
    'room',
    'reward_sources',
    'activity_source_details',
    'source_tags',
    'completion_source_links',
    'activity_day_claims',
    'focus_source_links',
    'measure_source_links',
    'measure_day_claims',
    'project_source_links',
    'project_source_details',
    'reward_ledger'
  ]) {
    add(table);
    int? last;
    while (true) {
      final rows = await tx.rawQuery(
          'SELECT rowid AS _preview_rowid,* FROM $table '
          '${last == null ? '' : 'WHERE rowid>? '}ORDER BY rowid LIMIT 256',
          last == null ? [] : [last]);
      for (final row in rows) {
        add(row);
      }
      if (rows.length < 256) break;
      last = rows.last['_preview_rowid'] as int;
    }
  }
  sink.close();
  return digest.digest!.toString();
}

Future<CharacterState> readCharacterStateIn(DatabaseExecutor tx,
    {DateTime? at}) async {
  final now = _now(at);
  await ensureCharacterFoundation(tx);
  final cycle = await _currentCycle(tx), id = cycle['id'] as int;
  final legacy = cycle['rule_version'] == 'legacy_v1';
  final pending = cycle['status'] == 'pending';
  final canStart = legacy || pending;
  final archive = legacy || (pending && await _hasLegacyFacts(tx));
  final closed = await tx.query('character_cycles',
      where: "status='archived'", orderBy: 'id DESC');
  final archives = <CharacterSnapshot>[];
  for (final c in closed) {
    archives.add(await _readArchive(tx, c));
  }
  final preview = archive
      ? await buildLegacyArchiveSnapshot(tx,
          cycleId: id,
          closedAt: now,
          startedAt: _timestamp(cycle['started_at']))
      : null;
  return CharacterState(
      current: preview != null
          ? CharacterSnapshot.fromMap(preview, preview: true)
          : pending
              ? null
              : await readCycleSnapshotIn(tx, id, at: now),
      expectedCycleId: id,
      archived: List.unmodifiable(archives),
      baselineChoices: List.unmodifiable(await _baselineChoices(tx, id)),
      previewToken:
          canStart ? await _previewToken(tx, cycle, now, preview) : '',
      needsCreation: pending,
      willArchiveCurrent: archive,
      canStartNew: canStart);
}

Future<CharacterState> readCharacterState({DateTime? at}) async {
  final db = await openJournal();
  return db.transaction((tx) => readCharacterStateIn(tx, at: at));
}

/// Record a new configured tag after the caller inserted profile_entries.
Future<int> registerProfileTagIn(
    DatabaseExecutor tx, String kind, String name, int baseline) async {
  if (!['trait', 'skill'].contains(kind) || baseline < 0 || baseline > 100) {
    throw const CharacterCycleProblem('Неверная начальная характеристика.');
  }
  await ensureCharacterFoundation(tx);
  final tag = (await tx.query('progress_tags',
          columns: ['id'],
          where: 'kind=? AND profile_name=?',
          whereArgs: [kind, name]))
      .single['id'] as int;
  if (kind == 'trait') {
    await tx.rawInsert(
        "INSERT OR IGNORE INTO character_baselines(cycle_id,tag_id,value) "
        "SELECT id,?,? FROM character_cycles WHERE status='active'",
        [tag, baseline]);
  }
  return tag;
}

Future<void> _closeLegacy(
    DatabaseExecutor tx, Map<String, Object?> cycle, DateTime now) async {
  final id = cycle['id'] as int;
  if (cycle['status'] == 'pending') {
    await tx.update(
        'character_cycles', {'rule_version': 'legacy_v1', 'status': 'active'},
        where: 'id=?', whereArgs: [id]);
  }
  // Capture the latest legacy inventory and baseline originals. Neither
  // purchase/room originals nor completed/factual journal rows are changed.
  await tx.delete('cycle_purchases', where: 'cycle_id=?', whereArgs: [id]);
  await tx.delete('cycle_room', where: 'cycle_id=?', whereArgs: [id]);
  await tx.delete('character_baselines', where: 'cycle_id=?', whereArgs: [id]);
  await tx.rawInsert(
      'INSERT INTO cycle_purchases(cycle_id,item,day,price) SELECT ?,item,day,price FROM purchases',
      [id]);
  await tx.rawInsert(
      'INSERT INTO cycle_room(cycle_id,slot,item) SELECT ?,slot,item FROM room',
      [id]);
  await tx.rawInsert(
      "INSERT INTO character_baselines(cycle_id,tag_id,value) "
      "SELECT ?,t.id,p.baseline FROM progress_tags t JOIN profile_entries p "
      "ON t.kind=p.kind AND t.profile_name=p.name WHERE t.kind='trait'",
      [id]);
  // Reserve facts created after migration before a slow cycle exists.
  await backfillHistoricalRewardSources(tx);
  final snapshot = await buildLegacyArchiveSnapshot(tx,
      cycleId: id, closedAt: now, startedAt: _timestamp(cycle['started_at']));
  final json = jsonEncode(snapshot);
  await tx.update(
      'character_cycles',
      {
        'status': 'archived',
        'closed_at': now.millisecondsSinceEpoch,
        'closed_day': dayKey(now)
      },
      where: 'id=?',
      whereArgs: [id]);
  await tx.insert('character_archive', {
    'cycle_id': id,
    'format_version': 1,
    'snapshot_json': json,
    'snapshot_sha256': sha256.convert(utf8.encode(json)).toString()
  });
}

/// Only the first explicit migration/creation is available.
Future<int> startNewCharacterIn(Transaction tx,
    {required int? expectedCycleId,
    required String previewToken,
    required Map<int, int> baselines,
    DateTime? at}) async {
  final now = _now(at);
  final state = await readCharacterStateIn(tx, at: now);
  if (!state.canStartNew) {
    throw const CharacterCycleProblem('Новый персонаж уже создан.');
  }
  if (state.expectedCycleId != expectedCycleId ||
      state.previewToken != previewToken) {
    throw const CharacterCycleProblem(
        'Данные изменились. Откройте новое предварительное подтверждение.');
  }
  final expected = state.baselineChoices.map((b) => b.tagId).toSet();
  if (baselines.length != expected.length ||
      !expected.containsAll(baselines.keys) ||
      baselines.values.any((value) => value < 0 || value > 100)) {
    throw const CharacterCycleProblem(
        'Задайте все начальные характеристики от 0 до 100.');
  }
  final cycle = await _currentCycle(tx);
  final start = {
    'rule_version': 'slow_v2',
    'status': 'active',
    'started_at': now.millisecondsSinceEpoch,
    'start_day': dayKey(now)
  };
  final int id;
  if (state.willArchiveCurrent) {
    await _closeLegacy(tx, cycle, now);
    id = await tx.insert('character_cycles', start);
  } else {
    await backfillHistoricalRewardSources(tx);
    id = cycle['id'] as int;
    await tx.update('character_cycles', start, where: 'id=?', whereArgs: [id]);
  }
  await tx.insert('cycle_cutoffs',
      {'cycle_id': id, 'start_minute': now.hour * 60 + now.minute});
  for (final entry in baselines.entries) {
    await tx.insert('character_baselines',
        {'cycle_id': id, 'tag_id': entry.key, 'value': entry.value});
  }
  for (final table in [
    'reward_ledger',
    'reward_sources',
    'cycle_purchases',
    'cycle_room'
  ]) {
    if (Sqflite.firstIntValue(await tx
            .rawQuery('SELECT COUNT(*) FROM $table WHERE cycle_id=?', [id])) !=
        0) {
      throw const CharacterCycleProblem(
          'Новый персонаж не пуст. Создание отменено.');
    }
  }
  return id;
}

Future<int> startNewCharacter(
    {required int? expectedCycleId,
    required String previewToken,
    required Map<int, int> baselines,
    DateTime? at}) async {
  final db = await openJournal();
  return db.transaction((tx) => startNewCharacterIn(tx,
      expectedCycleId: expectedCycleId,
      previewToken: previewToken,
      baselines: baselines,
      at: at));
}
