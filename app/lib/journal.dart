import 'package:sqflite/sqflite.dart';

import 'balance_rules.dart';
import 'reward_sources.dart';
import 'reward_reconciliation.dart';
import 'award_receipt.dart';

const ranks = ['F', 'E', 'D', 'C', 'B', 'A', 'S', 'SS', 'SSS', 'R'];

String dayKey(DateTime day) => day.toIso8601String().split('T').first;

Future<void> addActivities(Database db) async {
  await db.execute("""
    CREATE TABLE activities (
      id INTEGER PRIMARY KEY,
      title TEXT NOT NULL,
      habit INTEGER NOT NULL,
      start_day TEXT NOT NULL,
      interval_days INTEGER NOT NULL CHECK(interval_days > 0)
    )
  """);
  await db.execute("""
    CREATE TABLE completions (
      activity_id INTEGER NOT NULL REFERENCES activities(id),
      day TEXT NOT NULL,
      PRIMARY KEY(activity_id, day)
    )
  """);
}

Future<void> extendActivities(Database db) async {
  await db.execute(
      """ALTER TABLE activities ADD COLUMN priority INTEGER NOT NULL DEFAULT 1""");
  await db.execute(
      """ALTER TABLE activities ADD COLUMN symbol TEXT NOT NULL DEFAULT '✓'""");
  await db.execute(
      """ALTER TABLE activities ADD COLUMN rank TEXT NOT NULL DEFAULT 'F'""");
  await db.execute(
      """ALTER TABLE activities ADD COLUMN reward INTEGER NOT NULL DEFAULT 1 CHECK(reward >= 0)""");
  await db.execute(
      """ALTER TABLE activities ADD COLUMN traits TEXT NOT NULL DEFAULT ''""");
  await db.execute(
      """ALTER TABLE activities ADD COLUMN skills TEXT NOT NULL DEFAULT ''""");
  await db.execute("""ALTER TABLE activities ADD COLUMN minutes INTEGER""");
  await db.execute("""ALTER TABLE activities ADD COLUMN offer_day TEXT""");
  await db
      .execute("""CREATE UNIQUE INDEX one_offer ON activities(offer_day)""");
  await db.execute(
      """CREATE TABLE pauses(activity_id INTEGER NOT NULL REFERENCES activities(id),
    since TEXT NOT NULL, until_day TEXT, PRIMARY KEY(activity_id,since))""");
  await db
      .execute("""CREATE TABLE measures(kind TEXT NOT NULL, day TEXT NOT NULL,
    amount INTEGER NOT NULL, goal INTEGER NOT NULL CHECK(goal > 0), PRIMARY KEY(kind,day))""");
  await db
      .execute("""CREATE TABLE focus(id INTEGER PRIMARY KEY, task TEXT NOT NULL,
    started INTEGER NOT NULL, ends INTEGER NOT NULL, day TEXT NOT NULL, active INTEGER NOT NULL)""");
  await db.execute(
      """CREATE UNIQUE INDEX one_timer ON focus(active) WHERE active=1""");
}

Future<void> addProfile(Database db) => db.execute("""
    CREATE TABLE profile_entries (
      kind TEXT NOT NULL CHECK(kind IN ('trait','skill')),
      name TEXT NOT NULL, group_name TEXT NOT NULL, parent_skill TEXT,
      baseline INTEGER NOT NULL CHECK(baseline BETWEEN 0 AND 100),
      PRIMARY KEY(kind,name)
    )
  """);

Future<void> addProjects(Database db) async {
  await db.execute("""CREATE TABLE projects (
    id INTEGER PRIMARY KEY, title TEXT NOT NULL, deadline TEXT NOT NULL,
    won_on TEXT, memory TEXT NOT NULL DEFAULT '')""");
  await db.execute("""CREATE TABLE project_steps (
    id INTEGER PRIMARY KEY, project_id INTEGER NOT NULL REFERENCES projects(id),
    title TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0 CHECK(done IN (0,1)))""");
}

Future<void> addWorkouts(Database db) async {
  await db.execute("""CREATE TABLE workout_entries(
    id INTEGER PRIMARY KEY, day TEXT NOT NULL, exercise TEXT NOT NULL,
    sets INTEGER NOT NULL CHECK(sets > 0), reps INTEGER NOT NULL CHECK(reps > 0),
    weight_kg REAL CHECK(weight_kg IS NULL OR weight_kg > 0))""");
  await db.execute("""CREATE INDEX workouts_by_day ON workout_entries(day)""");
}

Future<void> addBossDetails(Database db) =>
    db.execute("""CREATE TABLE project_boss(
  project_id INTEGER PRIMARY KEY REFERENCES projects(id), emblem TEXT NOT NULL,
  story TEXT NOT NULL, challenge TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0 CHECK(done IN(0,1)))""");

Future<void> addPurchases(Database db) => db.execute("""CREATE TABLE purchases(
  item TEXT PRIMARY KEY, day TEXT NOT NULL, price INTEGER NOT NULL CHECK(price>0))""");

Future<void> addRoom(Database db) => db.execute("""CREATE TABLE room(
  slot INTEGER PRIMARY KEY CHECK(slot=1), item TEXT NOT NULL)""");

Future<void> addCompletionChanges(Database db) async {
  await db.execute("""CREATE TABLE completion_changes(
    id INTEGER PRIMARY KEY, activity_id INTEGER NOT NULL REFERENCES activities(id),
    recorded_at INTEGER NOT NULL, old_day TEXT, new_day TEXT,
    CHECK(old_day IS NOT NULL OR new_day IS NOT NULL))""");
  await db.execute("""CREATE INDEX changes_by_activity
    ON completion_changes(activity_id,id)""");
}

const journalSchemaVersion = 26;

Future<void> addProjectCalendar(Database db) async {
  await db.execute("""CREATE TABLE project_step_links(
    step_id INTEGER PRIMARY KEY REFERENCES project_steps(id) ON DELETE CASCADE,
    activity_id INTEGER NOT NULL REFERENCES activities(id),
    day TEXT NOT NULL)""");
  await db.execute(
      """CREATE INDEX project_step_links_by_day ON project_step_links(day)""");
  await db.execute("""CREATE TABLE project_step_history(
    step_id INTEGER PRIMARY KEY REFERENCES project_steps(id) ON DELETE CASCADE,
    day TEXT NOT NULL)""");
  await db.execute(
      """CREATE INDEX project_step_history_by_day ON project_step_history(day)""");
}

Future<void> addStageOneProfileAndReminders(Database db) async {
  await db.execute("""CREATE TABLE user_profile(
    id INTEGER PRIMARY KEY CHECK(id=1),
    first_name TEXT NOT NULL DEFAULT '', last_name TEXT NOT NULL DEFAULT '',
    patronymic TEXT NOT NULL DEFAULT '', avatar_base64 TEXT NOT NULL DEFAULT '')""");
  await db.execute("""CREATE TABLE user_profile_fields(
    id INTEGER PRIMARY KEY, label TEXT NOT NULL, value TEXT NOT NULL)""");
  await db.execute("""CREATE TABLE reminder_rules(
    category TEXT NOT NULL CHECK(category IN ('daily','habit','water','sleep','steps','project')),
    entity_id INTEGER NOT NULL DEFAULT 0 CHECK(entity_id>=0),
    day TEXT NOT NULL, hour INTEGER NOT NULL CHECK(hour BETWEEN 0 AND 23),
    minute INTEGER NOT NULL CHECK(minute BETWEEN 0 AND 59),
    repeat INTEGER NOT NULL CHECK(repeat IN (0,1)),
    PRIMARY KEY(category,entity_id,day),
    CHECK((category IN ('daily','habit','project') AND entity_id>0)
      OR (category IN ('water','sleep','steps') AND entity_id=0)),
    CHECK(repeat=0 OR (category IN ('habit','water','sleep') AND day='')),
    CHECK(repeat=1 OR length(day)=10))""");
  await db.execute("""CREATE TABLE reminder_settings(
    category TEXT PRIMARY KEY CHECK(category IN ('all','daily','habit','water','sleep','steps','project')),
    enabled INTEGER NOT NULL CHECK(enabled IN (0,1)))""");
  await db.execute("""CREATE TABLE reminder_meta(
    key TEXT PRIMARY KEY, value TEXT NOT NULL)""");
}

Future<void> addCompletionDetails(Database db) async {
  await db.execute("""CREATE TABLE completion_details(
    activity_id INTEGER NOT NULL, day TEXT NOT NULL,
    title TEXT NOT NULL, habit INTEGER NOT NULL CHECK(habit IN(0,1)),
    reward INTEGER NOT NULL CHECK(reward>=0), rank TEXT NOT NULL,
    traits TEXT NOT NULL, skills TEXT NOT NULL,
    created_at INTEGER, event_minute INTEGER CHECK(event_minute BETWEEN 0 AND 1439),
    provenance TEXT NOT NULL CHECK(provenance IN ('captured','legacy_estimate')),
    CHECK(provenance!='captured' OR created_at IS NOT NULL),
    PRIMARY KEY(activity_id,day),
    FOREIGN KEY(activity_id,day) REFERENCES completions(activity_id,day)
      ON UPDATE CASCADE ON DELETE CASCADE)""");
  await db.execute("""CREATE TABLE completion_change_details(
    change_id INTEGER PRIMARY KEY REFERENCES completion_changes(id) ON DELETE CASCADE,
    title TEXT NOT NULL, habit INTEGER NOT NULL CHECK(habit IN(0,1)),
    reward INTEGER NOT NULL CHECK(reward>=0), rank TEXT NOT NULL,
    traits TEXT NOT NULL, skills TEXT NOT NULL, created_at INTEGER,
    old_event_minute INTEGER CHECK(old_event_minute BETWEEN 0 AND 1439),
    new_event_minute INTEGER CHECK(new_event_minute BETWEEN 0 AND 1439),
    provenance TEXT NOT NULL CHECK(provenance IN ('captured','legacy_estimate')),
    CHECK(provenance!='captured' OR created_at IS NOT NULL))""");
  await backfillLegacyCompletionDetails(db);
}

// A legacy row's activity definition is the only available estimate.
// Neither an occurrence's actual time nor its creation time can be reconstructed.
Future<void> backfillLegacyCompletionDetails(DatabaseExecutor db,
        {String schema = 'main'}) =>
    db.execute('''
  INSERT INTO $schema.completion_details
    (activity_id,day,title,habit,reward,rank,traits,skills,provenance)
  SELECT c.activity_id,c.day,a.title,a.habit,a.reward,a.rank,a.traits,a.skills,'legacy_estimate'
    FROM $schema.completions c JOIN $schema.activities a ON a.id=c.activity_id
    WHERE NOT EXISTS (SELECT 1 FROM $schema.completion_details d
      WHERE d.activity_id=c.activity_id AND d.day=c.day)
''');

