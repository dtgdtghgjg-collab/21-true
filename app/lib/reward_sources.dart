import 'package:sqflite/sqflite.dart';

import 'balance_rules.dart';
import 'journal.dart' show normalizedRewardName, ranks;

typedef _Owner = ({int? id, String rule});
const _Owner _history = (id: null, rule: 'history');

String _mode(String rank, int reward) =>
    ranks.contains(rank) && reward == ranks.indexOf(rank) + 1
        ? 'rank'
        : 'manual';

Future<Map<String, Object?>?> _one(DatabaseExecutor db, String sql,
        [List<Object?> args = const []]) async =>
    (await db.rawQuery(sql, args)).firstOrNull;

Future<_Owner> _ownerFromId(DatabaseExecutor db, String schema, int? id) async {
  if (id == null) return _history;
  final row = await _one(
      db, 'SELECT rule_version FROM $schema.character_cycles WHERE id=?', [id]);
  if (row == null) throw StateError('Reward owner absent');
  return (id: id, rule: row['rule_version'] as String);
}

_Owner _earlier(_Owner a, _Owner b) {
  if (a.id == null || b.id == null) return _history;
  return a.id! <= b.id! ? a : b;
}

Future<bool> hasActiveSlowCycle(DatabaseExecutor db) async {
  if (await _one(db,
              "SELECT name FROM sqlite_master WHERE type='table' AND name='character_cycles'") ==
          null ||
      await _one(db,
              "SELECT name FROM sqlite_master WHERE type='table' AND name='reward_sources'") ==
          null) {
    return false;
  }
  return await _one(db,
          "SELECT id FROM character_cycles WHERE status='active' AND rule_version='slow_v2'") !=
      null;
}

Future<_Owner> _historicalOwner(DatabaseExecutor db, String schema, String day,
    {bool migration = false}) async {
  if (migration) {
    // Everything that predates activation stays legacy/history, including
    // explicitly stored future entries; do not back-credit a slow cycle.
    final legacy = await _one(
        db,
        "SELECT id FROM $schema.character_cycles "
        "WHERE rule_version='legacy_v1' ORDER BY id DESC LIMIT 1");
    if (legacy != null) return (id: legacy['id'] as int, rule: 'legacy_v1');
  }
  final prior = await _one(
      db,
      "SELECT id,rule_version FROM $schema.character_cycles "
      "WHERE status='archived' AND (start_day IS NULL OR start_day<=?) "
      "AND closed_day>=? ORDER BY id DESC LIMIT 1",
      [day, day]);
  return prior == null
      ? _history
      : (id: prior['id'] as int, rule: prior['rule_version'] as String);
}

Future<_Owner> _candidateOwner(DatabaseExecutor db, String schema, String day,
    {int? eventMinute, int? focusStarted, bool historical = false}) async {
  if (historical) return _historicalOwner(db, schema, day, migration: true);
  final cycle = await _one(
      db,
      "SELECT c.id,c.rule_version,c.start_day,c.started_at,k.start_minute "
      "FROM $schema.character_cycles c LEFT JOIN $schema.cycle_cutoffs k ON k.cycle_id=c.id "
      "WHERE c.status='active'");
  if (cycle == null) return _history;
  final owner = (id: cycle['id'] as int, rule: cycle['rule_version'] as String);
  if (owner.rule == 'legacy_v1') return owner;
  final start = cycle['start_day'] as String,
      started = cycle['started_at'] as int;
  final minute = cycle['start_minute'] as int?;
  if (day.compareTo(start) < 0 ||
      (focusStarted != null && focusStarted < started) ||
      (day == start &&
          eventMinute != null &&
          (minute == null || eventMinute < minute))) {
    return _historicalOwner(db, schema, day);
  }
  return owner;
}

Future<int> _newSource(DatabaseExecutor db, String schema, _Owner owner,
        String kind, String day, int? createdAt,
        {required bool active, int? previous}) =>
    db.rawInsert(
        'INSERT INTO $schema.reward_sources'
        '(cycle_id,kind,rule_version,original_day,event_day,created_at,active,previous_source_id)'
        ' VALUES (?,?,?,?,?,?,?,?)',
        [
          owner.id,
          kind,
          owner.rule,
          day,
          day,
          createdAt,
          active ? 1 : 0,
          previous
        ]);

