import 'package:app21/reminders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

void main() {
  zones.initializeTimeZones();
  final zone = tz.getLocation('Europe/Berlin');
  final day = DateTime(2027, 3, 28);
  final now = DateTime.utc(2027, 3, 27);

  test('Победа снимает только напоминания нужного проекта', () {
    final requests = [
      for (final (i, key) in ['project/1', 'project/10', '1', 'steps'].indexed)
        PendingNotificationRequest(i, null, null, '$key/2027-03-28/09:30'),
      PendingNotificationRequest(9, null, null, null),
    ];
    expect(remindersFor(requests, 'project/1').map((r) => r.id), [0]);
    expect(remindersFor(requests, 'project/1/2027-03-28').single.id, 0);
    expect(remindersFor(requests, 'project/1/2027-03-29'), isEmpty);
  });

  test('Выбранные дата и время относятся к часовому поясу телефона', () {
    expect(reminderTime(zone, day, 9, 30, now).toUtc(),
        DateTime.utc(2027, 3, 28, 7, 30));
  });
  test('Пропущенный час и прошедшее время нельзя запланировать', () {
    expect(() => reminderTime(zone, day, 2, 30, now),
        throwsA(isA<ReminderProblem>()));
    expect(() => reminderTime(zone, day, 9, 30, DateTime.utc(2027, 4)),
        throwsA(isA<ReminderProblem>()));
  });
}
