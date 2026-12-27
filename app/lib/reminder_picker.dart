import 'package:material_ui/material_ui.dart';
import 'reminders.dart';
import 'journal.dart';

Future<void> pickReminder(BuildContext context,
    {required String keyPrefix,
    required String title,
    required DateTime day}) async {
  final key = '$keyPrefix/${dayKey(day)}';
  final messenger = ScaffoldMessenger.of(context);
  try {
    final requests = await pendingReminders();
    final existing = remindersFor(requests, key).firstOrNull;
    if (!context.mounted) return;
    if (existing != null) {
      final edit = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: Text(
                      'Напоминание на ${existing.payload!.split('/').last}'),
                  content: Text(title),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Отключить')),
                    TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Изменить время')),
                  ]));
      if (edit == null || !context.mounted) return;
      if (!edit) {
        await cancelReminder(existing.id);
        messenger.showSnackBar(
            const SnackBar(content: Text('Напоминание отключено')));
        return;
      }
    }
    final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
        helpText: 'Напоминание на ${dayKey(day)}');
    if (time == null) return;
    await scheduleReminder(key, title, day, time.hour, time.minute);
    messenger.showSnackBar(
        const SnackBar(content: Text('Напоминание запланировано')));
  } on ReminderProblem catch (problem) {
    messenger.showSnackBar(SnackBar(content: Text(problem.message)));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Не удалось настроить напоминание. Попробуй ещё раз.')));
  }
}