Future<Map<String, Object?>?> _activityClaim(
        DatabaseExecutor db, String schema, int activityId, String day) =>
    _one(
        db,
        'SELECT owner_cycle_id,last_source_id FROM $schema.activity_day_claims WHERE activity_id=? AND day=?',
        [activityId, day]);

Future<Map<String, Object?>?> _measureClaim(
        DatabaseExecutor db, String schema, String kind, String day) =>
    _one(
        db,
        'SELECT owner_cycle_id,last_source_id FROM $schema.measure_day_claims WHERE kind=? AND day=?',
        [kind, day]);

Future<_Owner> _claimedOwner(DatabaseExecutor db, String schema,
        Map<String, Object?>? claim, _Owner candidate) async =>
    claim == null
        ? candidate
        : _earlier(
            await _ownerFromId(db, schema, claim['owner_cycle_id'] as int?),
            candidate);

Future<void> _writeActivityClaim(DatabaseExecutor db, String schema, int id,
    String day, _Owner owner, int source) async {
  final old = await _activityClaim(db, schema, id, day);
  final sticky = await _claimedOwner(db, schema, old, owner);
  if (old == null) {
    await db.rawInsert(
        'INSERT INTO $schema.activity_day_claims(activity_id,day,owner_cycle_id,last_source_id)'
        ' VALUES(?,?,?,?)',
        [id, day, sticky.id, source]);
  } else {
    await db.rawUpdate(
        'UPDATE $schema.activity_day_claims SET owner_cycle_id=?,last_source_id=?'
        ' WHERE activity_id=? AND day=?',
        [sticky.id, source, id, day]);
  }
}

Future<void> _writeMeasureClaim(DatabaseExecutor db, String schema, String kind,
    String day, _Owner owner, int source) async {
  final old = await _measureClaim(db, schema, kind, day);
  final sticky = await _claimedOwner(db, schema, old, owner);
  if (old == null) {
    await db.rawInsert(
        'INSERT INTO $schema.measure_day_claims(kind,day,owner_cycle_id,last_source_id)'
        ' VALUES(?,?,?,?)',
        [kind, day, sticky.id, source]);
  } else {
    await db.rawUpdate(
        'UPDATE $schema.measure_day_claims SET owner_cycle_id=?,last_source_id=?'
        ' WHERE kind=? AND day=?',
        [sticky.id, source, kind, day]);
  }
}

Future<int> _tagId(
    DatabaseExecutor db, String schema, String kind, String name) async {
  final canonical = normalizedRewardName(name);
  final existing = await _one(
      db,
      'SELECT id FROM $schema.progress_tags '
      'WHERE kind=? AND canonical_name=? '
      'ORDER BY CASE WHEN display_name=? OR profile_name=? THEN 0 ELSE 1 END,id LIMIT 1',
      [kind, canonical, name, name]);
  if (existing != null) return existing['id'] as int;
  final profiles = await db.rawQuery(
      'SELECT name FROM $schema.profile_entries WHERE kind=? ORDER BY name',
      [kind]);
  final profile = profiles
      .where((p) => normalizedRewardName(p['name'] as String) == canonical)
      .firstOrNull;
  final profileName = profile?['name'] as String?;
  final key = profileName == null
      ? 'free/$kind/${Uri.encodeComponent(canonical)}'
      : 'profile/$kind/${Uri.encodeComponent(profileName)}';
  return db.rawInsert(
      'INSERT INTO $schema.progress_tags(kind,stable_key,canonical_name,display_name,profile_name)'
      ' VALUES(?,?,?,?,?)',
      [kind, key, canonical, profileName ?? name, profileName]);
}

Future<void> _tags(DatabaseExecutor db, String schema, int source,
    Map<String, Object?> row) async {
  for (final field in ['traits', 'skills']) {
    final kind = field == 'traits' ? 'trait' : 'skill';
    final names = (row[field] as String)
        .split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty);
    for (final name in names) {
      final tag = await _tagId(db, schema, kind, name);
      await db.rawInsert(
          'INSERT OR IGNORE INTO $schema.source_tags(source_id,tag_id) VALUES(?,?)',
          [source, tag]);
    }
  }
}

