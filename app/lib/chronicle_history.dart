import 'package:sqflite/sqflite.dart';

import 'journal.dart' show dayKey, openJournal;
import 'calendar_data.dart' show calendarEmotions, calendarEventKinds;
import 'collection.dart' show collectionItems, shopItems;
import 'measures.dart' show Measure;

enum HistoryKind {
  daily('Дейлики'),
  habit('Привычки'),
  focus('Фокус'),
  measure('Показатели'),
  workout('Тренировки'),
  note('Заметки'),
  project('Проекты'),
  victory('Победы'),
  mood('Настроение'),
  event('Личные события'),
  xp('Опыт'),
  peseta('Песеты'),
  isotret('Изотреты'),
  trait('Характеристики'),
  skill('Навыки'),
  achievement('Достижения'),
  streak('Серии'),
  purchase('Покупки'),
  correction('Исправления отметок'),
  schedule('Изменения расписания'),
  season('Сезоны');

  const HistoryKind(this.label);
  final String label;
}

const ledgerHistoryKinds = {
  HistoryKind.xp,
  HistoryKind.peseta,
  HistoryKind.isotret,
  HistoryKind.trait,
  HistoryKind.skill,
  HistoryKind.achievement,
  HistoryKind.streak,
  HistoryKind.purchase,
};

class HistoryFilter {
  HistoryFilter(
      {this.fromDay,
      this.throughDay,
      Set<HistoryKind>? categories,
      this.cycleId,
      this.query = ''})
      : categories = categories == null ? null : Set.unmodifiable(categories) {
    for (final day in [fromDay, throughDay].whereType<String>()) {
      final parsed = DateTime.tryParse(day);
      if (parsed == null || dayKey(parsed) != day) {
        throw ArgumentError.value(
            day, 'day', 'Ожидается реальная дата YYYY-MM-DD');
      }
    }
    if (fromDay != null &&
        throughDay != null &&
        fromDay!.compareTo(throughDay!) > 0) {
      throw ArgumentError('История: начало периода после конца.');
    }
  }
  final String? fromDay, throughDay;
  final Set<HistoryKind>? categories;
  final int? cycleId;
  final String query;
}

const _unknownRecorded = -9223372036854775808;

class HistoryCursor {
  const HistoryCursor(this.day, this.minute, this.recorded, this.key);
  final String day, key;
  final int minute, recorded;
}

class HistoryEntry {
  HistoryEntry.fromRow(Map<String, Object?> row)
      : key = row['entry_key'] as String,
        day = row['event_day'] as String,
        kind = HistoryKind.values.byName(row['kind'] as String),
        title = row['title'] as String,
        details = row['details'] as String? ?? '',
        eventMinute = row['event_minute'] as int?,
        recordedAt = row['recorded_at'] as int?,
        cycleId = row['cycle_id'] as int?,
        sourceId = row['source_id'] as int?,
        asset = row['asset'] as String?,
        amount = row['amount'] as int?,
        targetTagId = row['target_tag_id'] as int?,
        grantKey = row['grant_key'] as String?,
        entryType = row['entry_type'] as String?;

  final String key, day, title, details;
  final HistoryKind kind;
  final int? eventMinute, recordedAt, cycleId, sourceId, amount, targetTagId;
  final String? asset, grantKey, entryType;
  bool get isLedger => entryType != null;
  HistoryCursor get cursor => HistoryCursor(
      day, eventMinute ?? -1, recordedAt ?? _unknownRecorded, key);
}

class HistoryPage {
  const HistoryPage(this.entries, this.nextCursor);
  final List<HistoryEntry> entries;
  final HistoryCursor? nextCursor;
  bool get hasMore => nextCursor != null;
}

String normalizeHistoryQuery(String value) => value
    .toLowerCase()
    .replaceAll('ё', 'е')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');

