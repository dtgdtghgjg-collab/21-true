import 'package:app21/reminder_rules.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

void main() {
  zones.initializeTimeZones();
  final zone = tz.getLocation('Europe/Berlin');
  final now = DateTime.utc(2027, 1, 1, 7);
  const repeat = ReminderRule('habit', 1, '', 9, 0, repeat: true);
  List<ReminderPlan> plan(ReminderTarget target,
          {int limit = 3, List<ReminderRule> rules = const [repeat]}) =>
      planReminders(rules, {target.group: target}, {}, zone, now, limit: limit);
  List<String> dates(List<ReminderPlan> plans) =>
      plans.map((p) => reminderDate(p.when)).toList();

  test('Редакция на сегодня с будущим стартом не оставляет прежний график', () {
    const target =
        ReminderTarget('habit', 1, 'Habit', start: '2026-12-28', revisions: [
      (
        effectiveDay: null,
        title: 'Habit',
        start: '2026-12-28',
        interval: 1,
        archived: false
      ),
      (
        effectiveDay: '2027-01-01',
        title: 'Новое название',
        start: '2027-01-04',
        interval: 2,
        archived: false
      ),
    ]);
    final plans = plan(target);
    expect(dates(plans), ['2027-01-04', '2027-01-06', '2027-01-08']);
    expect(plans.every((p) => p.match == null && p.title == 'Новое название'),
        isTrue);
    expect(target.eligible('2027-01-01'), isFalse);
    expect(target.eligible('2026-12-31'), isTrue);
  });

  test('Последняя правка в тот же день побеждает, native daily сохраняется',
      () {
    const target =
        ReminderTarget('habit', 1, 'Habit', start: '2026-12-28', revisions: [
      (
        effectiveDay: '2027-01-01',
        title: 'Первая',
        start: '2027-02-01',
        interval: 7,
        archived: false
      ),
      (
        effectiveDay: '2027-01-01',
        title: 'Вторая',
        start: '2027-01-01',
        interval: 1,
        archived: false
      ),
    ]);
    final plans = plan(target);
    expect(plans.single.match, DateTimeComponents.time);
    expect(plans.single.title, 'Вторая');
    expect(dates(plans), ['2027-01-01']);
  });

  test('Архив сохраняет исторические дни, но скрывает будущие уведомления', () {
    const target =
        ReminderTarget('habit', 1, 'Habit', start: '2026-12-28', revisions: [
      (
        effectiveDay: '2027-01-01',
        title: 'Habit',
        start: '2026-12-28',
        interval: 1,
        archived: true
      ),
    ]);
    expect(plan(target), isEmpty);
    expect(target.eligible('2026-12-31'), isTrue);
    expect(target.eligible('2027-01-01'), isFalse);
  });

  test('Перенос недельной привычки включает новую дату и выключает native', () {
    const target = ReminderTarget('habit', 1, 'Habit',
        start: '2026-12-31', interval: 7, moves: {'2027-01-07': '2027-01-08'});
    final plans = plan(target);
    expect(dates(plans), ['2027-01-08', '2027-01-14', '2027-01-21']);
    expect(plans.every((p) => p.match == null), isTrue);
    expect(target.eligible('2027-01-07'), isFalse);
    expect(target.eligible('2027-01-08'), isTrue);
    expect(
        plan(target, rules: const [
          ReminderRule('habit', 1, '2027-01-07', 9, 0),
          ReminderRule('habit', 1, '2027-01-08', 9, 0),
        ]).map((p) => p.rule.day),
        ['2027-01-08']);
  });

  test('Пауза блокирует destination, old day не возрождается', () {
    const target = ReminderTarget('habit', 1, 'Habit',
        start: '2026-12-31',
        interval: 7,
        moves: {'2027-01-07': '2027-01-08'},
        pauses: [(since: '2027-01-08', until: '2027-01-09')]);
    expect(dates(plan(target)), ['2027-01-14', '2027-01-21', '2027-01-28']);
    expect(target.eligible('2027-01-07'), isFalse);
    expect(target.eligible('2027-01-08'), isFalse);
  });

  test('Прошлый перенос не лишает future native weekly', () {
    const target = ReminderTarget('habit', 1, 'Habit',
        start: '2026-12-24', interval: 7, moves: {'2026-12-24': '2026-12-25'});
    final plans = plan(target);
    expect(plans.single.match, DateTimeComponents.dayOfWeekAndTime);
    expect(dates(plans), ['2027-01-07']);
  });

  test('Будущая revision меняет цикл, перебор прыгает через паузу', () {
    const target =
        ReminderTarget('habit', 1, 'Habit', start: '2026-12-28', revisions: [
      (
        effectiveDay: '2027-01-04',
        title: 'Новый',
        start: '2027-01-04',
        interval: 7,
        archived: false
      )
    ], pauses: [
      (since: '2027-01-02', until: '2027-01-04')
    ]);
    final plans = plan(target);
    expect(dates(plans), ['2027-01-01', '2027-01-04', '2027-01-11']);
    expect(plans.map((p) => p.title), ['Habit', 'Новый', 'Новый']);
    expect(plans.every((p) => p.match == null), isTrue);
  });
}