Future<String> _family(
    DatabaseExecutor db, String schema, int activityId) async {
  final old = await _one(
      db,
      'SELECT family_key FROM $schema.activity_families WHERE activity_id=?',
      [activityId]);
  if (old != null) return old['family_key'] as String;
  final row = await _one(
      db, 'SELECT title FROM $schema.activities WHERE id=?', [activityId]);
  final normalized = normalizedRewardName(row!['title'] as String);
  final family = normalized.isEmpty ? 'legacy-empty-$activityId' : normalized;
  await db.rawInsert(
      'INSERT INTO $schema.activity_families(activity_id,family_key,provenance)'
      " VALUES(?,?,'inferred')",
      [activityId, family]);
  return family;
}

Future<String> _activityMode(DatabaseExecutor db, String schema, int id,
    String day, String rank, int reward,
    {required bool historical}) async {
  if (historical) return _mode(rank, reward);
  final revision = await _one(
      db,
      'SELECT m.mode FROM $schema.activity_revisions r '
      'LEFT JOIN $schema.revision_reward_modes m ON m.revision_id=r.id '
      'WHERE r.activity_id=? AND (r.effective_day IS NULL OR r.effective_day<=?) '
      'ORDER BY r.effective_day DESC,r.id DESC LIMIT 1',
      [id, day]);
  if (revision?['mode'] != null) return revision!['mode'] as String;
  final current = await _one(
      db,
      'SELECT mode FROM $schema.activity_reward_modes WHERE activity_id=?',
      [id]);
  return current?['mode'] as String? ?? _mode(rank, reward);
}

Future<int> _saveActivitySource(
    DatabaseExecutor db,
    String schema,
    int id,
    String day,
    Map<String, Object?> row,
    _Owner owner,
    Map<String, Object?>? claim,
    {required bool historical,
    required bool active}) async {
  final rank = row['rank'] as String, reward = row['reward'] as int;
  final mode = await _activityMode(db, schema, id, day, rank, reward,
      historical: historical);
  final base = owner.rule == 'slow_v2' && mode == 'rank' && ranks.contains(rank)
      ? rankReward(rank)
      : reward;
  final awardable = owner.rule == 'slow_v2' &&
      active &&
      ranks.contains(rank) &&
      (mode == 'rank' || (base >= 0 && base <= maxManualReward));
  final source = await _newSource(
      db, schema, owner, 'activity', day, row['created_at'] as int?,
      active: active, previous: claim?['last_source_id'] as int?);
  await db.rawInsert(
      'INSERT INTO $schema.activity_source_details'
      '(source_id,activity_id,family_key,title,habit,rank,reward_mode,base_xp,awardable,provenance)'
      ' VALUES(?,?,?,?,?,?,?,?,?,?)',
      [
        source,
        id,
        await _family(db, schema, id),
        row['title'],
        row['habit'],
        rank,
        mode,
        base,
        awardable ? 1 : 0,
        row['provenance'] ?? 'legacy_estimate'
      ]);
  await _tags(db, schema, source, row);
  await _writeActivityClaim(db, schema, id, day, owner, source);
  if (active) {
    await db.rawInsert(
        'INSERT INTO $schema.completion_source_links(activity_id,day,source_id)'
        ' VALUES(?,?,?)',
        [id, day, source]);
  }
  return source;
}

Future<int> _bindCompletion(
    DatabaseExecutor db, String schema, int id, String day,
    {bool historical = false}) async {
  final link = await _one(
      db,
      'SELECT source_id FROM $schema.completion_source_links WHERE activity_id=? AND day=?',
      [id, day]);
  if (link != null) return link['source_id'] as int;
  final row = await _one(
      db,
      'SELECT d.* FROM $schema.completion_details d WHERE d.activity_id=? AND d.day=?',
      [id, day]);
  if (row == null) throw StateError('Completion snapshot absent');
  final claim = await _activityClaim(db, schema, id, day);
  final candidate = await _candidateOwner(db, schema, day,
      eventMinute: row['event_minute'] as int?, historical: historical);
  final owner = await _claimedOwner(db, schema, claim, candidate);
  return _saveActivitySource(db, schema, id, day, row, owner, claim,
      historical: historical, active: true);
}

