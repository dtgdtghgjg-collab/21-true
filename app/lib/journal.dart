import 'package:sqflite/sqflite.dart';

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

Future<Database> openJournal() => openDatabase(
      'app21.db',
      version: 7,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await db.execute(
            'CREATE TABLE notes (day TEXT PRIMARY KEY, body TEXT NOT NULL)');
        await addActivities(db);
        await extendActivities(db);
        await addProfile(db);
        await addProjects(db);
        await addWorkouts(db);
        await addBossDetails(db);
      },
      onUpgrade: (db, oldVersion, _) async {
        if (oldVersion < 2) await addActivities(db);
        if (oldVersion < 3) await extendActivities(db);
        if (oldVersion < 4) await addProfile(db);
        if (oldVersion < 5) await addProjects(db);
        if (oldVersion < 6) await addWorkouts(db);
        if (oldVersion < 7) await addBossDetails(db);
      },
    );

const activitiesForDay = """
  SELECT a.*, c.day IS NOT NULL AS done, EXISTS(
    SELECT 1 FROM pauses p WHERE p.activity_id=a.id AND p.since <= ?1
    AND (p.until_day IS NULL OR p.until_day > ?1)) AS paused
  FROM activities a LEFT JOIN completions c
    ON c.activity_id = a.id AND c.day = ?1
  WHERE (a.offer_day IS NULL OR a.offer_day = ?1) AND a.start_day <= ?1
    AND CAST(julianday(?1) - julianday(a.start_day) AS INTEGER) % a.interval_days = 0
  ORDER BY a.habit, a.priority DESC, a.id
""";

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