Future<void> addActivityScheduleHistory(Database db) async {
  await db.execute("""CREATE TABLE activity_revisions(
    id INTEGER PRIMARY KEY,
    activity_id INTEGER NOT NULL REFERENCES activities(id),
    effective_day TEXT, recorded_at INTEGER,
    provenance TEXT NOT NULL CHECK(provenance IN ('legacy_baseline','recorded')),
    archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN(0,1)),
    title TEXT NOT NULL, start_day TEXT NOT NULL,
    interval_days INTEGER NOT NULL CHECK(interval_days>0),
    priority INTEGER NOT NULL, symbol TEXT NOT NULL, rank TEXT NOT NULL,
    reward INTEGER NOT NULL CHECK(reward>=0),
    traits TEXT NOT NULL, skills TEXT NOT NULL, minutes INTEGER,
    CHECK((provenance='legacy_baseline' AND effective_day IS NULL AND recorded_at IS NULL)
      OR (provenance='recorded' AND effective_day IS NOT NULL AND recorded_at IS NOT NULL)))""");
  await db.execute("""CREATE INDEX activity_revisions_by_day
    ON activity_revisions(activity_id,effective_day,id)""");
  await db.execute("""CREATE UNIQUE INDEX activity_legacy_baseline
    ON activity_revisions(activity_id) WHERE effective_day IS NULL""");
  await db.execute("""CREATE TABLE activity_occurrence_overrides(
    activity_id INTEGER NOT NULL REFERENCES activities(id),
    original_day TEXT NOT NULL, new_day TEXT NOT NULL,
    changed_at INTEGER NOT NULL,
    PRIMARY KEY(activity_id,original_day),
    UNIQUE(activity_id,new_day), CHECK(original_day<>new_day))""");
  await db.execute("""CREATE TRIGGER activity_overrides_no_overlap_insert
    BEFORE INSERT ON activity_occurrence_overrides
    WHEN EXISTS(SELECT 1 FROM activity_occurrence_overrides
      WHERE activity_id=NEW.activity_id AND
        (original_day=NEW.new_day OR new_day=NEW.original_day))
    BEGIN SELECT RAISE(ABORT,'overlapping occurrence override'); END""");
  await db.execute("""CREATE TRIGGER activity_overrides_no_overlap_update
    BEFORE UPDATE ON activity_occurrence_overrides
    WHEN EXISTS(SELECT 1 FROM activity_occurrence_overrides
      WHERE activity_id=NEW.activity_id AND original_day<>OLD.original_day AND
        (original_day=NEW.new_day OR new_day=NEW.original_day))
    BEGIN SELECT RAISE(ABORT,'overlapping occurrence override'); END""");
  await db.execute("""CREATE TABLE activity_schedule_changes(
    id INTEGER PRIMARY KEY, activity_id INTEGER NOT NULL REFERENCES activities(id),
    kind TEXT NOT NULL CHECK(kind IN('move','pause','resume')),
    original_day TEXT, old_day TEXT, new_day TEXT, recorded_at INTEGER NOT NULL,
    CHECK((kind='move' AND original_day IS NOT NULL AND old_day IS NOT NULL
      AND new_day IS NOT NULL AND old_day<>new_day) OR
      (kind IN('pause','resume') AND original_day IS NULL AND new_day IS NOT NULL)))""");
  await db.execute("""CREATE INDEX schedule_changes_by_activity
    ON activity_schedule_changes(activity_id,id)""");
  await backfillLegacyActivityRevisions(db);
}

Future<void> backfillLegacyActivityRevisions(DatabaseExecutor db,
        {String schema = 'main'}) =>
    db.execute('''
  INSERT INTO $schema.activity_revisions(activity_id,provenance,
    title,start_day,interval_days,priority,symbol,rank,reward,traits,skills,minutes)
  SELECT a.id,'legacy_baseline',a.title,a.start_day,a.interval_days,a.priority,
    a.symbol,a.rank,a.reward,a.traits,a.skills,a.minutes
    FROM $schema.activities a WHERE NOT EXISTS(
      SELECT 1 FROM $schema.activity_revisions r WHERE r.activity_id=a.id)
''');

Future<void> addEntryMetadata(Database db) async {
  await db.execute("""CREATE TABLE note_metadata(
    day TEXT PRIMARY KEY NOT NULL REFERENCES notes(day) ON UPDATE CASCADE ON DELETE CASCADE,
    created_at INTEGER CHECK(created_at BETWEEN -8640000000000000 AND 8640000000000000),
    updated_at INTEGER CHECK(updated_at BETWEEN -8640000000000000 AND 8640000000000000))""");
  await db.execute("""CREATE TABLE measure_metadata(
    kind TEXT NOT NULL, day TEXT NOT NULL,
    created_at INTEGER CHECK(created_at BETWEEN -8640000000000000 AND 8640000000000000),
    updated_at INTEGER CHECK(updated_at BETWEEN -8640000000000000 AND 8640000000000000),
    PRIMARY KEY(kind,day),
    FOREIGN KEY(kind,day) REFERENCES measures(kind,day) ON UPDATE CASCADE ON DELETE CASCADE)""");
  await backfillLegacyEntryMetadata(db);
}

Future<void> backfillLegacyEntryMetadata(DatabaseExecutor db,
    {String schema = 'main'}) async {
  // Historical event dates are known; the dates of writing those events are not.
  await db.execute('''
    INSERT INTO $schema.note_metadata(day)
    SELECT n.day FROM $schema.notes n WHERE NOT EXISTS(
      SELECT 1 FROM $schema.note_metadata m WHERE m.day=n.day)
  ''');
  await db.execute('''
    INSERT INTO $schema.measure_metadata(kind,day)
    SELECT r.kind,r.day FROM $schema.measures r WHERE NOT EXISTS(
      SELECT 1 FROM $schema.measure_metadata m WHERE m.kind=r.kind AND m.day=r.day)
  ''');
}

Future<void> addCharacterFoundation(Database db) async {
  await db.execute("""CREATE TABLE character_cycles(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    rule_version TEXT NOT NULL CHECK(rule_version IN('legacy_v1','slow_v2')),
    status TEXT NOT NULL CHECK(status IN('pending','active','archived')),
    started_at INTEGER,start_day TEXT,closed_at INTEGER,closed_day TEXT,
    CHECK((status='pending' AND rule_version='slow_v2' AND started_at IS NULL
      AND start_day IS NULL AND closed_at IS NULL AND closed_day IS NULL)
      OR (status='active' AND closed_at IS NULL AND closed_day IS NULL
        AND (rule_version='legacy_v1' OR (started_at IS NOT NULL AND start_day IS NOT NULL)))
      OR (status='archived' AND closed_at IS NOT NULL AND closed_day IS NOT NULL
        AND (rule_version='legacy_v1' OR (started_at IS NOT NULL AND start_day IS NOT NULL)))))""");
  await db.execute("""CREATE UNIQUE INDEX one_current_character
    ON character_cycles((1)) WHERE status IN('pending','active')""");
  await db.execute("""CREATE TABLE progress_tags(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    kind TEXT NOT NULL CHECK(kind IN('trait','skill')),
    stable_key TEXT NOT NULL UNIQUE, canonical_name TEXT NOT NULL,
    display_name TEXT NOT NULL, profile_name TEXT,
    UNIQUE(kind,profile_name),
    FOREIGN KEY(kind,profile_name) REFERENCES profile_entries(kind,name)
      ON UPDATE CASCADE)""");
  await db.execute("""CREATE INDEX progress_tags_by_name
    ON progress_tags(kind,canonical_name)""");
  await db.execute("""CREATE TABLE character_baselines(
    cycle_id INTEGER NOT NULL REFERENCES character_cycles(id),
    tag_id INTEGER NOT NULL REFERENCES progress_tags(id),
    value INTEGER NOT NULL CHECK(value BETWEEN 0 AND 100),
    PRIMARY KEY(cycle_id,tag_id))""");
  await db.execute("""CREATE TABLE character_archive(
    cycle_id INTEGER PRIMARY KEY REFERENCES character_cycles(id),
    format_version INTEGER NOT NULL CHECK(format_version=1),
    snapshot_json TEXT NOT NULL, snapshot_sha256 TEXT NOT NULL
      CHECK(length(snapshot_sha256)=64))""");
  await db.execute("""CREATE TRIGGER character_trait_baseline_only
    BEFORE INSERT ON character_baselines
    WHEN NOT EXISTS(SELECT 1 FROM progress_tags t WHERE t.id=NEW.tag_id AND t.kind='trait')
    BEGIN SELECT RAISE(ABORT,'baseline requires trait tag'); END""");
  await db.execute("""CREATE TRIGGER character_archive_closed_only
    BEFORE INSERT ON character_archive
    WHEN NOT EXISTS(SELECT 1 FROM character_cycles c WHERE c.id=NEW.cycle_id AND c.status='archived')
    BEGIN SELECT RAISE(ABORT,'archive requires closed character'); END""");
  await db.execute("""CREATE TRIGGER character_archive_sealed
    BEFORE UPDATE ON character_archive
    BEGIN SELECT RAISE(ABORT,'character archive is sealed'); END""");
  await db.execute("""CREATE TRIGGER closed_character_sealed
    BEFORE UPDATE ON character_cycles WHEN OLD.status='archived'
    BEGIN SELECT RAISE(ABORT,'closed character is sealed'); END""");
  await db.execute("""CREATE TABLE cycle_purchases(
    cycle_id INTEGER NOT NULL REFERENCES character_cycles(id),
    item TEXT NOT NULL, day TEXT NOT NULL, price INTEGER NOT NULL CHECK(price>0),
    purchased_at INTEGER, PRIMARY KEY(cycle_id,item))""");
  await db.execute("""CREATE TABLE cycle_room(
    cycle_id INTEGER NOT NULL REFERENCES character_cycles(id),
    slot INTEGER NOT NULL CHECK(slot>0), item TEXT NOT NULL,
    PRIMARY KEY(cycle_id,slot))""");
  await db.execute("""CREATE TABLE activity_families(
    activity_id INTEGER PRIMARY KEY REFERENCES activities(id) ON DELETE CASCADE,
    family_key TEXT NOT NULL,
    provenance TEXT NOT NULL CHECK(provenance IN('inferred','explicit')))""");
  await db.execute("""CREATE TABLE activity_reward_modes(
    activity_id INTEGER PRIMARY KEY REFERENCES activities(id) ON DELETE CASCADE,
    mode TEXT NOT NULL CHECK(mode IN('rank','manual')),
    provenance TEXT NOT NULL CHECK(provenance IN('inferred','explicit')))""");
  await db.execute("""CREATE TABLE revision_reward_modes(
    revision_id INTEGER PRIMARY KEY REFERENCES activity_revisions(id) ON DELETE CASCADE,
    mode TEXT NOT NULL CHECK(mode IN('rank','manual')),
    provenance TEXT NOT NULL CHECK(provenance IN('inferred','explicit')))""");
  await ensureCharacterFoundation(db);
}