bool _matches(HistoryEntry entry, List<String> terms) {
  if (terms.isEmpty) return true;
  final haystack = normalizeHistoryQuery([
    entry.day,
    entry.kind.label,
    entry.title,
    entry.details,
    entry.asset ?? '',
    entry.amount?.toString() ?? '',
  ].join(' '));
  return terms.every(haystack.contains);
}

// Static SQL fragments only: no value supplied by a user enters this function.
String _columns({
  required String key,
  required String day,
  required String kind,
  required String title,
  String details = "''",
  String minute = 'NULL',
  String recorded = 'NULL',
  String cycle = 'NULL',
  String source = 'NULL',
  String asset = 'NULL',
  String amount = 'NULL',
  String tag = 'NULL',
  String grant = 'NULL',
  String entryType = 'NULL',
}) =>
    '''
  SELECT $key AS entry_key, $day AS event_day, $kind AS kind,
    COALESCE($title,'') AS title, COALESCE($details,'') AS details,
    $minute AS event_minute, $recorded AS recorded_at,
    $cycle AS cycle_id, $source AS source_id, $asset AS asset,
    $amount AS amount, $tag AS target_tag_id, $grant AS grant_key,
    $entryType AS entry_type
''';

String _localDay(String unixMs) =>
    "strftime('%Y-%m-%d',$unixMs/1000,'unixepoch','localtime')";

class _HistorySql {
  const _HistorySql(this.sql, this.args);
  final String sql;
  final List<Object?> args;
}

String _quoted(String value) => "'${value.replaceAll("'", "''")}'";

String _labelCase(String field, Map<String, String> labels) =>
    'CASE $field ${labels.entries.map((e) => 'WHEN ${_quoted(e.key)} THEN ${_quoted(e.value)}').join(' ')} ELSE $field END';

