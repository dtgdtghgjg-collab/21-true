import 'package:app21/reminders.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

void main() {
  zones.initializeTimeZones();
  final zone = tz.getLocation('Europe/Berlin');
  final now = DateTime.utc(2027, 1, 1, 7);
  const habit = ReminderRule('habit', 1, '', 9, 0, repeat: true);

  List<ReminderPlan> planned(ReminderTarget target, {int limit = 64}) =>
      planReminders([habit], {target.group: target}, {}, zone, now,
          limit: limit);

  test('Native repeat only when next native date matches habit calendar', () {
    final daily =
        planned(const ReminderTarget('habit', 1, 'Habit', start: '2026-12-30'));
    expect(daily.single.match, DateTimeComponents.time);
    expect(reminderDate(daily.single.when), '2027-01-01');
    final weekly = planned(const ReminderTarget('habit', 1, 'Habit',
        start: '2026-12-31', interval: 7));
    expect(weekly.single.match, DateTimeComponents.dayOfWeekAndTime);
    expect(reminderDate(weekly.single.when), '2027-01-07');
    final future = planned(
        const ReminderTarget('habit', 1, 'Habit',
            start: '2027-01-08', interval: 7),
        limit: 2);
    expect(
        future.map((p) => reminderDate(p.when)), ['2027-01-08', '2027-01-15']);
    expect(future.every((p) => p.match == null), isTrue);
  });

  test('Arbitrary intervals, finite and indefinite pauses are calendar based',
      () {
    final finite = planned(const ReminderTarget('habit', 1, 'Habit',
        start: '2026-12-31',
        interval: 2,
        pauses: [
          (since: '2027-01-02', until: '2027-01-07'),
          (since: '2027-01-10', until: null),
        ]));
    expect(finite.map((p) => reminderDate(p.when)), ['2027-01-08']);
    expect(finite.single.match, isNull);
    final open = planned(const ReminderTarget('habit', 1, 'Habit',
        start: '2026-12-31', pauses: [(since: '2027-01-01', until: null)]));
    expect(open, isEmpty);
    final arbitrary = planned(
        const ReminderTarget('habit', 1, 'Habit',
            start: '2026-12-31', interval: 2),
        limit: 3);
    expect(arbitrary.map((p) => reminderDate(p.when)),
        ['2027-01-02', '2027-01-04', '2027-01-06']);
  });

  test('Category switches and missing/restored entities cannot schedule', () {
    const target = ReminderTarget('habit', 1, 'Habit', start: '2026-12-31');
    final rules = [habit, const ReminderRule('daily', 2, '2027-01-01', 10, 0)];
    expect(
        planReminders(
            rules, {target.group: target}, {'habit': false}, zone, now),
        isEmpty);
    expect(
        planReminders(rules, {target.group: target}, {'all': false}, zone, now),
        isEmpty);
    final plans = planReminders(rules, {target.group: target}, {}, zone, now);
    expect(plans.single.rule.group, 'habit/1');
  });

  test('Legacy payload syntax and categories are isolated', () {
    const target = ReminderTarget('habit', 1, 'Habit', start: '2026-12-31');
    const water = ReminderTarget('water', 0, 'Вода');
    final targets = {target.group: target, water.group: water};
    expect(legacyReminder('1/2027-01-01/09:00', targets)?.category, 'habit');
    expect(legacyReminder('water/daily/09:30', targets)?.repeat, isTrue);
    expect(legacyReminder('10/2027-01-01/09:00', targets), isNull);
    expect(legacyReminder('1/2027-02-30/09:00', targets), isNull);
    expect(legacyReminder('1/2027-01-01/59:30', targets), isNull);
  });

  test('Queue replacement reuses ID; unrelated requests survive failure',
      () async {
    const target = ReminderTarget('habit', 1, 'Habit', start: '2026-12-31');
    const water = ReminderTarget('water', 0, 'Вода');
    final targets = {target.group: target, water.group: water};
    final old = planReminders(
        [habit, const ReminderRule('water', 0, '', 10, 0, repeat: true)],
        targets,
        {},
        zone,
        now);
    final queue = <int, PendingNotificationRequest>{
      3: PendingNotificationRequest(3, null, old[0].title, old[0].payload),
      4: PendingNotificationRequest(4, null, old[1].title, old[1].payload),
      5: const PendingNotificationRequest(5, null, null, 'foreign/unknown'),
    };
    final updated = planReminders(
        [
          habit.withTime(11, 0),
          const ReminderRule('water', 0, '', 10, 0, repeat: true)
        ],
        targets,
        {},
        zone,
        now);
    Future<void> sync({bool fail = false}) =>
        reconcileReminderQueue(queue.values.toList(), updated, targets,
            allowed: true, cancel: (id) async {
          queue.remove(id);
        }, schedule: (id, plan) async {
          if (fail) throw StateError('schedule failed');
          queue[id] =
              PendingNotificationRequest(id, null, plan.title, plan.payload);
        });
    await expectLater(sync(fail: true), throwsStateError);
    expect(queue[3]!.payload, old[0].payload);
    expect(queue[4]!.payload, old[1].payload);
    await sync();
    expect(queue.keys.toSet(), {3, 4, 5});
    expect(queue[3]!.payload, updated.last.payload);
    expect(queue[4]!.payload, old[1].payload);
    await reconcileReminderQueue(queue.values.toList(), [], targets,
        allowed: true, cancel: (id) async {
      queue.remove(id);
    }, schedule: (_, __) async {
      fail('No requests should be scheduled');
    });
    expect(queue.keys, [5]);
  });

  test('Old project body is accepted only if it matches current title', () {
    const target = ReminderTarget('project', 2, 'Босс');
    final legacy = PendingNotificationRequest(
        1, null, 'Срок проекта «Босс» сегодня', 'project/2/2027-01-01/09:00');
    final current = PendingNotificationRequest(1, null, 'Босс', legacy.payload);
    final wrong = PendingNotificationRequest(
        1, null, 'Срок проекта «Другой» сегодня', legacy.payload);
    expect(matchesLegacyBody(legacy, target), isTrue);
    expect(matchesLegacyBody(current, target), isTrue);
    expect(matchesLegacyBody(wrong, target), isFalse);
    expect(reminderBody(target), legacy.body);
    expect(legacyReminder(legacy.payload, {target.group: target})?.group,
        'project/2');
  });

  test(
      'At capacity, mode switch reuses its prior ID and failed schedule '
      'does not cancel old requests', () async {
    const water = ReminderTarget('water', 0, 'Вода');
    final targets = {water.group: water};
    const once = ReminderRule('water', 0, '2027-01-02', 9, 0);
    const repeat = ReminderRule('water', 0, '', 10, 0, repeat: true);
    List<ReminderPlan> plans(ReminderRule r) =>
        planReminders([r], targets, {}, zone, now);
    PendingNotificationRequest item(int id, ReminderPlan p) =>
        PendingNotificationRequest(id, null, p.title, p.payload);
    final old = plans(once).single;
    final queue = <int, PendingNotificationRequest>{
      1: item(1, old),
      for (var i = 2; i <= 64; i++)
        i: PendingNotificationRequest(i, null, null, 'foreign/$i'),
    };
    final cancelled = <int>[];
    Future<void> reconcile(ReminderRule rule, {bool throws = false}) =>
        reconcileReminderQueue(queue.values.toList(), plans(rule), targets,
            allowed: true, preserveUnrelated: true, cancel: (id) async {
          cancelled.add(id);
          queue.remove(id);
        }, schedule: (id, plan) async {
          if (throws) throw StateError('OS refusal');
          queue[id] = item(id, plan);
        });
    await expectLater(reconcile(repeat, throws: true), throwsStateError);
    expect(cancelled, isEmpty);
    expect(queue[1]!.payload, old.payload);
    await reconcile(repeat);
    expect(queue[1]!.payload, plans(repeat).single.payload);
    await expectLater(reconcile(once, throws: true), throwsStateError);
    expect(queue[1]!.payload, plans(repeat).single.payload);
    await reconcile(once);
    expect(queue[1]!.payload, old.payload);
    expect(queue.length, 64);
    expect(cancelled, isEmpty);
  });

  test(
      'Settings commit only after OS acceptance; restoration attempted on '
      'partial refusal or SQL error', () async {
    var committed = 0, restored = 0;
    Future<void> commit() async {
      committed++;
    }

    Future<ReminderSyncReport> rollback() async {
      restored++;
      return const ReminderSyncReport(permission: true);
    }

    final failed = await commitReminderEdit(
        apply: () async =>
            const ReminderSyncReport(applied: false, warning: 'OS refusal'),
        commit: commit,
        rollback: rollback);
    expect(failed.applied, isFalse);
    expect(committed, 0);
    expect(restored, 1);
    final sql = await commitReminderEdit(
        apply: () async => const ReminderSyncReport(permission: true),
        commit: () async {
          throw StateError('SQL failure');
        },
        rollback: rollback);
    expect(sql.applied, isFalse);
    expect(restored, 2);
    final success = await commitReminderEdit(
        apply: () async => const ReminderSyncReport(permission: true),
        commit: commit,
        rollback: rollback);
    expect(success.applied, isTrue);
    expect(committed, 1);
    expect(restored, 2);
  });
}