String normalizedRewardName(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String _legacyRewardMode(String rank, int reward) =>
    ranks.contains(rank) && reward == ranks.indexOf(rank) + 1
        ? 'rank'
        : 'manual';

// This is a data migration, not a reset. The old game rows and their
// original numeric rewards remain untouched, and no archive is sealed yet.
Future<void> ensureCharacterFoundation(DatabaseExecutor db,
    {String schema = 'main'}) async {
  final profiles = await db.rawQuery(
      'SELECT kind,name,baseline FROM $schema.profile_entries ORDER BY kind,name');
  for (final p in profiles) {
    final kind = p['kind'] as String, name = p['name'] as String;
    final canonical = normalizedRewardName(name);
    final existing = await db.rawQuery(
        'SELECT id FROM $schema.progress_tags WHERE kind=? AND profile_name=?',
        [kind, name]);
    if (existing.isNotEmpty) continue;
    final free = await db.rawQuery(
        'SELECT id FROM $schema.progress_tags WHERE kind=? AND canonical_name=? '
        'AND profile_name IS NULL ORDER BY id LIMIT 1',
        [kind, canonical]);
    if (free.isNotEmpty) {
      await db.rawUpdate(
          'UPDATE $schema.progress_tags SET display_name=?,profile_name=? WHERE id=?',
          [name, name, free.single['id']]);
    } else {
      final key = 'profile/$kind/${Uri.encodeComponent(name)}';
      await db.rawInsert(
          'INSERT INTO $schema.progress_tags'
          '(kind,stable_key,canonical_name,display_name,profile_name) VALUES (?,?,?,?,?)',
          [kind, key, canonical, name, name]);
    }
  }
  final existingNames = <String>{
    for (final t in await db
        .rawQuery('SELECT kind,canonical_name FROM $schema.progress_tags'))
      "${t['kind']}/${t['canonical_name']}"
  };
  // Names that have never been configured as profile entries still receive
  // a stable identity; no new personal characteristic is invented.
  final freeNames = <(String, String), String>{};
  for (final table in [
    'activities',
    'activity_revisions',
    'completion_details',
    'completion_change_details'
  ]) {
    final rows = await db.rawQuery(
        'SELECT DISTINCT traits,skills FROM $schema.$table ORDER BY traits,skills');
    for (final row in rows) {
      for (final field in ['traits', 'skills']) {
        final kind = field == 'traits' ? 'trait' : 'skill';
        for (final name in (row[field] as String)
            .split(',')
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty)) {
          final canonical = normalizedRewardName(name);
          if (!existingNames.contains('$kind/$canonical')) {
            freeNames.putIfAbsent((kind, canonical), () => name);
          }
        }
      }
    }
  }
  for (final entry in freeNames.entries) {
    final (kind, canonical) = entry.key;
    await db.rawInsert(
        'INSERT INTO $schema.progress_tags'
        '(kind,stable_key,canonical_name,display_name) VALUES (?,?,?,?)',
        [
          kind,
          'free/$kind/${Uri.encodeComponent(canonical)}',
          canonical,
          entry.value
        ]);
  }
  for (final activity in await db.rawQuery(
      'SELECT id,title,rank,reward FROM $schema.activities ORDER BY id')) {
    final id = activity['id'] as int;
    final family = normalizedRewardName(activity['title'] as String);
    await db.rawInsert(
        'INSERT OR IGNORE INTO $schema.activity_families(activity_id,family_key,provenance)'
        " VALUES (?,?,'inferred')",
        [id, family.isEmpty ? 'legacy-empty-$id' : family]);
    await db.rawInsert(
        'INSERT OR IGNORE INTO $schema.activity_reward_modes(activity_id,mode,provenance)'
        " VALUES (?,?,'inferred')",
        [
          id,
          _legacyRewardMode(
              activity['rank'] as String, activity['reward'] as int)
        ]);
  }
  for (final revision in await db.rawQuery(
      'SELECT id,rank,reward FROM $schema.activity_revisions ORDER BY id')) {
    await db.rawInsert(
        'INSERT OR IGNORE INTO $schema.revision_reward_modes(revision_id,mode,provenance)'
        " VALUES (?,?,'inferred')",
        [
          revision['id'],
          _legacyRewardMode(
              revision['rank'] as String, revision['reward'] as int)
        ]);
  }
  final cycles = await db
      .rawQuery('SELECT id,status,rule_version FROM $schema.character_cycles');
  if (cycles.isEmpty) {
    final exists = [
      for (final table in [
        'activities',
        'profile_entries',
        'completions',
        'focus',
        'measures',
        'projects',
        'purchases',
        'room'
      ])
        'EXISTS(SELECT 1 FROM $schema.$table)'
    ];
    final hasLegacy = Sqflite.firstIntValue(
            await db.rawQuery('SELECT ${exists.join(' OR ')}')) ==
        1;
    if (hasLegacy) {
      final id = await db
          .rawInsert('INSERT INTO $schema.character_cycles(rule_version,status)'
              " VALUES ('legacy_v1','active')");
      await db.rawInsert(
          'INSERT INTO $schema.cycle_purchases(cycle_id,item,day,price)'
          ' SELECT ?,item,day,price FROM $schema.purchases',
          [id]);
      await db.rawInsert(
          'INSERT INTO $schema.cycle_room(cycle_id,slot,item)'
          ' SELECT ?,slot,item FROM $schema.room',
          [id]);
    } else {
      await db
          .rawInsert('INSERT INTO $schema.character_cycles(rule_version,status)'
              " VALUES ('slow_v2','pending')");
    }
  }
  // A still-current legacy cycle can gain profile definitions until the
  // player explicitly confirms the migration. Never re-seed a sealed cycle.
  await db.rawInsert(
      'INSERT OR IGNORE INTO $schema.character_baselines(cycle_id,tag_id,value)'
      ' SELECT c.id,t.id,p.baseline FROM $schema.character_cycles c'
      ' JOIN $schema.progress_tags t ON t.kind=\'trait\' AND t.profile_name IS NOT NULL'
      ' JOIN $schema.profile_entries p ON p.kind=t.kind AND p.name=t.profile_name'
      " WHERE c.rule_version='legacy_v1' AND c.status='active'");
}

Future<void> addRewardSourceFoundation(Database db) async {
  await db.execute("""CREATE TABLE cycle_cutoffs(
    cycle_id INTEGER PRIMARY KEY REFERENCES character_cycles(id),
    start_minute INTEGER NOT NULL CHECK(start_minute BETWEEN 0 AND 1439))""");
  await db.execute("""CREATE TABLE reward_sources(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    cycle_id INTEGER REFERENCES character_cycles(id),
    kind TEXT NOT NULL CHECK(kind IN('activity','focus','measure','boss')),
    rule_version TEXT NOT NULL CHECK(rule_version IN('legacy_v1','slow_v2','history')),
    original_day TEXT NOT NULL,event_day TEXT NOT NULL,
    created_at INTEGER,active INTEGER NOT NULL CHECK(active IN(0,1)),
    previous_source_id INTEGER REFERENCES reward_sources(id) DEFERRABLE INITIALLY DEFERRED,
    CHECK(previous_source_id IS NULL OR previous_source_id<id),
    CHECK((cycle_id IS NULL AND rule_version='history')
      OR (cycle_id IS NOT NULL AND rule_version IN('legacy_v1','slow_v2'))))""");
  await db.execute("""CREATE TRIGGER reward_source_identity_stable
    BEFORE UPDATE ON reward_sources WHEN
      OLD.cycle_id IS NOT NEW.cycle_id OR OLD.kind<>NEW.kind OR OLD.rule_version<>NEW.rule_version
      OR OLD.original_day<>NEW.original_day OR OLD.created_at IS NOT NEW.created_at
      OR OLD.previous_source_id IS NOT NEW.previous_source_id
    BEGIN SELECT RAISE(ABORT,'reward source identity is immutable'); END""");
  await db.execute("""CREATE INDEX reward_sources_by_cycle_day
    ON reward_sources(cycle_id,kind,active,event_day,id)""");
  await db.execute("""CREATE TABLE activity_source_details(
    source_id INTEGER PRIMARY KEY REFERENCES reward_sources(id) ON DELETE CASCADE,
    activity_id INTEGER NOT NULL REFERENCES activities(id),
    family_key TEXT NOT NULL,title TEXT NOT NULL,
    habit INTEGER NOT NULL CHECK(habit IN(0,1)),
    rank TEXT NOT NULL,reward_mode TEXT NOT NULL CHECK(reward_mode IN('rank','manual')),
    base_xp INTEGER NOT NULL CHECK(base_xp>=0),
    awardable INTEGER NOT NULL CHECK(awardable IN(0,1)),
    provenance TEXT NOT NULL CHECK(provenance IN('captured','legacy_estimate')),
    CHECK(awardable=0 OR base_xp<=300))""");
  await db.execute("""CREATE TABLE source_tags(
    source_id INTEGER NOT NULL REFERENCES reward_sources(id) ON DELETE CASCADE,
    tag_id INTEGER NOT NULL REFERENCES progress_tags(id),
    PRIMARY KEY(source_id,tag_id))""");
  await db.execute("""CREATE TABLE completion_source_links(
    activity_id INTEGER NOT NULL,day TEXT NOT NULL,
    source_id INTEGER NOT NULL UNIQUE REFERENCES reward_sources(id),
    PRIMARY KEY(activity_id,day),
    FOREIGN KEY(activity_id,day) REFERENCES completions(activity_id,day)
      ON UPDATE CASCADE ON DELETE CASCADE)""");
  await db.execute("""CREATE TABLE activity_day_claims(
    activity_id INTEGER NOT NULL REFERENCES activities(id),day TEXT NOT NULL,
    owner_cycle_id INTEGER REFERENCES character_cycles(id),
    last_source_id INTEGER NOT NULL REFERENCES reward_sources(id),
    PRIMARY KEY(activity_id,day))""");
  await db.execute("""CREATE TABLE focus_source_links(
    focus_id INTEGER PRIMARY KEY REFERENCES focus(id) ON DELETE CASCADE,
    source_id INTEGER NOT NULL UNIQUE REFERENCES reward_sources(id))""");
  await db.execute("""CREATE TABLE measure_source_links(
    kind TEXT NOT NULL,day TEXT NOT NULL,
    source_id INTEGER NOT NULL UNIQUE REFERENCES reward_sources(id),
    PRIMARY KEY(kind,day),
    FOREIGN KEY(kind,day) REFERENCES measures(kind,day) ON UPDATE CASCADE ON DELETE CASCADE)""");
  await db.execute("""CREATE TABLE measure_day_claims(
    kind TEXT NOT NULL,day TEXT NOT NULL,
    owner_cycle_id INTEGER REFERENCES character_cycles(id),
    last_source_id INTEGER NOT NULL REFERENCES reward_sources(id),
    PRIMARY KEY(kind,day))""");
  await db.execute("""CREATE TRIGGER activity_claim_no_recredit
    BEFORE UPDATE OF owner_cycle_id ON activity_day_claims
    WHEN (OLD.owner_cycle_id IS NULL AND NEW.owner_cycle_id IS NOT NULL)
      OR (OLD.owner_cycle_id IS NOT NULL AND NEW.owner_cycle_id>OLD.owner_cycle_id)
    BEGIN SELECT RAISE(ABORT,'historical claim cannot recredit'); END""");
  await db.execute("""CREATE TRIGGER measure_claim_no_recredit
    BEFORE UPDATE OF owner_cycle_id ON measure_day_claims
    WHEN (OLD.owner_cycle_id IS NULL AND NEW.owner_cycle_id IS NOT NULL)
      OR (OLD.owner_cycle_id IS NOT NULL AND NEW.owner_cycle_id>OLD.owner_cycle_id)
    BEGIN SELECT RAISE(ABORT,'historical claim cannot recredit'); END""");
  await db.execute("""CREATE TABLE project_reward_ranks(
    project_id INTEGER PRIMARY KEY REFERENCES projects(id),
    rank TEXT NOT NULL CHECK(rank IN('F','E','D','C','B','A','S','SS','SSS','R')))""");
  await db.execute("""CREATE TABLE project_source_links(
    project_id INTEGER PRIMARY KEY REFERENCES projects(id),
    source_id INTEGER NOT NULL UNIQUE REFERENCES reward_sources(id))""");
  await db.execute("""CREATE TABLE project_source_details(
    source_id INTEGER PRIMARY KEY REFERENCES reward_sources(id) ON DELETE CASCADE,
    project_id INTEGER NOT NULL REFERENCES projects(id),
    title TEXT NOT NULL,rank TEXT CHECK(rank IN('F','E','D','C','B','A','S','SS','SSS','R')),
    base_xp INTEGER CHECK(base_xp>=0),awardable INTEGER NOT NULL CHECK(awardable IN(0,1)),
    CHECK(awardable=0 OR (rank IS NOT NULL AND base_xp IS NOT NULL AND base_xp<=300)))""");
  await db.execute("""CREATE TRIGGER completion_source_kind_check
    BEFORE INSERT ON completion_source_links
    WHEN NOT EXISTS(SELECT 1 FROM reward_sources WHERE id=NEW.source_id AND kind='activity')
    BEGIN SELECT RAISE(ABORT,'source kind mismatch'); END""");
  await db.execute("""CREATE TRIGGER focus_source_kind_check
    BEFORE INSERT ON focus_source_links
    WHEN NOT EXISTS(SELECT 1 FROM reward_sources WHERE id=NEW.source_id AND kind='focus')
    BEGIN SELECT RAISE(ABORT,'source kind mismatch'); END""");
  await db.execute("""CREATE TRIGGER measure_source_kind_check
    BEFORE INSERT ON measure_source_links
    WHEN NOT EXISTS(SELECT 1 FROM reward_sources WHERE id=NEW.source_id AND kind='measure')
    BEGIN SELECT RAISE(ABORT,'source kind mismatch'); END""");
  await db.execute("""CREATE TRIGGER project_source_kind_check
    BEFORE INSERT ON project_source_links
    WHEN NOT EXISTS(SELECT 1 FROM reward_sources WHERE id=NEW.source_id AND kind='boss')
    BEGIN SELECT RAISE(ABORT,'source kind mismatch'); END""");
  await db.execute("""CREATE TABLE reward_ledger(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    cycle_id INTEGER NOT NULL REFERENCES character_cycles(id),
    grant_key TEXT NOT NULL,source_id INTEGER REFERENCES reward_sources(id),
    effective_day TEXT NOT NULL,recorded_at INTEGER NOT NULL,
    asset TEXT NOT NULL CHECK(asset IN('xp','peseta','isotret','trait_xp','skill_xp')),
    target_tag_id INTEGER REFERENCES progress_tags(id),
    delta INTEGER NOT NULL CHECK(delta<>0),
    entry_type TEXT NOT NULL CHECK(entry_type IN('award','purchase')),
    reason TEXT NOT NULL,
    CHECK((asset IN('trait_xp','skill_xp') AND target_tag_id IS NOT NULL)
      OR (asset IN('xp','peseta','isotret') AND target_tag_id IS NULL)),
    CHECK(entry_type='award' OR (asset='peseta' AND delta<0)))""");
  await db.execute("""CREATE INDEX reward_ledger_identity
    ON reward_ledger(cycle_id,entry_type,grant_key,effective_day,asset,target_tag_id,id)""");
  await db.execute("""CREATE TRIGGER reward_ledger_append_only
    BEFORE UPDATE ON reward_ledger BEGIN SELECT RAISE(ABORT,'reward ledger is append only'); END""");
  await ensureCharacterFoundation(db);
  await backfillHistoricalRewardSources(db);
}