Future<int> bindCompletionSource(
    DatabaseExecutor tx, int activityId, String day,
    {DateTime? at}) async {
  final existing = await _one(
      tx,
      'SELECT source_id FROM completion_source_links WHERE activity_id=? AND day=?',
      [activityId, day]);
  if (existing != null) return existing['source_id'] as int;
  final source = await _bindCompletion(tx, 'main', activityId, day);
  final detail = await _one(
      tx,
      'SELECT s.rule_version,d.base_xp,d.reward_mode FROM reward_sources s '
      'JOIN activity_source_details d ON d.source_id=s.id WHERE s.id=?',
      [source]);
  // Only a newly inserted completion is adjusted to its captured rank-mode
  // base. Older completion snapshots are never rewritten.
  if (detail?['rule_version'] == 'slow_v2' &&
      detail?['reward_mode'] == 'rank') {
    await tx.rawUpdate(
        'UPDATE completion_details SET reward=? WHERE activity_id=? AND day=?',
        [detail!['base_xp'], activityId, day]);
  }
  return source;
}

Future<int> bindHistoricalCompletionSource(
        DatabaseExecutor tx, int activityId, String day) =>
    _bindCompletion(tx, 'main', activityId, day, historical: true);

Future<void> deactivateCompletionSource(
    DatabaseExecutor tx, int activityId, String day) async {
  await tx.rawUpdate(
      'UPDATE reward_sources SET active=0 WHERE id=('
      'SELECT source_id FROM completion_source_links WHERE activity_id=? AND day=?)',
      [activityId, day]);
}

// Call after the raw completion primary key and its detail have moved.
Future<void> moveCompletionSource(
    DatabaseExecutor tx, int activityId, String from, String to) async {
  if (from == to) return;
  final row = await _one(
      tx,
      'SELECT s.id,s.cycle_id,s.rule_version,d.event_minute '
      'FROM completion_source_links l JOIN reward_sources s ON s.id=l.source_id '
      'JOIN completion_details d ON d.activity_id=l.activity_id AND d.day=l.day '
      'WHERE l.activity_id=? AND l.day=?',
      [activityId, to]);
  if (row == null) return;
  final pinned =
      (id: row['cycle_id'] as int?, rule: row['rule_version'] as String);
  final candidate = await _candidateOwner(tx, 'main', to,
      eventMinute: row['event_minute'] as int?);
  await _writeActivityClaim(tx, 'main', activityId, to,
      _earlier(pinned, candidate), row['id'] as int);
  await tx.rawUpdate(
      'UPDATE reward_sources SET event_day=? WHERE id=?', [to, row['id']]);
}

Future<int> _bindFocus(DatabaseExecutor db, String schema, int focusId,
    {bool historical = false}) async {
  final link = await _one(
      db,
      'SELECT source_id FROM $schema.focus_source_links WHERE focus_id=?',
      [focusId]);
  if (link != null) return link['source_id'] as int;
  final f = await _one(
      db, 'SELECT day,started FROM $schema.focus WHERE id=?', [focusId]);
  if (f == null) throw StateError('Focus absent');
  final day = f['day'] as String, started = f['started'] as int;
  final owner = await _candidateOwner(db, schema, day,
      focusStarted: started, historical: historical);
  final source =
      await _newSource(db, schema, owner, 'focus', day, started, active: true);
  await db.rawInsert(
      'INSERT INTO $schema.focus_source_links(focus_id,source_id) VALUES(?,?)',
      [focusId, source]);
  return source;
}

Future<int> bindFocusSource(DatabaseExecutor tx, int focusId, {DateTime? at}) =>
    _bindFocus(tx, 'main', focusId);

Future<void> deactivateFocusSource(DatabaseExecutor tx, int focusId,
    {DateTime? at}) async {
  await tx.rawUpdate(
      'UPDATE reward_sources SET active=0 WHERE id=(SELECT source_id FROM focus_source_links WHERE focus_id=?)',
      [focusId]);
}