_HistorySql _timeline(DateTime at, Set<HistoryKind>? categories) {
  final parts = <String>[], args = <Object?>[];
  void add(Set<HistoryKind> kinds, String columns, String from,
      [List<Object?> params = const []]) {
    if (categories == null || kinds.any(categories.contains)) {
      parts.add('$columns $from');
      args.addAll(params);
    }
  }

  add(
      {HistoryKind.note},
      _columns(
          key: "'note/'||n.day",
          day: 'n.day',
          kind: "'note'",
          title: "'Заметка'",
          details: 'n.body',
          recorded: 'm.created_at'),
      "FROM notes n LEFT JOIN note_metadata m ON m.day=n.day WHERE trim(n.body)!=''");

  add(
      {HistoryKind.daily, HistoryKind.habit},
      _columns(
          key: "'completion/'||c.activity_id||'/'||c.day",
          day: 'c.day',
          kind:
              "CASE WHEN COALESCE(d.habit,a.habit)=1 THEN 'habit' ELSE 'daily' END",
          title: 'COALESCE(d.title,a.title)',
          minute: 'd.event_minute',
          recorded: 'd.created_at',
          cycle: 's.cycle_id',
          source: 's.id'),
      '''FROM completions c JOIN activities a ON a.id=c.activity_id
    LEFT JOIN completion_details d ON d.activity_id=c.activity_id AND d.day=c.day
    LEFT JOIN completion_source_links l ON l.activity_id=c.activity_id AND l.day=c.day
    LEFT JOIN reward_sources s ON s.id=l.source_id''');

  final measureLabels = {
    for (final kind in Measure.values) kind.name: kind.label
  };
  final measureUnits = {
    for (final kind in Measure.values) kind.name: kind.unit
  };
  add(
      {HistoryKind.measure},
      _columns(
          key: "'measure/'||m.kind||'/'||m.day",
          day: 'm.day',
          kind: "'measure'",
          title: _labelCase('m.kind', measureLabels),
          details:
              "m.amount||' из '||m.goal||' '||${_labelCase('m.kind', measureUnits)}||CASE WHEN m.amount>=m.goal THEN ' · цель достигнута' ELSE '' END",
          recorded: 'meta.created_at',
          cycle: 's.cycle_id',
          source: 's.id'),
      '''FROM measures m
    LEFT JOIN measure_metadata meta ON meta.kind=m.kind AND meta.day=m.day
    LEFT JOIN measure_source_links l ON l.kind=m.kind AND l.day=m.day
    LEFT JOIN reward_sources s ON s.id=l.source_id''');

  add(
      {HistoryKind.workout},
      _columns(
          key: "'workout/'||w.id",
          day: 'w.day',
          kind: "'workout'",
          title: 'w.exercise',
          details: """w.sets||' × '||w.reps||
        CASE WHEN w.weight_kg IS NULL THEN '' ELSE ' · '||w.weight_kg||' кг' END||
        COALESCE((SELECT ' · '||group_concat(name||': '||value,', ')
          FROM workout_fields f WHERE f.entry_id=w.id),'')""",
          recorded: 'm.created_at'),
      'FROM workout_entries w LEFT JOIN workout_metadata m ON m.entry_id=w.id');

  add(
      {HistoryKind.focus},
      _columns(
          key: "'focus/'||f.id",
          day: 'f.day',
          kind: "'focus'",
          title: "COALESCE(NULLIF(f.task,''),'Фокус')",
          details: "((f.ends-f.started)/60000)||' мин'",
          recorded: 'f.started',
          cycle: 's.cycle_id',
          source: 's.id'),
      '''FROM focus f LEFT JOIN focus_source_links l ON l.focus_id=f.id
    LEFT JOIN reward_sources s ON s.id=l.source_id
    WHERE f.active=0 OR f.ends<=?''',
      [at.millisecondsSinceEpoch]);

  add(
      {HistoryKind.project},
      _columns(
          key: "'project-step/'||h.step_id",
          day: 'h.day',
          kind: "'project'",
          title: 'st.title',
          details: "'Этап проекта · '||p.title"),
      '''FROM project_step_history h JOIN project_steps st ON st.id=h.step_id
    JOIN projects p ON p.id=st.project_id WHERE st.done=1''');

  add(
      {HistoryKind.project},
      _columns(
          key: "'project-step/'||st.id",
          day: 'l.day',
          kind: "'project'",
          title: 'st.title',
          details: "'Связанный этап проекта · '||p.title",
          minute: 'd.event_minute',
          recorded: 'd.created_at',
          cycle: 's.cycle_id',
          source: 's.id'),
      '''FROM project_step_links l JOIN project_steps st ON st.id=l.step_id
    JOIN projects p ON p.id=st.project_id
    JOIN completions c ON c.activity_id=l.activity_id AND c.day=l.day
    LEFT JOIN completion_details d ON d.activity_id=c.activity_id AND d.day=c.day
    LEFT JOIN completion_source_links cl ON cl.activity_id=c.activity_id AND cl.day=c.day
    LEFT JOIN reward_sources s ON s.id=cl.source_id
    LEFT JOIN project_step_history h ON h.step_id=st.id
    WHERE h.step_id IS NULL''');

  add(
      {HistoryKind.victory},
      _columns(
          key: "'victory/'||p.id",
          day: 'p.won_on',
          kind: "'victory'",
          title: 'COALESCE(d.title,p.title)',
          details:
              "CASE WHEN d.rank IS NULL THEN '' ELSE 'Флешн · '||d.rank||' · ' END||p.memory",
          recorded: 'v.confirmed_at',
          cycle: 's.cycle_id',
          source: 's.id'),
      '''FROM projects p LEFT JOIN project_victory_details v ON v.project_id=p.id
    LEFT JOIN project_source_links l ON l.project_id=p.id
    LEFT JOIN reward_sources s ON s.id=l.source_id
    LEFT JOIN project_source_details d ON d.source_id=s.id
    WHERE p.won_on IS NOT NULL''');

  final oldTime =
      "CASE WHEN d.old_event_minute IS NULL THEN '' ELSE printf(' %02d:%02d',d.old_event_minute/60,d.old_event_minute%60) END";
  final newTime =
      "CASE WHEN d.new_event_minute IS NULL THEN '' ELSE printf(' %02d:%02d',d.new_event_minute/60,d.new_event_minute%60) END";
  add(
      {HistoryKind.correction},
      _columns(
          key: "'completion-change/'||c.id",
          day: _localDay('c.recorded_at'),
          kind: "'correction'",
          title: 'COALESCE(d.title,a.title)',
          recorded: 'c.recorded_at',
          details:
              "CASE WHEN c.new_day IS NULL THEN 'Отметка отменена: '||c.old_day||$oldTime "
              "ELSE 'Исправление: '||c.old_day||$oldTime||' → '||c.new_day||$newTime END",
          cycle: 'q.owner_cycle_id'),
      '''FROM completion_changes c JOIN activities a ON a.id=c.activity_id
    LEFT JOIN completion_change_details d ON d.change_id=c.id
    LEFT JOIN activity_day_claims q ON q.activity_id=c.activity_id AND q.day=c.old_day
    WHERE c.old_day IS NOT NULL''');

  add(
      {HistoryKind.schedule},
      _columns(
          key: "'schedule/'||c.id",
          day: _localDay('c.recorded_at'),
          kind: "'schedule'",
          title:
              "COALESCE((SELECT r.title FROM activity_revisions r WHERE r.activity_id=c.activity_id AND (r.recorded_at IS NULL OR r.recorded_at<=c.recorded_at) ORDER BY COALESCE(r.recorded_at,-9223372036854775808) DESC,r.id DESC LIMIT 1),a.title)",
          details:
              """CASE c.kind WHEN 'move' THEN 'Перенос плана: '||c.old_day||' → '||c.new_day
        WHEN 'pause' THEN 'Пауза с '||c.new_day ELSE 'Возобновление с '||c.new_day END""",
          recorded: 'c.recorded_at'),
      'FROM activity_schedule_changes c JOIN activities a ON a.id=c.activity_id');
  add(
      {HistoryKind.schedule},
      _columns(
          key: "'revision/'||r.id",
          day: _localDay('r.recorded_at'),
          kind: "'schedule'",
          title: 'r.title',
          details:
              "(CASE WHEN r.archived=1 THEN 'В архиве' ELSE 'Карточка сохранена' END)||' · действует с '||r.effective_day",
          recorded: 'r.recorded_at'),
      "FROM activity_revisions r WHERE r.provenance='recorded'");

  final emotionLabels = _labelCase('e.emotion', calendarEmotions);
  add(
      {HistoryKind.mood},
      _columns(
          key: "'mood/'||m.day",
          day: 'm.day',
          kind: "'mood'",
          title: "'Настроение'",
          details:
              """trim(CASE WHEN m.level IS NULL THEN '' ELSE 'Оценка: '||m.level||'/10 · ' END||
        COALESCE((SELECT group_concat(label,', ')||' · ' FROM
          (SELECT $emotionLabels AS label FROM calendar_mood_emotions e
            WHERE e.day=m.day ORDER BY e.emotion)),'')||m.custom_text,' ·')""",
          recorded: 'm.created_at'),
      'FROM calendar_moods m');

  add(
      {HistoryKind.event},
      _columns(
          key: "'event/'||e.id",
          day: 'e.day',
          kind: "'event'",
          title: 'e.title',
          details:
              "${_labelCase('e.kind', calendarEventKinds)}||CASE WHEN trim(e.details)='' THEN '' ELSE ' · '||e.details END",
          minute: 'e.event_minute',
          recorded: 'e.created_at'),
      'FROM calendar_events e');

  final trophyLabels = {
    for (final entry in collectionItems.entries)
      'achievement/${entry.key}': entry.value.$1
  };
  add(
      ledgerHistoryKinds,
      _columns(
          key: "'ledger/'||l.id",
          day: 'l.effective_day',
          kind: """CASE
        WHEN l.entry_type='purchase' THEN 'purchase'
        WHEN l.grant_key LIKE 'achievement/%' AND l.asset='isotret' THEN 'achievement'
        WHEN l.grant_key LIKE 'weekly/%' AND l.asset='isotret' THEN 'streak'
        WHEN l.asset='trait_xp' THEN 'trait' WHEN l.asset='skill_xp' THEN 'skill'
        ELSE l.asset END""",
          title: 'l.reason',
          details:
              """CASE WHEN l.target_tag_id IS NOT NULL THEN COALESCE(t.display_name,'')
      WHEN l.grant_key LIKE 'achievement/%' THEN ${_labelCase('l.grant_key', trophyLabels)}
      ELSE '' END""",
          recorded: 'l.recorded_at',
          cycle: 'l.cycle_id',
          source: 'l.source_id',
          asset: 'l.asset',
          amount: 'l.delta',
          tag: 'l.target_tag_id',
          grant: 'l.grant_key',
          entryType: 'l.entry_type'),
      'FROM reward_ledger l LEFT JOIN progress_tags t ON t.id=l.target_tag_id');

  // V1 retains its real receipt/date; no fabricated XP operation or time.
  final legacyLabels = {
    for (final entry in shopItems.entries) entry.key: entry.value.name
  };
  add(
      {HistoryKind.purchase},
      _columns(
          key: "'legacy-purchase/'||p.item",
          day: 'p.day',
          kind: "'purchase'",
          title: _labelCase('p.item', legacyLabels),
          details: "'Покупка прежнего персонажа'",
          cycle:
              "(SELECT id FROM character_cycles WHERE rule_version='legacy_v1' AND status IN ('active','archived') ORDER BY id DESC LIMIT 1)",
          asset: "'peseta'",
          amount: '-p.price'),
      'FROM purchases p');

  return _HistorySql(parts.join(' UNION ALL '), args);
}