Future<void> addStageThreeEvidence(Database db) async {
  await db.execute("""CREATE TABLE project_boss_images(
    project_id INTEGER PRIMARY KEY REFERENCES projects(id) ON DELETE CASCADE,
    image_base64 TEXT NOT NULL CHECK(length(image_base64) BETWEEN 1 AND 2097152))""");
  await db.execute("""CREATE TRIGGER won_boss_image_sealed
    BEFORE UPDATE ON project_boss_images
    WHEN EXISTS(SELECT 1 FROM projects p WHERE p.id=OLD.project_id AND p.won_on IS NOT NULL)
    BEGIN SELECT RAISE(ABORT,'won boss image is sealed'); END""");
  await db.execute("""CREATE TABLE project_victory_details(
    project_id INTEGER PRIMARY KEY REFERENCES projects(id) ON DELETE CASCADE,
    confirmed_at INTEGER NOT NULL)""");
  await db.execute("""CREATE TRIGGER victory_requires_win
    BEFORE INSERT ON project_victory_details
    WHEN NOT EXISTS(SELECT 1 FROM projects p WHERE p.id=NEW.project_id AND p.won_on IS NOT NULL)
    BEGIN SELECT RAISE(ABORT,'victory must be confirmed'); END""");
  await db.execute("""CREATE TRIGGER victory_detail_sealed
    BEFORE UPDATE ON project_victory_details
    BEGIN SELECT RAISE(ABORT,'victory detail sealed'); END""");
  await db.execute("""CREATE TABLE project_step_victory_names(
    step_id INTEGER PRIMARY KEY REFERENCES project_steps(id) ON DELETE CASCADE,
    activity_title TEXT NOT NULL,
    provenance TEXT NOT NULL CHECK(provenance IN('captured','legacy_estimate')))""");
  await db.execute("""CREATE TRIGGER victory_name_requires_win
    BEFORE INSERT ON project_step_victory_names
    WHEN NOT EXISTS(SELECT 1 FROM project_steps s JOIN projects p ON p.id=s.project_id
      JOIN project_step_links l ON l.step_id=s.id
      WHERE s.id=NEW.step_id AND p.won_on IS NOT NULL)
    BEGIN SELECT RAISE(ABORT,'victory name requires won linked step'); END""");
  await db.execute("""CREATE TRIGGER victory_name_sealed
    BEFORE UPDATE ON project_step_victory_names
    BEGIN SELECT RAISE(ABORT,'victory name sealed'); END""");
  await db.execute("""CREATE TABLE workout_metadata(
    entry_id INTEGER PRIMARY KEY REFERENCES workout_entries(id) ON DELETE CASCADE,
    created_at INTEGER, updated_at INTEGER)""");
  await db.execute("""CREATE TABLE workout_fields(
    entry_id INTEGER NOT NULL REFERENCES workout_entries(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK(length(trim(name))>0),
    value TEXT NOT NULL CHECK(length(trim(value))>0),
    PRIMARY KEY(entry_id,name))""");
  await backfillLegacyWorkoutMetadata(db);
}

Future<void> backfillLegacyWorkoutMetadata(DatabaseExecutor db,
    {String schema = 'main'}) async {
  await db.rawInsert(
      'INSERT OR IGNORE INTO $schema.workout_metadata(entry_id,created_at,updated_at)'
      ' SELECT id,NULL,NULL FROM $schema.workout_entries');
}

Future<void> addCalendarFacts(Database db) async {
  await db.execute("""CREATE TABLE calendar_moods(
    day TEXT PRIMARY KEY NOT NULL, level INTEGER CHECK(level BETWEEN 0 AND 10),
    custom_text TEXT NOT NULL DEFAULT '',created_at INTEGER,updated_at INTEGER)""");
  await db.execute("""CREATE TABLE calendar_mood_emotions(
    day TEXT NOT NULL REFERENCES calendar_moods(day) ON UPDATE CASCADE ON DELETE CASCADE,
    emotion TEXT NOT NULL CHECK(emotion IN('joy','calm','interest','gratitude','energy',
      'sadness','irritation','worry','tiredness','surprise','confusion','boredom','neutral')),
    PRIMARY KEY(day,emotion))""");
  await db.execute("""CREATE TABLE calendar_events(
    id INTEGER PRIMARY KEY AUTOINCREMENT,day TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN('birthday','holiday','personal')),
    title TEXT NOT NULL CHECK(length(trim(title))>0),
    event_minute INTEGER CHECK(event_minute BETWEEN 0 AND 1439),
    details TEXT NOT NULL DEFAULT '',created_at INTEGER,updated_at INTEGER)""");
  await db.execute(
      """CREATE INDEX calendar_events_by_day ON calendar_events(day,id)""");
}

Future<void> addMediaFoundation(Database db) async {
  await db.execute("""CREATE TABLE media_assets(
    id TEXT PRIMARY KEY NOT NULL CHECK(length(id)=64 AND id NOT GLOB '*[^0-9a-f]*'),
    kind TEXT NOT NULL CHECK(kind IN('audio','image')),
    mime TEXT NOT NULL, byte_length INTEGER NOT NULL CHECK(byte_length BETWEEN 1 AND 8388608),
    data_base64 TEXT NOT NULL CHECK(length(data_base64)=4*((byte_length+2)/3)),
    duration_ms INTEGER CHECK(duration_ms IS NULL OR duration_ms>0),
    width INTEGER,height INTEGER,frame_count INTEGER,
    created_at INTEGER NOT NULL,label TEXT NOT NULL DEFAULT '',
    CHECK((kind='audio' AND mime IN('audio/wav','audio/mpeg','audio/mp4')
      AND duration_ms IS NOT NULL AND width IS NULL AND height IS NULL AND frame_count IS NULL)
    OR (kind='image' AND mime IN('image/png','image/gif')
      AND width IS NOT NULL AND width BETWEEN 1 AND 2048
      AND height IS NOT NULL AND height BETWEEN 1 AND 2048
      AND frame_count IS NOT NULL AND frame_count BETWEEN 1 AND 120)))""");
  await db.execute("""CREATE TRIGGER media_content_immutable
    BEFORE UPDATE OF id,kind,mime,byte_length,data_base64,duration_ms,width,height,frame_count,created_at ON media_assets
    BEGIN SELECT RAISE(ABORT,'media content immutable'); END""");
  await db
      .execute("""CREATE TRIGGER media_total_quota BEFORE INSERT ON media_assets
    WHEN COALESCE((SELECT SUM(byte_length) FROM media_assets),0)+NEW.byte_length>33554432
    BEGIN SELECT RAISE(ABORT,'media total quota'); END""");
  await db.execute("""CREATE TABLE sound_packs(
    id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL CHECK(length(trim(name))>0),
    created_at INTEGER,updated_at INTEGER)""");
  await db.execute("""CREATE TABLE sound_pack_rules(
    pack_id INTEGER NOT NULL REFERENCES sound_packs(id) ON DELETE CASCADE,
    slot TEXT NOT NULL CHECK(slot IN('tap','notification','reward','item_open','transition','error','flashn',
      'tab/dailies/music','tab/items/music','tab/games/music','tab/calendar/music','tab/profile/music',
      'tab/dailies/enter','tab/items/enter','tab/games/enter','tab/calendar/enter','tab/profile/enter')),
    asset_id TEXT REFERENCES media_assets(id),
    enabled INTEGER NOT NULL DEFAULT 0 CHECK(enabled IN(0,1)),
    volume INTEGER NOT NULL DEFAULT 100 CHECK(volume BETWEEN 0 AND 100),
    loop INTEGER NOT NULL DEFAULT 0 CHECK(loop IN(0,1) AND (loop=0 OR slot LIKE 'tab/%/music')),
    trim_start_ms INTEGER NOT NULL DEFAULT 0 CHECK(trim_start_ms>=0),
    trim_end_ms INTEGER CHECK(trim_end_ms IS NULL OR trim_end_ms>trim_start_ms),
    PRIMARY KEY(pack_id,slot))""");
  await db.execute(
      """CREATE TRIGGER sound_asset_audio_insert BEFORE INSERT ON sound_pack_rules
    WHEN NEW.asset_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM media_assets a WHERE a.id=NEW.asset_id AND a.kind='audio')
    BEGIN SELECT RAISE(ABORT,'sound requires audio asset'); END""");
  await db.execute(
      """CREATE TRIGGER sound_asset_audio_update BEFORE UPDATE OF asset_id ON sound_pack_rules
    WHEN NEW.asset_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM media_assets a WHERE a.id=NEW.asset_id AND a.kind='audio')
    BEGIN SELECT RAISE(ABORT,'sound requires audio asset'); END""");
  await db.execute("""CREATE TABLE sound_preferences(
    id INTEGER PRIMARY KEY CHECK(id=1),
    active_pack_id INTEGER REFERENCES sound_packs(id) ON DELETE SET NULL,
    music_enabled INTEGER NOT NULL DEFAULT 0 CHECK(music_enabled IN(0,1)),
    effects_enabled INTEGER NOT NULL DEFAULT 0 CHECK(effects_enabled IN(0,1)),
    notification_sound_enabled INTEGER NOT NULL DEFAULT 1 CHECK(notification_sound_enabled IN(0,1)),
    music_volume INTEGER NOT NULL DEFAULT 100 CHECK(music_volume BETWEEN 0 AND 100),
    effects_volume INTEGER NOT NULL DEFAULT 100 CHECK(effects_volume BETWEEN 0 AND 100),
    adaptive_cap INTEGER CHECK(adaptive_cap IS NULL OR adaptive_cap BETWEEN 0 AND 100))""");
}