Future<int> _bindMeasure(
    DatabaseExecutor db, String schema, String kind, String day,
    {bool historical = false}) async {
  final link = await _one(
      db,
      'SELECT source_id FROM $schema.measure_source_links WHERE kind=? AND day=?',
      [kind, day]);
  if (link != null) return link['source_id'] as int;
  final row = await _one(
      db,
      'SELECT m.kind,m.day,d.created_at FROM $schema.measures m '
      'LEFT JOIN $schema.measure_metadata d ON d.kind=m.kind AND d.day=m.day '
      'WHERE m.kind=? AND m.day=?',
      [kind, day]);
  if (row == null) throw StateError('Measure absent');
  final claim = await _measureClaim(db, schema, kind, day);
  final owner = await _claimedOwner(db, schema, claim,
      await _candidateOwner(db, schema, day, historical: historical));
  final source = await _newSource(
      db, schema, owner, 'measure', day, row['created_at'] as int?,
      active: true, previous: claim?['last_source_id'] as int?);
  await db.rawInsert(
      'INSERT INTO $schema.measure_source_links(kind,day,source_id) VALUES(?,?,?)',
      [kind, day, source]);
  await _writeMeasureClaim(db, schema, kind, day, owner, source);
  return source;
}

Future<int> bindMeasureSource(DatabaseExecutor tx, String kind, String day,
        {DateTime? at}) =>
    _bindMeasure(tx, 'main', kind, day);

Future<int> bindHistoricalMeasureSource(
        DatabaseExecutor tx, String kind, String day) =>
    _bindMeasure(tx, 'main', kind, day, historical: true);

Future<void> deactivateMeasureSource(
    DatabaseExecutor tx, String kind, String day,
    {DateTime? at}) async {
  await tx.rawUpdate(
      'UPDATE reward_sources SET active=0 WHERE id=(SELECT source_id '
      'FROM measure_source_links WHERE kind=? AND day=?)',
      [kind, day]);
}

Future<int> _bindBoss(DatabaseExecutor db, String schema, int projectId,
    {String? rank, DateTime? at, bool historical = false}) async {
  final link = await _one(
      db,
      'SELECT source_id FROM $schema.project_source_links WHERE project_id=?',
      [projectId]);
  if (link != null) return link['source_id'] as int;
  final p = await _one(
      db, 'SELECT title,won_on FROM $schema.projects WHERE id=?', [projectId]);
  if (p == null || p['won_on'] == null) {
    throw StateError('Victory not confirmed');
  }
  final day = p['won_on'] as String;
  final owner = await _candidateOwner(db, schema, day, historical: historical);
  final configured = (await _one(
      db,
      'SELECT rank FROM $schema.project_reward_ranks WHERE project_id=?',
      [projectId]))?['rank'] as String?;
  if (!historical && rank != null && configured != rank) {
    throw StateError('Boss rank changed; confirm it again');
  }
  final selected = rank ?? configured;
  final xp = selected == null || !ranks.contains(selected)
      ? null
      : rankReward(selected);
  final valid = xp != null;
  if (!historical && owner.rule == 'slow_v2' && !valid) {
    throw StateError('Choose a boss rank first');
  }
  final source = await _newSource(db, schema, owner, 'boss', day,
      historical ? null : (at ?? DateTime.now()).millisecondsSinceEpoch,
      active: true);
  await db.rawInsert(
      'INSERT INTO $schema.project_source_details(source_id,project_id,title,rank,base_xp,awardable)'
      ' VALUES(?,?,?,?,?,?)',
      [
        source,
        projectId,
        p['title'],
        selected,
        xp,
        owner.rule == 'slow_v2' && valid ? 1 : 0
      ]);
  await db.rawInsert(
      'INSERT INTO $schema.project_source_links(project_id,source_id) VALUES(?,?)',
      [projectId, source]);
  return source;
}

Future<int> bindBossSource(DatabaseExecutor tx, int projectId, String rank,
        {DateTime? at}) =>
    _bindBoss(tx, 'main', projectId, rank: rank, at: at);

