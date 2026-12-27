import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

final _plugin = FlutterLocalNotificationsPlugin();
Future<void>? _initialization;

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

Future<void> scheduleReminder(
    String key, String title, DateTime day, int hour, int minute) async {
  final zone =
      tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier);
  final when = reminderTime(zone, day, hour, minute, DateTime.now());
  final allowed = Platform.isIOS
      ? await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, sound: true)
      : await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
  if (allowed != true) {
    throw const ReminderProblem(
        'Чтобы получить напоминание, разреши уведомления для «21» в настройках телефона.');
  }
  final pending = await pendingReminders();
  final existing = remindersFor(pending, key).firstOrNull;
  if (Platform.isIOS && existing == null && pending.length >= 64) {
    throw const ReminderProblem(
        'Очередь iPhone заполнена. Сними одно из запланированных напоминаний.');
  }
  var id = existing?.id ?? 1;
  if (existing == null) {
    final used = pending.map((item) => item.id).toSet();
    while (used.contains(id)) {
      id++;
    }
  }
  final time =
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  await _plugin.zonedSchedule(
    id: id,
    title: '21 · Напоминание',
    body: title,
    scheduledDate: when,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails('activities', 'Дела и привычки',
          importance: Importance.high),
      iOS: DarwinNotificationDetails(),
    ),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    payload: '$key/$time',
  );
}

Future<void> cancelReminder(int id) => _plugin.cancel(id: id);

Iterable<PendingNotificationRequest> remindersFor(
        Iterable<PendingNotificationRequest> requests, String key) =>
    requests.where((r) => r.payload?.startsWith('$key/') == true);

Future<void> clearProjectReminders(int id) async {
  for (final request in remindersFor(await pendingReminders(), 'project/$id')) {
    await cancelReminder(request.id);
  }
}
