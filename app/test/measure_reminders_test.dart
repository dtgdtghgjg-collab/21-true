import 'package:app21/measures.dart';
import 'package:app21/reminders.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

PendingNotificationRequest request(int id, String key, String time) =>
    PendingNotificationRequest(id, null, null, '$key/$time');

void main() {
  zones.initializeTimeZones();

  test('Сон напоминает после ночи; вода и шаги в дату записи', () {
    final date = DateTime(2026, 12, 31);
    expect(measureReminderDay(Measure.sleep, date), DateTime(2027, 1, 1));
    expect(measureReminderDay(Measure.water, date), date);
    expect(measureReminderDay(Measure.steps, date), date);
    expect(measureReminderDay(Measure.sleep, DateTime(2028, 2, 29)),
        DateTime(2028, 3, 1));
  });

  test('Ежедневно: ближайшее будущее местное время, с пропуском часа DST', () {
    final zone = tz.getLocation('Europe/Berlin');
    final now = DateTime.utc(2027, 3, 27, 22);
    // 28 марта в Берлине нет 02:30. Нельзя заменить его на 03:30.
    expect(nextDailyReminder(zone, 2, 30, now).toUtc(),
        DateTime.utc(2027, 3, 29, 0, 30));
    expect(nextDailyReminder(zone, 9, 0, now).toUtc(),
        DateTime.utc(2027, 3, 28, 7));
    final current = DateTime.utc(2027, 3, 28, 7);
    expect(nextDailyReminder(zone, 9, 0, current).toUtc(),
        DateTime.utc(2027, 3, 29, 7));
  });

  test('Разово → ежедневно → правка → разово → отмена без дублей', () async {
    final queue = <int, PendingNotificationRequest>{
      3: request(3, 'water/2027-01-01', '09:00'),
      4: request(4, 'water/2027-01-02', '09:00'),
      5: request(5, 'sleep/daily', '10:00'),
      6: request(6, 'project/3/2027-01-01', '11:00'),
    };
    Future<void> edit(String key, String? time, {bool daily = false}) =>
        editReminderRequests(queue.values.toList(), key,
            measureGroup: 'water',
            daily: daily,
            ios: true,
            save: time == null
                ? null
                : (id) async {
                    queue[id] = request(id, key, time);
                  }, cancel: (id) async {
          queue.remove(id);
        });

    await edit('water/daily', '07:30', daily: true);
    expect(queue.keys, [3, 5, 6]);
    expect(queue[3]!.payload, 'water/daily/07:30');
    await edit('water/daily', '08:00', daily: true);
    expect(queue[3]!.payload, 'water/daily/08:00');
    await edit('water/2027-01-04', '11:15');
    expect(queue.keys, [3, 5, 6]);
    expect(queue[3]!.payload, 'water/2027-01-04/11:15');
    await edit('water/2027-01-04', null);
    expect(queue.keys, [5, 6]);
    await edit('water/daily', '08:30', daily: true);
    await edit('water/2027-01-05', null);
    expect(queue.keys, [5, 6]);
  });

  test(
      'Полная очередь iOS позволяет заменить, но не добавить; '
      'при ошибке прежнее расписание сохраняется', () async {
    final full = [
      for (var i = 1; i < 64; i++) request(i, 'project/$i/2027-01-01', '07:30'),
      request(64, 'sleep/2027-01-01', '08:00'),
    ];
    int? saved;
    final removed = <int>[];
    Future<void> apply(String group, {bool fail = false}) =>
        editReminderRequests(full, '$group/daily',
            measureGroup: group, daily: true, ios: true, save: (id) async {
          if (fail) throw StateError('not scheduled');
          saved = id;
        }, cancel: (id) async {
          removed.add(id);
        });
    await expectLater(apply('water'), throwsA(isA<ReminderProblem>()));
    expect(saved, isNull);
    await apply('sleep');
    expect(saved, 64);
    full.add(request(65, 'sleep/2027-01-02', '08:00'));
    await expectLater(apply('sleep', fail: true), throwsStateError);
    expect(removed, isEmpty);
  });
}