// Migration and pre-cutoff archive preparation. Never grant slow-cycle XP
// merely because older rows, including canceled marks, lack a binding.
Future<void> backfillHistoricalRewardSources(DatabaseExecutor db,
    {String schema = 'main'}) async {
  // A legacy edit/move may have occurred before live owner hooks were
  // installed. Keep its original identity and remember every date it occupied.
  final moved = await db.rawQuery(
      'SELECT s.id,s.cycle_id,s.event_day,l.activity_id,l.day '
      'FROM $schema.completion_source_links l JOIN $schema.reward_sources s ON s.id=l.source_id '
      "WHERE s.rule_version!='slow_v2' AND s.event_day<>l.day");
  for (final row in moved) {
    final owner = await _ownerFromId(db, schema, row['cycle_id'] as int?);
    await _writeActivityClaim(db, schema, row['activity_id'] as int,
        row['day'] as String, owner, row['id'] as int);
    await db.rawUpdate(
        'UPDATE $schema.reward_sources SET event_day=? WHERE id=?',
        [row['day'], row['id']]);
  }
  await db.rawUpdate(
      'UPDATE $schema.reward_sources SET active=0 WHERE active=1 AND ('
      "(kind='activity' AND NOT EXISTS(SELECT 1 FROM $schema.completion_source_links l WHERE l.source_id=$schema.reward_sources.id)) OR "
      "(kind='focus' AND NOT EXISTS(SELECT 1 FROM $schema.focus_source_links l WHERE l.source_id=$schema.reward_sources.id)) OR "
      "(kind='measure' AND NOT EXISTS(SELECT 1 FROM $schema.measure_source_links l WHERE l.source_id=$schema.reward_sources.id)) OR "
      "(kind='boss' AND NOT EXISTS(SELECT 1 FROM $schema.project_source_links l WHERE l.source_id=$schema.reward_sources.id)))");

  for (final c in await db.rawQuery(
      'SELECT c.activity_id,c.day FROM $schema.completions c '
      'LEFT JOIN $schema.completion_source_links l ON l.activity_id=c.activity_id AND l.day=c.day '
      'WHERE l.source_id IS NULL ORDER BY c.day,c.activity_id')) {
    await _bindCompletion(
        db, schema, c['activity_id'] as int, c['day'] as String,
        historical: true);
  }
  final history = await db.rawQuery('SELECT c.activity_id,c.old_day,c.new_day,'
      'COALESCE(d.title,a.title) AS title,COALESCE(d.habit,a.habit) AS habit,'
      'COALESCE(d.rank,a.rank) AS rank,COALESCE(d.reward,a.reward) AS reward,'
      'COALESCE(d.traits,a.traits) AS traits,COALESCE(d.skills,a.skills) AS skills,'
      'd.created_at,COALESCE(d.provenance,\'legacy_estimate\') AS provenance '
      'FROM $schema.completion_changes c JOIN $schema.activities a ON a.id=c.activity_id '
      'LEFT JOIN $schema.completion_change_details d ON d.change_id=c.id ORDER BY c.id');
  for (final event in history) {
    final id = event['activity_id'] as int;
    for (final day in {event['old_day'] as String?, event['new_day'] as String?}
        .whereType<String>()) {
      if (await _activityClaim(db, schema, id, day) != null) continue;
      final owner = await _historicalOwner(db, schema, day, migration: true);
      await _saveActivitySource(db, schema, id, day, event, owner, null,
          historical: true, active: false);
    }
  }
  for (final f in await db.rawQuery(
      'SELECT f.id FROM $schema.focus f LEFT JOIN $schema.focus_source_links l ON l.focus_id=f.id WHERE l.source_id IS NULL ORDER BY f.id')) {
    await _bindFocus(db, schema, f['id'] as int, historical: true);
  }
  for (final m in await db.rawQuery(
      'SELECT m.kind,m.day FROM $schema.measures m LEFT JOIN $schema.measure_source_links l ON l.kind=m.kind AND l.day=m.day WHERE l.source_id IS NULL ORDER BY m.day,m.kind')) {
    await _bindMeasure(db, schema, m['kind'] as String, m['day'] as String,
        historical: true);
  }
  for (final p in await db.rawQuery(
      'SELECT p.id FROM $schema.projects p LEFT JOIN $schema.project_source_links l ON l.project_id=p.id WHERE p.won_on IS NOT NULL AND l.source_id IS NULL ORDER BY p.id')) {
    await _bindBoss(db, schema, p['id'] as int, historical: true);
  }
}