Future<List<HistoryEntry>> _readWindow(DatabaseExecutor db,
    HistoryFilter filter, HistoryCursor? before, int limit, DateTime at) async {
  final categories = filter.categories;
  if (categories != null && categories.isEmpty) return const [];
  final timeline = _timeline(at, categories);
  if (timeline.sql.isEmpty) return const [];
  final clauses = <String>['event_day IS NOT NULL'];
  final args = <Object?>[...timeline.args];
  if (filter.fromDay != null) {
    clauses.add('event_day>=?');
    args.add(filter.fromDay);
  }
  if (filter.throughDay != null) {
    clauses.add('event_day<=?');
    args.add(filter.throughDay);
  }
  if (categories != null) {
    clauses.add('kind IN (${List.filled(categories.length, '?').join(',')})');
    args.addAll(categories.map((kind) => kind.name));
  }
  if (filter.cycleId != null) {
    clauses.add('cycle_id=?');
    args.add(filter.cycleId);
  }
  if (before != null) {
    // Descending strict lexicographic key; entry_key unique across branches.
    clauses.add('''(
      event_day<? OR (event_day=? AND (
        COALESCE(event_minute,-1)<? OR (COALESCE(event_minute,-1)=? AND (
          COALESCE(recorded_at,-9223372036854775808)<? OR (COALESCE(recorded_at,-9223372036854775808)=? AND entry_key<?)
        ))
      ))
    )''');
    args.addAll([
      before.day,
      before.day,
      before.minute,
      before.minute,
      before.recorded,
      before.recorded,
      before.key
    ]);
  }
  args.add(limit);
  final rows = await db.rawQuery('''
    WITH history AS (${timeline.sql})
    SELECT * FROM history WHERE ${clauses.join(' AND ')}
    ORDER BY event_day DESC,COALESCE(event_minute,-1) DESC,
      COALESCE(recorded_at,-9223372036854775808) DESC,entry_key DESC
    LIMIT ?
  ''', args);
  return rows.map(HistoryEntry.fromRow).toList(growable: false);
}