Future<void> addWallpaperFoundation(Database db) async {
  await db.execute("""CREATE TABLE wallpaper_choices(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    scope_key TEXT NOT NULL CHECK(scope_key IN('dailies','items','games','calendar','profile')),
    asset_id TEXT NOT NULL REFERENCES media_assets(id),
    fit TEXT NOT NULL DEFAULT 'cover' CHECK(fit IN('cover','contain')),
    alignment_x REAL NOT NULL DEFAULT 0 CHECK(alignment_x BETWEEN -1 AND 1),
    alignment_y REAL NOT NULL DEFAULT 0 CHECK(alignment_y BETWEEN -1 AND 1),
    zoom REAL NOT NULL DEFAULT 1 CHECK(zoom BETWEEN 1 AND 3),
    animate INTEGER NOT NULL DEFAULT 0 CHECK(animate IN(0,1)),
    order_index INTEGER NOT NULL DEFAULT 0 CHECK(order_index>=0),
    UNIQUE(id,scope_key))""");
  await db.execute(
      """CREATE TRIGGER wallpaper_asset_image_insert BEFORE INSERT ON wallpaper_choices
    WHEN NOT EXISTS(SELECT 1 FROM media_assets a WHERE a.id=NEW.asset_id AND a.kind='image')
    BEGIN SELECT RAISE(ABORT,'wallpaper needs image asset'); END""");
  await db.execute(
      """CREATE TRIGGER wallpaper_asset_image_update BEFORE UPDATE OF asset_id ON wallpaper_choices
    WHEN NOT EXISTS(SELECT 1 FROM media_assets a WHERE a.id=NEW.asset_id AND a.kind='image')
    BEGIN SELECT RAISE(ABORT,'wallpaper needs image asset'); END""");
  await db.execute("""CREATE TABLE wallpaper_settings(
    scope_key TEXT PRIMARY KEY NOT NULL CHECK(scope_key IN('dailies','items','games','calendar','profile')),
    enabled INTEGER NOT NULL DEFAULT 0 CHECK(enabled IN(0,1)),
    mode TEXT NOT NULL DEFAULT 'manual' CHECK(mode IN('manual','open','time','holiday','season')),
    base_choice_id INTEGER,override_choice_id INTEGER,last_open_choice_id INTEGER,
    open_order TEXT NOT NULL DEFAULT 'cycle' CHECK(open_order IN('cycle','random')),
    FOREIGN KEY(base_choice_id,scope_key) REFERENCES wallpaper_choices(id,scope_key),
    FOREIGN KEY(override_choice_id,scope_key) REFERENCES wallpaper_choices(id,scope_key),
    FOREIGN KEY(last_open_choice_id,scope_key) REFERENCES wallpaper_choices(id,scope_key))""");
  await db.execute("""CREATE TABLE wallpaper_rules(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    scope_key TEXT NOT NULL CHECK(scope_key IN('dailies','items','games','calendar','profile')),
    choice_id INTEGER NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN('open','time','holiday','season')),
    start_minute INTEGER CHECK(start_minute BETWEEN 0 AND 1439),
    end_minute INTEGER CHECK(end_minute BETWEEN 0 AND 1439),
    first_day TEXT,last_day TEXT,
    FOREIGN KEY(choice_id,scope_key) REFERENCES wallpaper_choices(id,scope_key),
    CHECK((kind='open' AND start_minute IS NULL AND end_minute IS NULL AND first_day IS NULL AND last_day IS NULL)
      OR (kind='time' AND start_minute IS NOT NULL AND end_minute IS NOT NULL AND start_minute<>end_minute
        AND first_day IS NULL AND last_day IS NULL)
      OR (kind IN('holiday','season') AND first_day IS NOT NULL AND last_day IS NOT NULL AND first_day<=last_day
        AND start_minute IS NULL AND end_minute IS NULL)))""");
  await db.execute("""CREATE UNIQUE INDEX wallpaper_unique_open_choice
    ON wallpaper_rules(scope_key,choice_id) WHERE kind='open'""");
  await db.execute(
      """CREATE INDEX wallpaper_rules_scope_kind ON wallpaper_rules(scope_key,kind,id)""");
  await db.execute("""CREATE TABLE visual_preferences(
    id INTEGER PRIMARY KEY CHECK(id=1),
    animate_wallpapers INTEGER NOT NULL DEFAULT 1 CHECK(animate_wallpapers IN(0,1)),
    animate_transitions INTEGER NOT NULL DEFAULT 0 CHECK(animate_transitions IN(0,1)),
    swipe_tabs INTEGER NOT NULL DEFAULT 0 CHECK(swipe_tabs IN(0,1)),
    motion_saving INTEGER NOT NULL DEFAULT 0 CHECK(motion_saving IN(0,1)))""");
}

Future<void> addRealItems(Database db) async {
  await db.execute("""CREATE TABLE real_items(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL CHECK(length(trim(title))>0),
    description TEXT NOT NULL DEFAULT '',
    image_asset_id TEXT REFERENCES media_assets(id) ON DELETE RESTRICT,
    created_at INTEGER NOT NULL,updated_at INTEGER NOT NULL,archived_at INTEGER)""");
  await db.execute(
      """CREATE TRIGGER real_item_image_insert BEFORE INSERT ON real_items
    WHEN NEW.image_asset_id IS NOT NULL AND NOT EXISTS(
      SELECT 1 FROM media_assets a WHERE a.id=NEW.image_asset_id AND a.kind='image')
    BEGIN SELECT RAISE(ABORT,'real item image requires image asset'); END""");
  await db.execute(
      """CREATE TRIGGER real_item_image_update BEFORE UPDATE OF image_asset_id ON real_items
    WHEN NEW.image_asset_id IS NOT NULL AND NOT EXISTS(
      SELECT 1 FROM media_assets a WHERE a.id=NEW.image_asset_id AND a.kind='image')
    BEGIN SELECT RAISE(ABORT,'real item image requires image asset'); END""");
  await db.execute("""CREATE TABLE real_item_uses(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id INTEGER NOT NULL REFERENCES real_items(id) ON DELETE CASCADE,
    start_day TEXT NOT NULL,end_day TEXT CHECK(end_day IS NULL OR end_day>=start_day),
    event_id INTEGER REFERENCES calendar_events(id) ON DELETE SET NULL,
    details TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL,updated_at INTEGER NOT NULL)""");
  await db.execute(
      """CREATE INDEX real_item_uses_by_item ON real_item_uses(item_id,id)""");
  await db.execute(
      """CREATE INDEX real_item_uses_by_dates ON real_item_uses(start_day,end_day)""");
  await db.execute(
      """CREATE INDEX real_item_uses_by_event ON real_item_uses(event_id)""");
}

Future<void> addRealItemNoteLinks(Database db) async {
  await db.execute("""CREATE TABLE real_item_use_note_links(
    use_id INTEGER NOT NULL REFERENCES real_item_uses(id) ON DELETE CASCADE,
    note_day TEXT NOT NULL REFERENCES notes(day) ON UPDATE CASCADE ON DELETE CASCADE,
    PRIMARY KEY(use_id,note_day))""");
  await db.execute(
      """CREATE INDEX real_item_note_links_by_day ON real_item_use_note_links(note_day,use_id)""");
  await db.execute("""CREATE TRIGGER real_item_note_link_range_insert
    BEFORE INSERT ON real_item_use_note_links
    WHEN NOT EXISTS(SELECT 1 FROM real_item_uses u WHERE u.id=NEW.use_id
      AND u.start_day<=NEW.note_day AND (u.end_day IS NULL OR NEW.note_day<=u.end_day))
    BEGIN SELECT RAISE(ABORT,'note outside use period'); END""");
  await db.execute("""CREATE TRIGGER real_item_note_link_range_update
    BEFORE UPDATE OF use_id,note_day ON real_item_use_note_links
    WHEN NOT EXISTS(SELECT 1 FROM real_item_uses u WHERE u.id=NEW.use_id
      AND u.start_day<=NEW.note_day AND (u.end_day IS NULL OR NEW.note_day<=u.end_day))
    BEGIN SELECT RAISE(ABORT,'note outside use period'); END""");
  await db.execute("""CREATE TRIGGER real_item_use_keeps_note_links
    BEFORE UPDATE OF start_day,end_day ON real_item_uses
    WHEN EXISTS(SELECT 1 FROM real_item_use_note_links l WHERE l.use_id=OLD.id
      AND (l.note_day<NEW.start_day OR (NEW.end_day IS NOT NULL AND l.note_day>NEW.end_day)))
    BEGIN SELECT RAISE(ABORT,'unlink notes before changing use period'); END""");
}

Future<void> addDailyEventFoundation(Database db) async {
  await db.execute("""CREATE TABLE daily_event_settings(
    id INTEGER PRIMARY KEY CHECK(id=1),
    enabled INTEGER NOT NULL DEFAULT 1 CHECK(enabled IN(0,1)))""");
  await db.execute("""CREATE TABLE daily_event_rolls(
    day TEXT PRIMARY KEY NOT NULL,
    event_key TEXT CHECK(event_key IN('quiet_pause','letter_to_self','small_discovery','random_challenge')),
    status TEXT NOT NULL CHECK(status IN('disabled','not_offered','offered','accepted','skipped')),
    rolled_at INTEGER NOT NULL,decided_at INTEGER,
    CHECK((status IN('disabled','not_offered') AND event_key IS NULL AND decided_at IS NULL)
      OR (status='offered' AND event_key IS NOT NULL AND decided_at IS NULL)
      OR (status IN('accepted','skipped') AND event_key IS NOT NULL AND decided_at IS NOT NULL)))""");
  // Local-only day marker. Restoring an older snapshot cannot reopen a roll
  // on this installation, and no archived event fact is manufactured.
  await db.execute("""CREATE TABLE daily_event_open_guard(
    day TEXT PRIMARY KEY NOT NULL,opened_at INTEGER NOT NULL)""");
}

Future<void> addSkillTemplateLinks(Database db) async {
  await db.execute("""CREATE TABLE skill_template_links(
    template_id TEXT PRIMARY KEY NOT NULL CHECK(length(trim(template_id))>0),
    tag_id INTEGER NOT NULL UNIQUE REFERENCES progress_tags(id) ON DELETE CASCADE)""");
  await db.execute("""CREATE TRIGGER skill_template_requires_configured_skill
    BEFORE INSERT ON skill_template_links
    WHEN NOT EXISTS(SELECT 1 FROM progress_tags t
      JOIN profile_entries p ON p.kind=t.kind AND p.name=t.profile_name
      WHERE t.id=NEW.tag_id AND t.kind='skill')
    BEGIN SELECT RAISE(ABORT,'skill template requires configured skill'); END""");
  await db.execute("""CREATE TRIGGER skill_template_link_identity
    BEFORE UPDATE ON skill_template_links
    BEGIN SELECT RAISE(ABORT,'unlink template before reassignment'); END""");
}

