import 'package:app21/reminders.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

void main() {
  test('Sound fingerprint changes payload, not the queue identity', () async {
    zones.initializeTimeZones();
    const rule = ReminderRule('water', 0, '', 9, 0, repeat: true);
    final old = ReminderPlan(rule, 'Вода', tz.TZDateTime(tz.UTC, 2027, 1, 1, 9),
        DateTimeComponents.time);
    final custom =
        old.withSoundFingerprint('wav-${List.filled(64, 'a').join()}');
    final muted = old.withSoundFingerprint('mute');
    final normal = old.withSoundFingerprint('default');
    for (final p in [old, custom, muted, normal]) {
      final request = PendingNotificationRequest(17, null, p.title, p.payload);
      expect(pendingPlanKey(request, {}), old.key);
      expect(p.rule, same(rule));
      expect(p.when, old.when);
      expect(p.match, old.match);
    }
    expect({old.payload, custom.payload, muted.payload, normal.payload},
        hasLength(4));
    expect(
        pendingPlanKey(
            PendingNotificationRequest(
                17, null, old.title, '${old.payload}/invalid'),
            {}),
        isNull);
    final queue = <int, PendingNotificationRequest>{
      17: PendingNotificationRequest(17, null, old.title, old.payload),
    };
    Future<void> sync(ReminderPlan p, {bool failSchedule = false}) =>
        reconcileReminderQueue(queue.values.toList(), [p], {}, allowed: true,
            cancel: (id) async {
          queue.remove(id);
        }, schedule: (id, plan) async {
          if (failSchedule) {
            throw StateError('failed schedule');
          }
          queue[id] =
              PendingNotificationRequest(id, null, plan.title, plan.payload);
        });
    await expectLater(sync(custom, failSchedule: true), throwsStateError);
    expect(queue[17]?.payload, old.payload);
    await sync(custom);
    expect(queue.keys, [17]);
    expect(queue[17]?.payload, custom.payload);
    await sync(muted);
    expect(queue.keys, [17]);
    expect(queue[17]?.payload, muted.payload);
  });
}