/// Bounded keyset pagination, even when a Cyrillic query requires scanning
/// multiple pages: Dart Unicode lowercasing avoids SQLite NOCASE's ASCII limit.
/// Never loads all events or filters only an already truncated page.
Future<HistoryPage> readHistoryPageIn(DatabaseExecutor db, HistoryFilter filter,
    {HistoryCursor? cursor, int limit = 40, DateTime? at}) async {
  if (limit < 1 || limit > 100) throw RangeError.range(limit, 1, 100, 'limit');
  final time = at ?? DateTime.now();
  final normalized = normalizeHistoryQuery(filter.query);
  final terms = normalized.isEmpty ? const <String>[] : normalized.split(' ');
  final wanted = limit + 1;
  final chunk = terms.isEmpty ? wanted : 64;
  final result = <HistoryEntry>[];
  var scan = cursor;
  while (result.length < wanted) {
    final window = await _readWindow(db, filter, scan, chunk, time);
    if (window.isEmpty) break;
    for (final entry in window) {
      if (_matches(entry, terms)) result.add(entry);
      if (result.length == wanted) break;
    }
    if (result.length == wanted || window.length < chunk) break;
    scan = window.last.cursor;
  }
  final more = result.length > limit;
  final page = List<HistoryEntry>.unmodifiable(result.take(limit));
  // Resume after the last RETURNED match (extra result must not be lost).
  return HistoryPage(page, more ? page.last.cursor : null);
}