Future<void> addNoteAttachmentsAndLabels(Database db) async {
  await db.execute("""CREATE TABLE note_attachments(
    note_day TEXT NOT NULL REFERENCES notes(day) ON UPDATE CASCADE ON DELETE CASCADE,
    asset_id TEXT NOT NULL REFERENCES media_assets(id) ON DELETE RESTRICT,
    created_at INTEGER NOT NULL CHECK(created_at BETWEEN -8640000000000000 AND 8640000000000000),
    PRIMARY KEY(note_day,asset_id))""");
  await db.execute(
      """CREATE INDEX note_attachments_by_asset ON note_attachments(asset_id,note_day)""");
  await db.execute("""CREATE TABLE note_labels(
    note_day TEXT NOT NULL REFERENCES notes(day) ON UPDATE CASCADE ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK(kind IN('tag','category')),
    label TEXT NOT NULL CHECK(length(trim(label))>0),
    canonical_label TEXT NOT NULL CHECK(length(trim(canonical_label))>0),
    created_at INTEGER NOT NULL CHECK(created_at BETWEEN -8640000000000000 AND 8640000000000000),
    PRIMARY KEY(note_day,kind,canonical_label))""");
  await db.execute(
      """CREATE INDEX note_labels_filter ON note_labels(kind,canonical_label,note_day)""");
}

Future<void> createJournalSchema(Database db, int _) async {
  await db
      .execute('CREATE TABLE notes (day TEXT PRIMARY KEY, body TEXT NOT NULL)');
  await addActivities(db);
  await extendActivities(db);
  await addProfile(db);
  await addProjects(db);
  await addWorkouts(db);
  await addBossDetails(db);
  await addPurchases(db);
  await addRoom(db);
  await addCompletionChanges(db);
  await addProjectCalendar(db);
  await addStageOneProfileAndReminders(db);
  await addCompletionDetails(db);
  await addActivityScheduleHistory(db);
  await addEntryMetadata(db);
  await addCharacterFoundation(db);
  await addRewardSourceFoundation(db);
  await addStageThreeEvidence(db);
  await addCalendarFacts(db);
  await addMediaFoundation(db);
  await addWallpaperFoundation(db);
  await addRealItems(db);
  await addRealItemNoteLinks(db);
  await addDailyEventFoundation(db);
  await addSkillTemplateLinks(db);
  await addNoteAttachmentsAndLabels(db);
}

Future<Database> openJournal() => openDatabase(
      'app21.db',
      version: journalSchemaVersion,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: createJournalSchema,
      onUpgrade: (db, oldVersion, _) async {
        if (oldVersion < 2) await addActivities(db);
        if (oldVersion < 3) await extendActivities(db);
        if (oldVersion < 4) await addProfile(db);
        if (oldVersion < 5) await addProjects(db);
        if (oldVersion < 6) await addWorkouts(db);
        if (oldVersion < 7) await addBossDetails(db);
        if (oldVersion < 8) await addPurchases(db);
        if (oldVersion < 9) await addRoom(db);
        if (oldVersion < 10) await addCompletionChanges(db);
        if (oldVersion < 11) await addProjectCalendar(db);
        if (oldVersion < 12) await addStageOneProfileAndReminders(db);
        if (oldVersion < 13) await addCompletionDetails(db);
        if (oldVersion < 14) await addActivityScheduleHistory(db);
        if (oldVersion < 15) await addEntryMetadata(db);
        if (oldVersion < 16) await addCharacterFoundation(db);
        if (oldVersion < 17) await addRewardSourceFoundation(db);
        if (oldVersion < 18) await addStageThreeEvidence(db);
        if (oldVersion < 19) await addCalendarFacts(db);
        if (oldVersion < 20) await addMediaFoundation(db);
        if (oldVersion < 21) await addWallpaperFoundation(db);
        if (oldVersion < 22) await addRealItems(db);
        if (oldVersion < 23) await addRealItemNoteLinks(db);
        if (oldVersion < 24) await addDailyEventFoundation(db);
        if (oldVersion < 25) await addSkillTemplateLinks(db);
        if (oldVersion < 26) await addNoteAttachmentsAndLabels(db);
      },
    );

const activitiesForDay = """
  WITH definitions AS (
    SELECT a.id,a.habit,a.offer_day,
      CASE WHEN r.id IS NULL THEN a.title ELSE r.title END AS title,
      CASE WHEN r.id IS NULL THEN a.start_day ELSE r.start_day END AS start_day,
      CASE WHEN r.id IS NULL THEN a.interval_days ELSE r.interval_days END AS interval_days,
      CASE WHEN r.id IS NULL THEN a.priority ELSE r.priority END AS priority,
      CASE WHEN r.id IS NULL THEN a.symbol ELSE r.symbol END AS symbol,
      CASE WHEN r.id IS NULL THEN a.rank ELSE r.rank END AS rank,
      CASE WHEN r.id IS NULL THEN a.reward ELSE r.reward END AS reward,
      CASE WHEN r.id IS NULL THEN a.traits ELSE r.traits END AS traits,
      CASE WHEN r.id IS NULL THEN a.skills ELSE r.skills END AS skills,
      CASE WHEN r.id IS NULL THEN a.minutes ELSE r.minutes END AS minutes,
      COALESCE(r.archived,0) AS archived,
      (r.id IS NOT NULL OR NOT EXISTS(SELECT 1 FROM activity_revisions x
         WHERE x.activity_id=a.id)) AS effective
    FROM activities a LEFT JOIN activity_revisions r ON r.id=(
      SELECT id FROM activity_revisions x WHERE x.activity_id=a.id
        AND (x.effective_day IS NULL OR x.effective_day<=?1)
      ORDER BY x.effective_day DESC,x.id DESC LIMIT 1
    )
  )
  SELECT d.id,COALESCE(s.habit,d.habit) AS habit,d.offer_day,
    COALESCE(s.title,d.title) AS title,d.start_day,d.interval_days,d.priority,d.symbol,
    COALESCE(s.rank,d.rank) AS rank,COALESCE(s.reward,d.reward) AS reward,
    COALESCE(s.traits,d.traits) AS traits,COALESCE(s.skills,d.skills) AS skills,d.minutes,
    d.archived, incoming.original_day AS planned_from,
    c.day IS NOT NULL AS done, EXISTS(
      SELECT 1 FROM pauses p WHERE p.activity_id=d.id AND p.since<=?1
        AND (p.until_day IS NULL OR p.until_day>?1)) AS paused
  FROM definitions d
    LEFT JOIN activity_occurrence_overrides incoming ON incoming.activity_id=d.id AND incoming.new_day=?1
    LEFT JOIN completions c ON c.activity_id=d.id AND c.day=?1
    LEFT JOIN completion_details s ON s.activity_id=c.activity_id AND s.day=c.day
  WHERE c.day IS NOT NULL OR
    (d.effective=1 AND d.archived=0 AND
      (incoming.new_day IS NOT NULL OR
        ((d.offer_day IS NULL OR d.offer_day=?1) AND d.start_day<=?1
          AND CAST(julianday(?1)-julianday(d.start_day) AS INTEGER)%d.interval_days=0
          AND NOT EXISTS(SELECT 1 FROM activity_occurrence_overrides o
            WHERE o.activity_id=d.id AND o.original_day=?1))))
  ORDER BY habit,priority DESC,d.id
""";

const _snapshotFields = [
  'title',
  'habit',
  'reward',
  'rank',
  'traits',
  'skills'
];

Map<String, Object?> _snapshotOf(Map<String, Object?> row) =>
    {for (final field in _snapshotFields) field: row[field]};

void _checkEventMinute(int? minute) {
  if (minute != null && (minute < 0 || minute > 1439)) {
    throw ArgumentError.value(minute, 'eventMinute');
  }
}

Future<List<Map<String, Object?>>> _availableCompletionDay(
        Transaction tx, int id, String day) =>
    tx.rawQuery(
        'SELECT * FROM ($activitiesForDay) WHERE id=?2 AND paused=0 AND done=0',
        [day, id]);

Future<Map<String, Object?>?> _completionDetail(
    Transaction tx, int id, String day) async {
  final existing = await tx.query('completion_details',
      where: 'activity_id=? AND day=?', whereArgs: [id, day]);
  if (existing.isNotEmpty) return existing.single;
  final mark = await tx.query('completions',
      columns: ['day'], where: 'activity_id=? AND day=?', whereArgs: [id, day]);
  if (mark.isEmpty) return null;
  final activity = (await tx
          .rawQuery('SELECT * FROM ($activitiesForDay) WHERE id=?2', [day, id]))
      .single;
  final detail = {
    'activity_id': id,
    'day': day,
    ..._snapshotOf(activity),
    'created_at': null,
    'event_minute': null,
    'provenance': 'legacy_estimate'
  };
  await tx.insert('completion_details', detail);
  return detail;
}

Future<void> _recordCompletionChange(
    Transaction tx,
    int id,
    String? from,
    String? to,
    Map<String, Object?> detail,
    int recordedAt,
    int? oldMinute,
    int? newMinute) async {
  final change = await tx.insert('completion_changes', {
    'activity_id': id,
    'recorded_at': recordedAt,
    'old_day': from,
    'new_day': to
  });
  await tx.insert('completion_change_details', {
    'change_id': change,
    ..._snapshotOf(detail),
    'created_at': detail['created_at'],
    'provenance': detail['provenance'],
    'old_event_minute': oldMinute,
    'new_event_minute': newMinute
  });
}

