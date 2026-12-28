import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:sqflite/sqflite.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import 'audio_notifications.dart';
import 'journal.dart';
import 'reminder_rules.dart';

export 'reminder_rules.dart';

final _plugin = FlutterLocalNotificationsPlugin();
Future<void>? _initialization;
Future<void> _pendingChange = Future.value();

bool get _native => Platform.isIOS || Platform.isAndroid;

Future<void> _initialize() async {
  zones.initializeTimeZones();
  await _plugin.initialize(
      settings: const InitializationSettings(
    android: AndroidInitializationSettings('ic_reminder'),
    iOS: DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    ),
  ));
}

Future<List<PendingNotificationRequest>> pendingReminders() async {
  try {
    await (_initialization ??= _initialize());
  } catch (_) {
    _initialization = null;
    rethrow;
  }
  return _plugin.pendingNotificationRequests();
}

Future<T> _change<T>(Future<T> Function() operation) {
  final result = _pendingChange.then((_) => operation());
  _pendingChange =
      result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
  return result;
}

class ReminderState {
  final List<ReminderRule> rules;
  final Map<String, ReminderTarget> targets;
  final Map<String, bool> enabled;
  const ReminderState(this.rules, this.targets, this.enabled);

  bool isEnabled(String category) =>
      enabled['all'] != false && enabled[category] != false;
}

Future<ReminderState> readReminderState() async =>
    (await openJournal()).transaction((tx) => _readState(tx));

Future<ReminderState> _readState(DatabaseExecutor db) async {
  final targets = <String, ReminderTarget>{
    for (final name in ['water', 'sleep', 'steps'])
      '$name/0': ReminderTarget(name, 0, reminderCategories[name]!),
  };
  final pauses = await db.query('pauses');
  final revisions = <int, List<ReminderRevision>>{};
  for (final row in await db.query('activity_revisions',
      orderBy: 'effective_day ASC,id ASC')) {
    (revisions[row['activity_id'] as int] ??= []).add((
      effectiveDay: row['effective_day'] as String?,
      title: row['title'] as String,
      start: row['start_day'] as String,
      interval: row['interval_days'] as int,
      archived: row['archived'] == 1,
    ));
  }
  final moves = <int, Map<String, String>>{};
  for (final row in await db.query('activity_occurrence_overrides',
      orderBy: 'activity_id,original_day')) {
    (moves[row['activity_id'] as int] ??= {})[row['original_day'] as String] =
        row['new_day'] as String;
  }
  final today = dayKey(DateTime.now());
  for (final a in await db.query('activities')) {
    final id = a['id'] as int;
    final history = revisions[id] ?? [];
    final active = history
        .where((r) =>
            r.effectiveDay == null || r.effectiveDay!.compareTo(today) <= 0)
        .lastOrNull;
    final target = ReminderTarget(a['habit'] == 1 ? 'habit' : 'daily', id,
        active?.title ?? (a['title'] as String),
        start: a['start_day'] as String,
        interval: a['interval_days'] as int,
        offer: a['offer_day'] as String?,
        revisions: history,
        moves: moves[id] ?? {},
        pauses: [
          for (final p in pauses.where((p) => p['activity_id'] == id))
            (since: p['since'] as String, until: p['until_day'] as String?)
        ]);
    targets[target.group] = target;
  }
  for (final p in await db.query('projects')) {
    final target = ReminderTarget(
        'project', p['id'] as int, p['title'] as String,
        deadline: p['deadline'] as String, won: p['won_on'] != null);
    targets[target.group] = target;
  }
  final rules =
      (await db.query('reminder_rules', orderBy: 'category,entity_id,day'))
          .map(ReminderRule.row)
          .toList();
  final enabled = {
    for (final row in await db.query('reminder_settings'))
      row['category'] as String: row['enabled'] == 1,
  };
  return ReminderState(rules, targets, enabled);
}

class ReminderSyncReport {
  final String? warning;
  final bool? permission;
  final List<ReminderPlan> plans;
  final bool applied;
  const ReminderSyncReport(
      {this.warning,
      this.permission,
      this.plans = const [],
      this.applied = true});
}