Future<HistoryPage> readHistoryPage(HistoryFilter filter,
    {HistoryCursor? cursor, int limit = 40, DateTime? at}) async {
  final db = await openJournal();
  return db.transaction(
      (tx) =>
          readHistoryPageIn(tx, filter, cursor: cursor, limit: limit, at: at),
      exclusive: false);
}

class HistoryCycle {
  const HistoryCycle(
      this.id, this.status, this.ruleVersion, this.startDay, this.closedDay);
  final int id;
  final String status, ruleVersion;
  final String? startDay, closedDay;
  String get label => status == 'archived'
      ? 'Архивный персонаж · ${closedDay ?? 'дата неизвестна'}'
      : 'Текущий персонаж';
}

Future<List<HistoryCycle>> readHistoryCycles() async {
  final db = await openJournal();
  final rows = await db.query('character_cycles',
      where: "status IN ('active','archived')", orderBy: 'id DESC');
  return rows
      .map((r) => HistoryCycle(
          r['id'] as int,
          r['status'] as String,
          r['rule_version'] as String,
          r['start_day'] as String?,
          r['closed_day'] as String?))
      .toList(growable: false);
}

Future<(String?, String?)> readHistoryBounds() async {
  final db = await openJournal();
  final timeline = _timeline(DateTime.now(), null);
  final result = (await db.rawQuery(
          'WITH history AS (${timeline.sql}) SELECT min(event_day) AS first,max(event_day) AS last FROM history',
          timeline.args))
      .single;
  return (result['first'] as String?, result['last'] as String?);
}

Future<(HistoryPage, Map<HistoryKind, int>)> readWeeklyHistory(
    String from, String through,
    {DateTime? at}) async {
  final db = await openJournal();
  final time = at ?? DateTime.now();
  final dateFilter = HistoryFilter(fromDay: from, throughDay: through);
  return db.transaction((tx) async {
    final page = await readHistoryPageIn(tx, dateFilter, at: time);
    final timeline = _timeline(time, null);
    final rows = await tx.rawQuery('''
      WITH history AS (${timeline.sql})
      SELECT kind,count(*) AS count FROM history WHERE event_day BETWEEN ? AND ?
      GROUP BY kind
    ''', [...timeline.args, from, through]);
    return (
      page,
      {
        for (final row in rows)
          HistoryKind.values.byName(row['kind'] as String): row['count'] as int
      }
    );
  }, exclusive: false);
}