Future<void> setCompletion(Database db, int id, String day, bool done,
    {int? eventMinute, void Function(AwardReceipt)? onAward}) async {
  _checkEventMinute(eventMinute);
  AwardReceipt? receipt;
  await db.transaction((tx) async {
    final recordedAt = DateTime.now().millisecondsSinceEpoch;
    final useSources = await hasActiveSlowCycle(tx);
    final checkpoint = done && onAward != null && useSources
        ? await beginAwardReceiptIn(tx)
        : null;
    int? awardSource;
    if (done) {
      final available = await _availableCompletionDay(tx, id, day);
      if (available.isEmpty) return;
      await tx.insert('completions', {'activity_id': id, 'day': day},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      if (Sqflite.firstIntValue(await tx.rawQuery('SELECT changes()')) == 0) {
        return;
      }
      final detail = {
        'activity_id': id,
        'day': day,
        ..._snapshotOf(available.single),
        'created_at': recordedAt,
        'event_minute': eventMinute,
        'provenance': 'captured'
      };
      await tx.insert('completion_details', detail);
      if (useSources) {
        awardSource = await bindCompletionSource(tx, id, day);
      }
      final captured = useSources
          ? (await tx.query('completion_details',
                  where: 'activity_id=? AND day=?', whereArgs: [id, day]))
              .single
          : detail;
      await _recordCompletionChange(
          tx, id, null, day, captured, recordedAt, null, eventMinute);
      // V1 earns one P per distinct trimmed, lowercased title/day.
      // Duplicate titles can have variable legacy XP; stay silent rather
      // than infer an unverified XP award for them.
      if (!useSources &&
          onAward != null &&
          day.compareTo(
                  dayKey(DateTime.fromMillisecondsSinceEpoch(recordedAt))) <=
              0) {
        try {
          final titles = await tx.rawQuery('''
            SELECT COALESCE(d.title,a.title) AS title
            FROM completions c JOIN activities a ON a.id=c.activity_id
            LEFT JOIN completion_details d ON d.activity_id=c.activity_id AND d.day=c.day
            WHERE c.day=? AND c.activity_id<>?
          ''', [day, id]);
          final title = (captured['title'] as String).trim().toLowerCase();
          if (!titles.any(
              (r) => (r['title'] as String).trim().toLowerCase() == title)) {
            receipt = const AwardReceipt.legacy(xp: 0, pesetas: 1);
          }
        } catch (_) {
          // Unavailable optional sound evidence must not block a saved mark.
        }
      }
    } else {
      final detail = await _completionDetail(tx, id, day);
      if (detail == null) return;
      if (useSources) {
        await bindHistoricalCompletionSource(tx, id, day);
        await deactivateCompletionSource(tx, id, day);
      }
      final removed = await tx.delete('completions',
          where: 'activity_id=? AND day=?', whereArgs: [id, day]);
      if (removed == 0) return;
      await _recordCompletionChange(tx, id, day, null, detail, recordedAt,
          detail['event_minute'] as int?, null);
    }
    if (useSources) await reconcileRewards(tx);
    if (checkpoint != null && awardSource != null) {
      receipt =
          await readAwardReceiptIn(tx, checkpoint, sourceIds: [awardSource]);
    }
  });
  notifyCommittedAward(receipt, onAward);
}

Future<bool> moveCompletion(Database db, int id, String from, String to,
    {bool changeTime = false, int? eventMinute}) async {
  _checkEventMinute(eventMinute);
  if (from == to && !changeTime) return false;
  return db.transaction((tx) async {
    if (from != to && (await _availableCompletionDay(tx, id, to)).isEmpty) {
      return false;
    }
    final detail = await _completionDetail(tx, id, from);
    if (detail == null) return false;
    final oldMinute = detail['event_minute'] as int?;
    final nextMinute = changeTime ? eventMinute : oldMinute;
    if (from == to && nextMinute == oldMinute) return false;
    final useSources = await hasActiveSlowCycle(tx);
    if (useSources) {
      await bindHistoricalCompletionSource(tx, id, from);
    }
    if (from != to) {
      // The composite foreign key moves the captured snapshot with the mark.
      final count = await tx.update('completions', {'day': to},
          where: 'activity_id=? AND day=?', whereArgs: [id, from]);
      if (count == 0) return false;
    }
    if (nextMinute != oldMinute) {
      await tx.update('completion_details', {'event_minute': nextMinute},
          where: 'activity_id=? AND day=?', whereArgs: [id, to]);
    }
    if (useSources && from != to) {
      await moveCompletionSource(tx, id, from, to);
    }
    await _recordCompletionChange(tx, id, from, to, detail,
        DateTime.now().millisecondsSinceEpoch, oldMinute, nextMinute);
    if (useSources) await reconcileRewards(tx);
    return true;
  });
}

class ScheduleProblem implements Exception {
  final String message;
  const ScheduleProblem(this.message);
  @override
  String toString() => message;
}

const _revisionFields = [
  'title',
  'start_day',
  'interval_days',
  'priority',
  'symbol',
  'rank',
  'reward',
  'traits',
  'skills',
  'minutes'
];

Map<String, Object?> _revisionValues(Map<String, Object?> row) =>
    {for (final field in _revisionFields) field: row[field]};

Future<bool> _hasRewardModes(DatabaseExecutor db) async =>
    (await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' "
            "AND name='activity_reward_modes'"))
        .isNotEmpty;

Future<Map<String, Object?>?> _modeAt(
    DatabaseExecutor db, int id, String day) async {
  final rows = await db.rawQuery('''
    SELECT COALESCE(m.mode,a.mode) AS mode,
      COALESCE(m.provenance,a.provenance) AS provenance
    FROM activities x
    LEFT JOIN activity_reward_modes a ON a.activity_id=x.id
    LEFT JOIN activity_revisions r ON r.id=(
      SELECT id FROM activity_revisions z WHERE z.activity_id=x.id
        AND (z.effective_day IS NULL OR z.effective_day<=?)
      ORDER BY z.effective_day DESC,z.id DESC LIMIT 1)
    LEFT JOIN revision_reward_modes m ON m.revision_id=r.id
    WHERE x.id=?
  ''', [day, id]);
  return rows.firstOrNull;
}

Future<List<Map<String, Object?>>> _withRewardModes(
    DatabaseExecutor db, List<Map<String, Object?>> rows, String day,
    {bool completedSnapshots = false}) async {
  final modes = await _hasRewardModes(db);
  final slow = await hasActiveSlowCycle(db);
  final activeDay = slow
      ? (await db.rawQuery(
              "SELECT start_day FROM character_cycles WHERE status='active'"))
          .single['start_day'] as String
      : null;
  final result = <Map<String, Object?>>[];
  for (final row in rows) {
    final rank = row['rank'] as String,
        reward = row['reward'] as int,
        id = row['id'] as int;
    final done = completedSnapshots && row['done'] == 1;
    Map<String, Object?>? modeRow;
    if (modes) {
      if (done && slow) {
        modeRow = (await db.rawQuery('''
          SELECT d.reward_mode AS mode,d.provenance
          FROM completion_source_links l JOIN activity_source_details d ON d.source_id=l.source_id
          WHERE l.activity_id=? AND l.day=?
        ''', [id, day])).firstOrNull;
      } else if (!done) {
        modeRow = await _modeAt(db, id, day);
      }
    }
    final mode = modeRow?['mode'] as String? ?? _legacyRewardMode(rank, reward);
    final activeDefinition =
        !done && activeDay != null && day.compareTo(activeDay) >= 0;
    final valid = ranks.contains(rank) &&
        (mode == 'rank' || (reward >= 0 && reward <= maxManualReward));
    result.add({
      ...row,
      'reward_mode': mode,
      'reward_mode_provenance': modeRow?['provenance'] ?? 'inferred',
      'effective_reward':
          activeDefinition && mode == 'rank' && ranks.contains(rank)
              ? rankReward(rank)
              : reward,
      'reward_valid': !activeDefinition || valid
    });
  }
  return result;
}

/// Keep the underlying historical query usable by SQL fixtures and callers
/// which only need raw facts. UI receives the captured mode/effective preview.
Future<List<Map<String, Object?>>> activitiesOnDay(
        DatabaseExecutor db, String day) async =>
    _withRewardModes(db, await db.rawQuery(activitiesForDay, [day]), day,
        completedSnapshots: true);

Map<String, Object?> _definitionMode(Map<String, Object?> row, Object? supplied,
    {required bool slow}) {
  final rank = (row['rank'] ?? 'F') as String;
  final reward = (row['reward'] ?? 1) as int;
  if (supplied != null && supplied != 'rank' && supplied != 'manual') {
    throw const ScheduleProblem('Неверный режим награды.');
  }
  final mode = supplied as String? ??
      (slow && ranks.contains(rank)
          ? (reward == rankReward(rank) ? 'rank' : 'manual')
          : _legacyRewardMode(rank, reward));
  if (slow &&
      (!ranks.contains(rank) ||
          (mode == 'manual' && (reward < 0 || reward > maxManualReward)))) {
    throw const ScheduleProblem(
        'Укажите ранг F–R и ручную награду от 0 до 300 XP.');
  }
  return {
    ...row,
    'reward_mode': mode,
    'reward_mode_provenance': supplied == null ? 'inferred' : 'explicit',
    'reward': slow && mode == 'rank' ? rankReward(rank) : reward
  };
}

Future<void> _writeMode(DatabaseExecutor db, String table, String idColumn,
    int id, Map<String, Object?> row) async {
  if (!await _hasRewardModes(db)) return;
  final mode = row['reward_mode'] ??
      _legacyRewardMode(row['rank'] as String, row['reward'] as int);
  await db.rawInsert(
      'INSERT INTO $table($idColumn,mode,provenance) VALUES (?,?,?) '
      'ON CONFLICT($idColumn) DO UPDATE SET mode=excluded.mode,provenance=excluded.provenance',
      [id, mode, row['reward_mode_provenance'] ?? 'inferred']);
}

Future<List<Map<String, Object?>>> activityDefinitions(
    DatabaseExecutor db, DateTime at) async {
  final fields = _revisionFields
      .map((field) =>
          'CASE WHEN r.id IS NULL THEN a.$field ELSE r.$field END AS $field')
      .join(',');
  final rows = await db.rawQuery('''
    SELECT a.id,a.habit,a.offer_day,$fields,COALESCE(r.archived,0) AS archived
    FROM activities a LEFT JOIN activity_revisions r ON r.id=(
      SELECT id FROM activity_revisions x WHERE x.activity_id=a.id
        AND (x.effective_day IS NULL OR x.effective_day<=?1)
      ORDER BY x.effective_day DESC,x.id DESC LIMIT 1)
    WHERE r.id IS NOT NULL OR NOT EXISTS(
      SELECT 1 FROM activity_revisions x WHERE x.activity_id=a.id)
    ORDER BY a.habit,a.id
  ''', [dayKey(at)]);
  return _withRewardModes(db, rows, dayKey(at));
}

Future<List<Map<String, Object?>>> archivedActivities(
        Database db, DateTime at) async =>
    (await activityDefinitions(db, at))
        .where((row) => row['archived'] == 1)
        .toList();

Future<Map<String, Object?>> _activityBase(Transaction tx, int id) async {
  final rows = await tx.query('activities', where: 'id=?', whereArgs: [id]);
  if (rows.isEmpty) {
    throw const ScheduleProblem('Дело не найдено.');
  }
  return rows.single;
}

Future<void> _ensureActivityBaseline(
    Transaction tx, Map<String, Object?> base) async {
  final revisions = await tx.query('activity_revisions',
      columns: ['id'],
      where: 'activity_id=?',
      whereArgs: [base['id']],
      limit: 1);
  if (revisions.isEmpty) {
    final revision = await tx.insert('activity_revisions', {
      'activity_id': base['id'],
      ..._revisionValues(base),
      'provenance': 'legacy_baseline'
    });
    final mode = await _hasRewardModes(tx)
        ? await _modeAt(tx, base['id'] as int, dayKey(DateTime.now()))
        : null;
    await _writeMode(tx, 'revision_reward_modes', 'revision_id', revision, {
      ...base,
      if (mode?['mode'] != null) 'reward_mode': mode!['mode'],
      if (mode?['provenance'] != null)
        'reward_mode_provenance': mode!['provenance']
    });
  }
}

Future<Map<String, Object?>> _definitionFor(
    Transaction tx, int id, DateTime at) async {
  final definitions = await activityDefinitions(tx, at);
  final definition = definitions.where((d) => d['id'] == id).firstOrNull;
  if (definition == null) {
    throw const ScheduleProblem('Дело ещё не действует на эту дату.');
  }
  return definition;
}

Future<void> _appendRevision(Transaction tx, int id, Map<String, Object?> row,
    String effectiveDay, int recordedAt,
    {required bool archived}) async {
  final revision = await tx.insert('activity_revisions', {
    'activity_id': id,
    ..._revisionValues(row),
    'effective_day': effectiveDay,
    'recorded_at': recordedAt,
    'archived': archived ? 1 : 0,
    'provenance': 'recorded'
  });
  await _writeMode(tx, 'revision_reward_modes', 'revision_id', revision, row);
}

DateTime? _calendarDate(String value) {
  if (value.length != 10) return null;
  final date = DateTime.tryParse('${value}T00:00:00Z');
  return date != null && dayKey(date) == value ? date : null;
}

bool _baseScheduled(Map<String, Object?> definition, String day) {
  final date = _calendarDate(day);
  final start = _calendarDate(definition['start_day'] as String);
  final interval = definition['interval_days'] as int;
  final offer = definition['offer_day'];
  return date != null &&
      start != null &&
      interval > 0 &&
      (offer == null || offer == day) &&
      !date.isBefore(start) &&
      date.difference(start).inDays % interval == 0;
}

