// Calendar rules for local reminders. OS notification IDs are not data IDs.
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

const reminderCategories = {
  'daily': 'Дейлики',
  'habit': 'Привычки',
  'water': 'Вода',
  'sleep': 'Сон',
  'steps': 'Шаги',
  'project': 'Проекты',
};

String reminderDate(DateTime d) => d.toIso8601String().split('T').first;

DateTime? calendarDay(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null || reminderDate(parsed) != value) return null;
  return DateTime.utc(parsed.year, parsed.month, parsed.day);
}

String reminderClock(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

class ReminderRule {
  final String category, day;
  final int entityId, hour, minute;
  final bool repeat;
  const ReminderRule(
      this.category, this.entityId, this.day, this.hour, this.minute,
      {this.repeat = false});

  factory ReminderRule.row(Map<String, Object?> r) => ReminderRule(
      r['category'] as String,
      r['entity_id'] as int,
      r['day'] as String,
      r['hour'] as int,
      r['minute'] as int,
      repeat: r['repeat'] == 1);

  String get group => '$category/$entityId';
  String get key => '$group/${repeat ? 'repeat' : day}';
  String get time => reminderClock(hour, minute);

  Map<String, Object?> toRow() => {
        'category': category,
        'entity_id': entityId,
        'day': day,
        'hour': hour,
        'minute': minute,
        'repeat': repeat ? 1 : 0,
      };

  ReminderRule withTime(int h, int m) =>
      ReminderRule(category, entityId, day, h, m, repeat: repeat);
}

// Definitions are supplied in effective_day ASC, id ASC order. The nullable
// day is the legacy baseline; it must not invent an effective date.
typedef ReminderRevision = ({
  String? effectiveDay,
  String title,
  String start,
  int interval,
  bool archived
});

class ReminderTarget {
  final String category, title;
  final int id;
  final String? start, offer, deadline;
  final int interval;
  final bool won;
  final List<({String since, String? until})> pauses;
  final List<ReminderRevision> revisions;
  final Map<String, String> moves;
  const ReminderTarget(
    this.category,
    this.id,
    this.title, {
    this.start,
    this.offer,
    this.deadline,
    this.interval = 1,
    this.won = false,
    this.pauses = const [],
    this.revisions = const [],
    this.moves = const {},
  });

  String get group => '$category/$id';

  ({String title, String? start, int interval, bool archived}) scheduleOn(
      String day) {
    var effective =
        (title: title, start: start, interval: interval, archived: false);
    for (final revision in revisions) {
      if (revision.effectiveDay == null ||
          revision.effectiveDay!.compareTo(day) <= 0) {
        effective = (
          title: revision.title,
          start: revision.start,
          interval: revision.interval,
          archived: revision.archived
        );
      } else {
        break;
      }
    }
    return effective;
  }

  ({String since, String? until})? pauseOn(String day) => pauses
      .where((p) =>
          p.since.compareTo(day) <= 0 &&
          (p.until == null || p.until!.compareTo(day) > 0))
      .firstOrNull;

  bool eligible(String day) {
    if (won ||
        (offer != null && offer != day) ||
        (deadline != null && deadline != day)) {
      return false;
    }
    if (start != null) {
      final schedule = scheduleOn(day);
      if (schedule.archived || pauseOn(day) != null) return false;
      // The move operation rejects chains and collisions. An explicit
      // incoming occurrence can be off-cadence; its old date stays excluded.
      if (moves.containsKey(day)) return false;
      if (moves.values.contains(day)) return true;
      final date = calendarDay(day), first = calendarDay(schedule.start ?? '');
      if (date == null ||
          first == null ||
          schedule.interval < 1 ||
          date.isBefore(first) ||
          date.difference(first).inDays % schedule.interval != 0) {
        return false;
      }
    }
    return true;
  }

  bool hasFutureExceptions(String today) =>
      revisions.any((r) =>
          r.effectiveDay != null && r.effectiveDay!.compareTo(today) > 0) ||
      moves.entries.any((m) =>
          m.key.compareTo(today) >= 0 || m.value.compareTo(today) >= 0) ||
      pauses.any((p) => p.until == null || p.until!.compareTo(today) > 0);

  // Find the first active date without scanning across a long pause or a long
  // arbitrary interval. Merge incoming overrides with a segment's cadence.
  DateTime? nextEligibleDay(DateTime from, DateTime end) {
    if (won || start == null || !from.isBefore(end)) return null;
    final offered = calendarDay(offer ?? '');
    if (offer != null) {
      return offered != null &&
              !offered.isBefore(from) &&
              offered.isBefore(end) &&
              eligible(offer!)
          ? offered
          : null;
    }
    DateTime? moved;
    for (final value in moves.values) {
      final date = calendarDay(value);
      if (date != null &&
          !date.isBefore(from) &&
          date.isBefore(end) &&
          eligible(value) &&
          (moved == null || date.isBefore(moved))) {
        moved = date;
      }
    }
    // Only look for regular dates that precede the nearest explicit move.
    final boundaryLimit = moved ?? end;
    var cursor = from;
    while (cursor.isBefore(boundaryLimit)) {
      final key = reminderDate(cursor);
      var boundary = boundaryLimit;
      for (final revision in revisions) {
        final next = calendarDay(revision.effectiveDay ?? '');
        if (next != null && next.isAfter(cursor) && next.isBefore(boundary)) {
          boundary = next;
        }
      }
      final schedule = scheduleOn(key);
      final anchor = calendarDay(schedule.start ?? '');
      final interval = schedule.interval;
      if (schedule.archived ||
          anchor == null ||
          interval < 1 ||
          interval > end.difference(DateTime.utc(1899)).inDays) {
        cursor = boundary;
        continue;
      }
      final DateTime candidate;
      if (cursor.isBefore(anchor)) {
        candidate = anchor;
      } else {
        final elapsed = cursor.difference(anchor).inDays;
        candidate = cursor
            .add(Duration(days: (interval - elapsed % interval) % interval));
      }
      if (!candidate.isBefore(boundary)) {
        cursor = boundary;
        continue;
      }
      final date = reminderDate(candidate);
      if (eligible(date)) return candidate;
      final pause = pauseOn(date);
      if (pause != null) {
        final until = calendarDay(pause.until ?? '');
        if (until == null || !until.isAfter(candidate)) return moved;
        cursor = until;
      } else {
        cursor = candidate.add(const Duration(days: 1));
      }
    }
    return moved;
  }
}

class ReminderPlan {
  final ReminderRule rule;
  final String title;
  final tz.TZDateTime when;
  final DateTimeComponents? match;
  final String? soundFingerprint;
  const ReminderPlan(this.rule, this.title, this.when,
      [this.match, this.soundFingerprint]);

  ReminderPlan withSoundFingerprint(String value) =>
      ReminderPlan(rule, title, when, match, value);

  String get occurrence => match == DateTimeComponents.time
      ? 'daily'
      : match == DateTimeComponents.dayOfWeekAndTime
          ? 'weekly-${when.weekday}'
          : reminderDate(when);
  String get key => '21/${rule.key}/$occurrence';
  String get payload =>
      '$key/${rule.time}/${Uri.encodeComponent(when.location.name)}'
      '${soundFingerprint == null ? '' : '/$soundFingerprint'}';
}

class ReminderProblem implements Exception {
  final String message;
  const ReminderProblem(this.message);
}

tz.TZDateTime reminderTime(
    tz.Location zone, DateTime day, int hour, int minute, DateTime now) {
  final when = tz.TZDateTime(zone, day.year, day.month, day.day, hour, minute);
  if (when.year != day.year ||
      when.month != day.month ||
      when.day != day.day ||
      when.hour != hour ||
      when.minute != minute ||
      !when.isAfter(now)) {
    throw const ReminderProblem('Выбери доступное время в будущем.');
  }
  return when;
}

tz.TZDateTime nextDailyReminder(
    tz.Location zone, int hour, int minute, DateTime now) {
  final today = tz.TZDateTime.from(now, zone);
  for (var offset = 0; offset < 3; offset++) {
    final day = DateTime.utc(today.year, today.month, today.day + offset);
    try {
      return reminderTime(zone, day, hour, minute, now);
    } on ReminderProblem {
      continue;
    }
  }
  throw const ReminderProblem('Выбери доступное время.');
}

// Old one-shot payloads only belong to the current journal before its first
// restore. Do not infer associations after a replacement of the database.
ReminderRule? legacyReminder(
    String? payload, Map<String, ReminderTarget> targets) {
  final parts = payload?.split('/') ?? [];
  if (parts.length != 3 && parts.length != 4) return null;
  final clock = parts.last.split(':');
  if (clock.length != 2) return null;
  final h = int.tryParse(clock.first), m = int.tryParse(clock.last);
  if (h == null || h < 0 || h > 23 || m == null || m < 0 || m > 59) return null;
  String? category;
  int id = 0;
  if (parts.length == 4 && parts.first == 'project') {
    category = 'project';
    id = int.tryParse(parts[1]) ?? 0;
  } else if (parts.length == 3 &&
      ['water', 'sleep', 'steps'].contains(parts.first)) {
    category = parts.first;
  } else if (parts.length == 3 && (int.tryParse(parts.first) ?? 0) > 0) {
    id = int.parse(parts.first);
    category = targets.containsKey('habit/$id') ? 'habit' : 'daily';
  }
  if (category == null) return null;
  final date = parts[parts.length - 2];
  final repeat =
      date == 'daily' && (category == 'water' || category == 'sleep');
  if ((!repeat && calendarDay(date) == null) ||
      !targets.containsKey('$category/$id')) {
    return null;
  }
  return ReminderRule(category, id, repeat ? '' : date, h, m, repeat: repeat);
}

String reminderBody(ReminderTarget target, {String? day}) =>
    target.category == 'project'
        ? 'Срок проекта «${target.title}» сегодня'
        : day == null
            ? target.title
            : target.scheduleOn(day).title;

bool matchesLegacyBody(
        PendingNotificationRequest request, ReminderTarget target) =>
    request.body == target.title || request.body == reminderBody(target);

bool ownReminder(String? payload) {
  if (payload == null) return false;
  if (payload.startsWith('21/')) return true;
  final parts = payload.split('/');
  return (parts.length == 4 && parts.first == 'project') ||
      (parts.length == 3 &&
          (int.tryParse(parts.first) != null ||
              ['water', 'sleep', 'steps'].contains(parts.first)));
}

List<ReminderPlan> planReminders(
    Iterable<ReminderRule> rules,
    Map<String, ReminderTarget> targets,
    Map<String, bool> enabled,
    tz.Location zone,
    DateTime now,
    {int limit = 64}) {
  if (enabled['all'] == false || limit <= 0) return [];
  final localNow = tz.TZDateTime.from(now, zone);
  final today = DateTime.utc(localNow.year, localNow.month, localNow.day);
  final end = DateTime.utc(2201);
  final result = <ReminderPlan>[];
  final recurring = {
    for (final r in rules.where((r) => r.repeat)) r.group,
  };
  for (final r in rules) {
    final target = targets[r.group];
    if (target == null ||
        target.won ||
        enabled[r.category] == false ||
        r.hour < 0 ||
        r.hour > 23 ||
        r.minute < 0 ||
        r.minute > 59) {
      continue;
    }
    tz.TZDateTime? at(DateTime day) {
      if (!target.eligible(reminderDate(day))) return null;
      try {
        return reminderTime(zone, day, r.hour, r.minute, now);
      } on ReminderProblem {
        return null;
      }
    }

    void add(tz.TZDateTime when, [DateTimeComponents? match]) =>
        result.add(ReminderPlan(
            r, reminderBody(target, day: reminderDate(when)), when, match));
    if (!r.repeat) {
      if (recurring.contains(r.group)) continue;
      final date = calendarDay(r.day);
      final when = date == null ? null : at(date);
      if (when != null) add(when);
      continue;
    }
    if (r.category == 'water' || r.category == 'sleep') {
      add(nextDailyReminder(zone, r.hour, r.minute, now),
          DateTimeComponents.time);
      continue;
    }
    if (r.category != 'habit') continue;
    var date = target.nextEligibleDay(today, end);
    var emitted = 0;
    while (date != null && emitted < limit) {
      final when = at(date);
      if (when != null) {
        final schedule = target.scheduleOn(reminderDate(date));
        final anchor = calendarDay(schedule.start ?? '');
        final interval = schedule.interval;
        final match = interval == 1
            ? DateTimeComponents.time
            : interval == 7
                ? DateTimeComponents.dayOfWeekAndTime
                : null;
        // Native repeats cannot wait for a future start or skip a dated move.
        if (match != null &&
            anchor != null &&
            target.offer == null &&
            !date.isAfter(today.add(Duration(days: interval))) &&
            !target.hasFutureExceptions(reminderDate(today)) &&
            emitted == 0) {
          final nativeDay = today.add(Duration(
              days: interval == 1
                  ? 0
                  : (anchor.weekday - today.weekday + 7) % 7));
          tz.TZDateTime? nextNative;
          for (var i = 0; i < 3; i++) {
            try {
              nextNative = reminderTime(
                  zone,
                  nativeDay.add(Duration(days: i * interval)),
                  r.hour,
                  r.minute,
                  now);
              break;
            } on ReminderProblem {
              continue;
            }
          }
          if (when == nextNative) {
            add(when, match);
            break;
          }
        }
        add(when);
        emitted++;
      }
      date = target.nextEligibleDay(date.add(const Duration(days: 1)), end);
    }
  }
  result.sort((a, b) {
    final time = a.when.compareTo(b.when);
    return time != 0 ? time : a.key.compareTo(b.key);
  });
  return result.take(limit).toList();
}

String? pendingPlanKey(
    PendingNotificationRequest request, Map<String, ReminderTarget> targets) {
  final payload = request.payload;
  if (payload == null) return null;
  if (payload.startsWith('21/')) {
    final parts = payload.split('/');
    // Keep old queue keys; iOS sound fingerprint extends only the payload.
    if (parts.length == 7 ||
        (parts.length == 8 &&
            RegExp(r'^(default|mute|wav-[a-f0-9]{64})$')
                .hasMatch(parts.last))) {
      return parts.take(5).join('/');
    }
    return null;
  }
  final rule = legacyReminder(payload, targets);
  if (rule == null) return null;
  return '21/${rule.key}/${rule.repeat ? 'daily' : rule.day}';
}

// Allocate all replacements before touching the OS queue. A mode change
// can reuse an ID in its group, even at the iOS 64-slot limit.
Future<void> reconcileReminderQueue(
  List<PendingNotificationRequest> pending,
  List<ReminderPlan> plans,
  Map<String, ReminderTarget> targets, {
  required bool allowed,
  required Future<void> Function(int) cancel,
  required Future<void> Function(int, ReminderPlan) schedule,
  bool preserveUnrelated = false,
  int capacity = 64,
}) async {
  final own = pending.where((r) => ownReminder(r.payload)).toList();
  final keys = {for (final r in own) r.id: pendingPlanKey(r, targets)};
  final reserved = <int>{};
  final assigned = <String, int>{};
  final operations = <({int id, ReminderPlan plan})>[];
  // Exact matches need no changes. Reserve them before replacing anything.
  for (final plan in plans) {
    final same = own
        .where((r) =>
            !reserved.contains(r.id) &&
            keys[r.id] == plan.key &&
            r.payload == plan.payload &&
            r.body == plan.title)
        .firstOrNull;
    if (same != null) {
      reserved.add(same.id);
      assigned[plan.key] = same.id;
    }
  }
  if (allowed) {
    void replace(ReminderPlan plan, int id) {
      assigned[plan.key] = id;
      reserved.add(id);
      operations.add((id: id, plan: plan));
    }

    // Assign every same-key replacement before consuming obsolete group IDs.
    for (final plan in plans.where((p) => !assigned.containsKey(p.key))) {
      final old = own
          .where((r) => !reserved.contains(r.id) && keys[r.id] == plan.key)
          .firstOrNull;
      if (old != null) replace(plan, old.id);
    }
    final used = pending.map((r) => r.id).toSet();
    for (final plan in plans.where((p) => !assigned.containsKey(p.key))) {
      final old = own
          .where((r) =>
              !reserved.contains(r.id) &&
              keys[r.id]?.startsWith('21/${plan.rule.group}/') == true)
          .firstOrNull;
      if (old != null) {
        replace(plan, old.id);
        continue;
      }
      if (used.length < capacity) {
        var id = 1;
        while (used.contains(id)) {
          id++;
        }
        used.add(id);
        replace(plan, id);
        continue;
      }
      // On an explicit edit, do not evict another group's reminder to make
      // a new rule fit. An ordinary reconciliation may recycle stale slots.
      final stale = !preserveUnrelated
          ? own.where((r) => !reserved.contains(r.id)).firstOrNull
          : null;
      if (stale == null) {
        throw const ReminderProblem(
            'Очередь iPhone заполнена. Сними одно из запланированных напоминаний.');
      }
      replace(plan, stale.id);
    }
    // Scheduling under an existing ID replaces that request. Only after all
    // new requests succeed do we cancel obsolete records; on failure the caller
    // resynchronizes from the unchanged persisted rules.
    for (final op in operations) {
      await schedule(op.id, op.plan);
    }
  }
  for (final r in own.where((r) => !reserved.contains(r.id))) {
    await cancel(r.id);
  }
}