Future<bool> _permission({bool request = false}) async {
  if (Platform.isIOS) {
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (request) await ios?.requestPermissions(alert: true, sound: true);
    final status = await ios?.checkPermissions();
    return status?.isEnabled == true && status?.isAlertEnabled == true;
  }
  final android = _plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  if (request) await android?.requestNotificationsPermission();
  return await android?.areNotificationsEnabled() == true;
}

Future<void> _migrateLegacy(
    Database db, List<PendingNotificationRequest> requests) async {
  await db.transaction((tx) async {
    final markers = await tx.query('reminder_meta',
        where: 'key IN (?,?)', whereArgs: ['legacy_migrated', 'reset_needed']);
    if (markers.isNotEmpty) return;
    final state = await _readState(tx);
    for (final request in requests) {
      final rule = legacyReminder(request.payload, state.targets);
      // Never attach an old numeric ID to a different visible target.
      if (rule == null ||
          !matchesLegacyBody(request, state.targets[rule.group]!)) {
        continue;
      }
      await tx.insert('reminder_rules', rule.toRow(),
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await tx.insert('reminder_meta', {'key': 'legacy_migrated', 'value': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace);
  });
}

Future<void> _resetAfterRestore(
    Database db, List<PendingNotificationRequest> requests) async {
  final marker = await db
      .query('reminder_meta', where: 'key=?', whereArgs: ['reset_needed']);
  if (marker.isEmpty) return;
  for (final r in requests.where((r) => ownReminder(r.payload))) {
    await _plugin.cancel(id: r.id);
  }
  await db.delete('reminder_meta', where: 'key=?', whereArgs: ['reset_needed']);
}

const _unsupportedSync = ReminderSyncReport(
    warning: 'Доставка напоминаний проверяется на телефоне.');

Future<ReminderSyncReport> syncReminderRules({bool requestPermission = false}) {
  // Desktop has no OS scheduling to serialize. In particular, do not link a
  // read-only lifecycle refresh to another widget test's completed zone.
  if (!_native) return Future.value(_unsupportedSync);
  return _change(() => _sync(requestPermission: requestPermission));
}

Future<ReminderSyncReport> _sync(
    {bool requestPermission = false, ReminderRule? proposal}) async {
  if (!_native) return _unsupportedSync;
  try {
    final db = await openJournal();
    var pending = await pendingReminders();
    if (proposal != null &&
        (await db.query('reminder_meta',
                where: 'key=?', whereArgs: ['reset_needed']))
            .isNotEmpty) {
      return const ReminderSyncReport(
          applied: false,
          warning: 'Журнал восстановлен. Открой настройки напоминания снова.');
    }
    await _resetAfterRestore(db, pending);
    pending = await pendingReminders();
    await _migrateLegacy(db, pending);
    final current = await readReminderState();
    final state = proposal == null
        ? current
        : ReminderState([
            for (final existing in current.rules)
              if (existing.group != proposal.group ||
                  (!proposal.repeat &&
                      !existing.repeat &&
                      existing.day != proposal.day))
                existing,
            proposal,
          ], current.targets, current.enabled);
    final zone =
        tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier);
    final enabled = proposal == null || state.isEnabled(proposal.category);
    final allowed = await _permission(request: requestPermission && enabled);
    if (proposal != null && enabled && !allowed) {
      return const ReminderSyncReport(
          applied: false,
          permission: false,
          warning: 'Уведомления запрещены. Разреши их в настройках телефона.');
    }
    final foreign = pending.where((r) => !ownReminder(r.payload)).length;
    final slots = (64 - foreign).clamp(0, 64).toInt();
    final sound = await resolveNotificationSound(db);
    if (sound.warning != null) {
      return ReminderSyncReport(
          applied: false, permission: allowed, warning: sound.warning);
    }
    final basePlans = planReminders(
        state.rules, state.targets, state.enabled, zone, DateTime.now(),
        limit: slots);
    final plans = Platform.isIOS
        ? basePlans
            .map((p) => p.withSoundFingerprint(sound.fingerprint))
            .toList()
        : basePlans;
    if (proposal != null &&
        allowed &&
        enabled &&
        !plans.any((p) => p.rule.key == proposal.key) &&
        planReminders(
                [proposal], state.targets, state.enabled, zone, DateTime.now(),
                limit: 1)
            .isNotEmpty) {
      return const ReminderSyncReport(
          applied: false,
          permission: true,
          warning:
              'Очередь iPhone заполнена. Сними одно из запланированных напоминаний.');
    }
    await reconcileReminderQueue(pending, plans, state.targets,
        allowed: allowed,
        preserveUnrelated: proposal != null,
        cancel: (id) => _plugin.cancel(id: id),
        schedule: (id, plan) => _plugin.zonedSchedule(
            id: id,
            title: '21 · Напоминание',
            body: plan.title,
            scheduledDate: plan.when,
            notificationDetails: NotificationDetails(
              android: const AndroidNotificationDetails(
                  'activities', 'Дела и привычки',
                  importance: Importance.high),
              iOS: DarwinNotificationDetails(
                  presentSound: sound.presentSound, sound: sound.basename),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: plan.match,
            payload: plan.payload));
    if (Platform.isIOS) {
      // Remove only generated clips not referenced by confirmed pending requests.
      try {
        final inventory = await pendingReminders();
        await cleanupNotificationSounds(sound, inventory.map((r) => r.payload));
      } catch (_) {
        // Cache cleanup must not falsely report a successful schedule as failed.
      }
    }
    return ReminderSyncReport(
      permission: allowed,
      plans: allowed ? plans : const [],
      warning: !allowed
          ? 'Уведомления запрещены. Правила сохранены. Разреши их в настройках телефона.'
          : state.enabled['all'] == false
              ? 'Все напоминания отключены.'
              : plans.length == slots && state.rules.isNotEmpty
                  ? 'Достигнут лимит очереди iPhone. Дальние даты будут добавляться при открытии приложения.'
                  : null,
    );
  } on ReminderProblem catch (problem) {
    return ReminderSyncReport(applied: false, warning: problem.message);
  } catch (_) {
    return const ReminderSyncReport(
        applied: false,
        warning: 'Не удалось обновить системные напоминания. Повтори попытку.');
  }
}

// Persist only after the proposed system queue was accepted. If a multi-slot
// replacement partially succeeds, rebuild from unchanged saved rules.
Future<ReminderSyncReport> commitReminderEdit({
  required Future<ReminderSyncReport> Function() apply,
  required Future<void> Function() commit,
  required Future<ReminderSyncReport> Function() rollback,
}) async {
  ReminderSyncReport attempted;
  try {
    attempted = await apply();
    if (attempted.applied) {
      await commit();
      return attempted;
    }
  } catch (_) {
    attempted = const ReminderSyncReport(
        applied: false, warning: 'Не удалось сохранить настройку.');
  }
  var restored = false;
  try {
    restored = (await rollback()).applied;
  } catch (_) {}
  return ReminderSyncReport(
      applied: false,
      permission: attempted.permission,
      warning: 'Изменение не сохранено. ${attempted.warning ?? ''} '
          '${restored ? 'Прежние правила сохранены.' : 'Прежние правила сохранены; системную очередь не удалось подтвердить. Повтори обновление.'}');
}

bool _sameGroup(ReminderState before, ReminderState after, String group) {
  List<String> signature(ReminderState s) => [
        for (final r in s.rules.where((r) => r.group == group))
          '${r.key}/${r.time}'
      ]..sort();
  final a = signature(before), b = signature(after);
  final old = before.targets[group], next = after.targets[group];
  return a.join('|') == b.join('|') &&
      old != null &&
      next != null &&
      old.title == next.title &&
      old.start == next.start &&
      old.interval == next.interval &&
      old.deadline == next.deadline &&
      old.offer == next.offer &&
      old.won == next.won &&
      old.pauses.toString() == next.pauses.toString() &&
      old.revisions.toString() == next.revisions.toString() &&
      old.moves.toString() == next.moves.toString();
}

Future<ReminderSyncReport> saveReminderRule(ReminderRule rule,
        {bool requestPermission = true}) =>
    _change(() async {
      // Import old settings once before allowing a new setting to replace them.
      final prepared = await _sync();
      if (!prepared.applied) return prepared;
      final db = await openJournal();
      final state = await readReminderState();
      final target = state.targets[rule.group];
      if (target == null ||
          target.won ||
          (rule.repeat && target.scheduleOn(dayKey(DateTime.now())).archived) ||
          rule.hour < 0 ||
          rule.hour > 23 ||
          rule.minute < 0 ||
          rule.minute > 59 ||
          (rule.repeat &&
              !['habit', 'water', 'sleep'].contains(rule.category))) {
        throw const ReminderProblem('Напоминание недоступно для этой записи.');
      }
      if (!rule.repeat) {
        final date = calendarDay(rule.day);
        final now = DateTime.now();
        if (date == null || !target.eligible(rule.day)) {
          throw const ReminderProblem('Выбери подходящий день по расписанию.');
        }
        final when =
            DateTime(date.year, date.month, date.day, rule.hour, rule.minute);
        if (!when.isAfter(now) ||
            when.hour != rule.hour ||
            when.minute != rule.minute) {
          throw const ReminderProblem('Выбери доступное время в будущем.');
        }
      }
      final report = await commitReminderEdit(
          apply: () =>
              _sync(requestPermission: requestPermission, proposal: rule),
          rollback: () => _sync(),
          commit: () => db.transaction((tx) async {
                final marker = await tx.query('reminder_meta',
                    where: 'key=?', whereArgs: ['reset_needed']);
                if ((_native && marker.isNotEmpty) ||
                    !_sameGroup(state, await _readState(tx), rule.group)) {
                  throw StateError('Reminder target changed');
                }
                await tx.delete('reminder_rules',
                    where: rule.repeat
                        ? 'category=? AND entity_id=?'
                        : 'category=? AND entity_id=? AND repeat=1',
                    whereArgs: [rule.category, rule.entityId]);
                await tx.insert('reminder_rules', rule.toRow(),
                    conflictAlgorithm: ConflictAlgorithm.replace);
              }));
      if (report.applied &&
          !state.isEnabled(rule.category) &&
          report.warning == null) {
        return ReminderSyncReport(
            permission: report.permission,
            plans: report.plans,
            warning: 'Правило сохранено. Категория напоминаний отключена.');
      }
      return report;
    });

Future<ReminderSyncReport> deleteReminderRule(ReminderRule rule) =>
    _change(() async {
      await _sync();
      final db = await openJournal();
      await db.delete('reminder_rules',
          where: 'category=? AND entity_id=? AND day=?',
          whereArgs: [rule.category, rule.entityId, rule.day]);
      return _sync();
    });

Future<ReminderSyncReport> setReminderEnabled(String category, bool enabled) =>
    _change(() async {
      if (category != 'all' && !reminderCategories.containsKey(category)) {
        throw ArgumentError.value(category);
      }
      await _sync();
      final db = await openJournal();
      await db.insert('reminder_settings',
          {'category': category, 'enabled': enabled ? 1 : 0},
          conflictAlgorithm: ConflictAlgorithm.replace);
      return _sync();
    });

Future<void> clearProjectReminders(int id) => _change(() async {
      await _sync();
      final db = await openJournal();
      await db.delete('reminder_rules',
          where: 'category=? AND entity_id=?', whereArgs: ['project', id]);
      final result = await _sync();
      // Project progress remains saved, but the caller may show cancellation failure.
      if (_native && result.permission == null && result.warning != null) {
        throw ReminderProblem(result.warning!);
      }
    });

// Existing public matching helper remains used by the original pure tests.
Iterable<PendingNotificationRequest> remindersFor(
        Iterable<PendingNotificationRequest> requests, String key) =>
    requests.where((r) => r.payload?.startsWith('$key/') == true);

// Kept as the pure transition helper for old one-off/measure requests.
Future<void> editReminderRequests(
  List<PendingNotificationRequest> pending,
  String key, {
  String? measureGroup,
  bool daily = false,
  required bool ios,
  Future<void> Function(int)? save,
  required Future<void> Function(int) cancel,
}) async {
  final ids = {
    for (final r in remindersFor(pending, key)) r.id,
    if (measureGroup != null)
      for (final r in remindersFor(
          pending, daily ? measureGroup : '$measureGroup/daily'))
        r.id,
  };
  if (save != null) {
    var id = ids.firstOrNull;
    if (id == null) {
      if (ios && pending.length >= 64) {
        throw const ReminderProblem(
            'Очередь iPhone заполнена. Сними одно из запланированных напоминаний.');
      }
      final used = pending.map((r) => r.id).toSet();
      var nextId = 1;
      while (used.contains(nextId)) {
        nextId++;
      }
      id = nextId;
    }
    await save(id);
    ids.remove(id);
  }
  for (final id in ids) {
    await cancel(id);
  }
}