Future<int> createActivity(Database db, Map<String, Object?> values,
        {DateTime? at}) =>
    db.transaction((tx) async {
      final now = at ?? DateTime.now();
      final offer = values['offer_day'];
      final chosen = _definitionMode(values, values['reward_mode'],
          slow: await hasActiveSlowCycle(tx));
      final insert = Map<String, Object?>.of(chosen)
        ..remove('reward_mode')
        ..remove('reward_mode_provenance');
      final id = await tx.insert('activities', insert,
          conflictAlgorithm: offer == null
              ? ConflictAlgorithm.abort
              : ConflictAlgorithm.ignore);
      if (offer != null &&
          Sqflite.firstIntValue(await tx.rawQuery('SELECT changes()')) == 0) {
        return (await tx.query('activities',
                columns: ['id'], where: 'offer_day=?', whereArgs: [offer]))
            .single['id'] as int;
      }
      final row = {
        ...await _activityBase(tx, id),
        'reward_mode': chosen['reward_mode'],
        'reward_mode_provenance': chosen['reward_mode_provenance']
      };
      if (await _hasRewardModes(tx)) {
        final family = normalizedRewardName(row['title'] as String);
        await tx.insert('activity_families', {
          'activity_id': id,
          'family_key': family.isEmpty ? 'legacy-empty-$id' : family,
          'provenance': 'explicit'
        });
        await _writeMode(tx, 'activity_reward_modes', 'activity_id', id, row);
      }
      final today = dayKey(now), start = row['start_day'] as String;
      final effective = start.compareTo(today) < 0 ? start : today;
      await _appendRevision(tx, id, row, effective, now.millisecondsSinceEpoch,
          archived: false);
      return id;
    });

Future<List<String>> _activeLinkDays(
    Transaction tx, int id, String today) async {
  final links = await tx.rawQuery('''
    SELECT DISTINCT l.day FROM project_step_links l
    JOIN project_steps s ON s.id=l.step_id
    JOIN projects p ON p.id=s.project_id
    LEFT JOIN completions c ON c.activity_id=l.activity_id AND c.day=l.day
    WHERE l.activity_id=? AND l.day>=? AND p.won_on IS NULL
      AND p.deadline>=? AND c.day IS NULL
  ''', [id, today, today]);
  return links.map((r) => r['day'] as String).toList();
}

Future<bool> _presentOn(Transaction tx, int id, String day) async => (await tx
        .rawQuery('SELECT id FROM ($activitiesForDay) WHERE id=?2', [day, id]))
    .isNotEmpty;

Future<void> editActivity(Database db, int id, Map<String, Object?> values,
        {DateTime? at}) =>
    db.transaction((tx) async {
      final now = at ?? DateTime.now(), today = dayKey(now);
      final base = await _activityBase(tx, id);
      await _ensureActivityBaseline(tx, base);
      final current = await _definitionFor(tx, id, now);
      if (current['archived'] == 1) {
        throw const ScheduleProblem('Сначала восстанови дело из архива.');
      }
      if (current['offer_day'] != null) {
        throw const ScheduleProblem('Выбранное задание дня не редактируется.');
      }
      final draft = {
        ...current,
        for (final f in _revisionFields)
          if (values.containsKey(f)) f: values[f]
      };
      final slow = await hasActiveSlowCycle(tx);
      final next = _definitionMode(draft,
          values['reward_mode'] ?? (slow ? current['reward_mode'] : null),
          slow: slow);
      if (values['reward_mode'] == null && slow) {
        next['reward_mode_provenance'] = current['reward_mode_provenance'];
      }
      if (_revisionFields.every((f) => next[f] == current[f]) &&
          next['reward_mode'] == current['reward_mode'] &&
          next['reward_mode_provenance'] == current['reward_mode_provenance']) {
        return;
      }
      if (_calendarDate(next['start_day'] as String) == null ||
          (next['interval_days'] as int) <= 0) {
        throw const ScheduleProblem('Проверь дату и периодичность.');
      }
      final linked = <String>[];
      for (final day in await _activeLinkDays(tx, id, today)) {
        if (await _presentOn(tx, id, day)) linked.add(day);
      }
      final overrides = await tx.query('activity_occurrence_overrides',
          where: 'activity_id=?', whereArgs: [id]);
      for (final o in overrides) {
        final day = o['new_day'] as String;
        final original = o['original_day'] as String;
        if (day.compareTo(today) < 0) continue;
        if ((original.compareTo(today) >= 0 &&
                _baseScheduled(current, original) &&
                !_baseScheduled(next, original)) ||
            (!_baseScheduled(current, day) &&
                _baseScheduled(next, day) &&
                !overrides.any((p) => p['original_day'] == day))) {
          throw const ScheduleProblem(
              'Новое расписание нарушит перенесённое дело. Сначала исправь перенос.');
        }
      }
      await tx.update('activities', _revisionValues(next),
          where: 'id=?', whereArgs: [id]);
      await _writeMode(tx, 'activity_reward_modes', 'activity_id', id, next);
      await _appendRevision(tx, id, next, today, now.millisecondsSinceEpoch,
          archived: false);
      for (final day in linked) {
        if (!await _presentOn(tx, id, day)) {
          throw const ScheduleProblem(
              'Изменение затрагивает этап активного проекта.');
        }
      }
    });

Future<void> archiveActivity(Database db, int id, bool archived,
        {DateTime? at}) =>
    db.transaction((tx) async {
      final now = at ?? DateTime.now(), today = dayKey(now);
      final base = await _activityBase(tx, id);
      await _ensureActivityBaseline(tx, base);
      final current = await _definitionFor(tx, id, now);
      if ((current['archived'] == 1) == archived) return;
      if (current['offer_day'] != null) {
        throw const ScheduleProblem(
            'Выбранное задание дня сохраняется в истории.');
      }
      if (archived && (await _activeLinkDays(tx, id, today)).isNotEmpty) {
        throw const ScheduleProblem(
            'Дело связано с незавершённым этапом проекта.');
      }
      await _appendRevision(tx, id, current, today, now.millisecondsSinceEpoch,
          archived: archived);
    });

Future<
    bool> _pausedOn(Transaction tx, int id, String day) async => (await tx.query(
        'pauses',
        columns: ['since'],
        where:
            'activity_id=? AND since<=? AND (until_day IS NULL OR until_day>?)',
        whereArgs: [id, day, day],
        limit: 1))
    .isNotEmpty;

Future<void> movePlannedOccurrence(Database db, int id, String from, String to,
        {DateTime? at}) =>
    db.transaction((tx) async {
      final now = at ?? DateTime.now(), today = dayKey(now);
      if (from == to) return;
      if (_calendarDate(from) == null ||
          _calendarDate(to) == null ||
          from.compareTo(today) < 0 ||
          to.compareTo(today) < 0) {
        throw const ScheduleProblem(
            'Перенести можно только сегодняшнее или будущее дело.');
      }
      final definition = await _definitionFor(tx, id, now);
      if (definition['archived'] == 1 || definition['offer_day'] != null) {
        throw const ScheduleProblem('Это дело нельзя переносить.');
      }
      if ((await _availableCompletionDay(tx, id, from)).isEmpty) {
        throw const ScheduleProblem(
            'Исходное дело уже выполнено, приостановлено или изменено.');
      }
      if (await _presentOn(tx, id, to) || await _pausedOn(tx, id, to)) {
        throw const ScheduleProblem(
            'На выбранную дату уже назначено это дело или действует пауза.');
      }
      final links = await _activeLinkDays(tx, id, today);
      if (links.contains(from) || links.contains(to)) {
        throw const ScheduleProblem('Эта дата связана с активным проектом.');
      }
      final current = (await tx.query('activity_occurrence_overrides',
              where: 'activity_id=? AND new_day=?', whereArgs: [id, from]))
          .firstOrNull;
      final original = current?['original_day'] as String? ?? from;
      final overlap = await tx.query('activity_occurrence_overrides',
          columns: ['original_day'],
          where:
              'activity_id=? AND original_day<>? AND (original_day=? OR new_day=?)',
          whereArgs: [id, original, to, to],
          limit: 1);
      if (overlap.isNotEmpty) {
        throw const ScheduleProblem(
            'Выбранная дата уже участвует в другом переносе.');
      }
      if (to == original && !_baseScheduled(definition, to)) {
        throw const ScheduleProblem(
            'Прежняя дата больше не входит в расписание.');
      }
      final category = definition['habit'] == 1 ? 'habit' : 'daily';
      final existingReminder = await tx.query('reminder_rules',
          where: 'entity_id=? AND category=? AND day=? AND repeat=0',
          whereArgs: [id, category, to],
          limit: 1);
      if (existingReminder.isNotEmpty) {
        throw const ScheduleProblem('На новую дату уже настроено напоминание.');
      }
      if (current == null) {
        await tx.insert('activity_occurrence_overrides', {
          'activity_id': id,
          'original_day': original,
          'new_day': to,
          'changed_at': now.millisecondsSinceEpoch
        });
      } else if (to == original) {
        await tx.delete('activity_occurrence_overrides',
            where: 'activity_id=? AND original_day=?',
            whereArgs: [id, original]);
      } else {
        await tx.update('activity_occurrence_overrides',
            {'new_day': to, 'changed_at': now.millisecondsSinceEpoch},
            where: 'activity_id=? AND original_day=?',
            whereArgs: [id, original]);
      }
      await tx.update('reminder_rules', {'day': to},
          where: 'entity_id=? AND category=? AND day=? AND repeat=0',
          whereArgs: [id, category, from]);
      await tx.insert('activity_schedule_changes', {
        'activity_id': id,
        'kind': 'move',
        'original_day': original,
        'old_day': from,
        'new_day': to,
        'recorded_at': now.millisecondsSinceEpoch
      });
    });

Future<void> setActivityPaused(Database db, int id, String day, bool paused,
        {DateTime? at}) =>
    db.transaction((tx) async {
      final now = at ?? DateTime.now();
      final current = await tx.query('pauses',
          where:
              'activity_id=? AND since<=? AND (until_day IS NULL OR until_day>?)',
          whereArgs: [id, day, day],
          orderBy: 'since DESC');
      if (current.isNotEmpty == paused) return;
      if (paused) {
        final next = await tx.query('pauses',
            columns: ['since'],
            where: 'activity_id=? AND since>?',
            whereArgs: [id, day],
            orderBy: 'since',
            limit: 1);
        await tx.insert(
            'pauses',
            {
              'activity_id': id,
              'since': day,
              'until_day': next.firstOrNull?['since']
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
      } else {
        await tx.update('pauses', {'until_day': day},
            where:
                'activity_id=? AND since<=? AND (until_day IS NULL OR until_day>?)',
            whereArgs: [id, day, day]);
      }
      await tx.insert('activity_schedule_changes', {
        'activity_id': id,
        'kind': paused ? 'pause' : 'resume',
        'old_day': current.firstOrNull?['since'],
        'new_day': day,
        'recorded_at': now.millisecondsSinceEpoch
      });
    });

int activityStreak(Set<String> marks, DateTime day, int interval) {
  var cursor = DateTime.utc(day.year, day.month, day.day);
  if (marks.isEmpty || interval > 1000000) {
    return marks.contains(dayKey(cursor)) ? 1 : 0;
  }
  if (!marks.contains(dayKey(cursor))) {
    cursor = cursor.subtract(Duration(days: interval));
  }
  var streak = 0;
  while (marks.contains(dayKey(cursor))) {
    streak++;
    cursor = cursor.subtract(Duration(days: interval));
  }
  return streak;
}
