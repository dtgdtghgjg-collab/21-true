import 'package:material_ui/material_ui.dart';

import 'journal.dart';
import 'reminders.dart';

enum _Choice { once, repeat, off }

Future<void> pickReminder(BuildContext context,
    {required String keyPrefix,
    required String title,
    required DateTime day,
    bool allowDaily = false,
    bool habit = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await syncReminderRules();
    final state = await readReminderState();
    final id = int.tryParse(keyPrefix);
    final group = keyPrefix.startsWith('project/')
        ? keyPrefix
        : id != null
            ? (state.targets.containsKey('habit/$id')
                ? 'habit/$id'
                : 'daily/$id')
            : '$keyPrefix/0';
    final target = state.targets[group];
    if (!context.mounted) return;
    if (target == null) {
      throw const ReminderProblem('Запись больше не доступна.');
    }
    final ruleDay = dayKey(day);
    final matching = state.rules.where((rule) => rule.group == group);
    final existing =
        matching.where((r) => !r.repeat && r.day == ruleDay).firstOrNull;
    final repeating = matching.where((r) => r.repeat).firstOrNull;
    final canRepeat = allowDaily || target.category == 'habit';
    final canOnce = target.eligible(ruleDay);
    ReminderRule? initial = existing;
    var repeat = false;
    if (canRepeat || existing != null) {
      final choice = await showDialog<_Choice>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text('$title · напоминания'),
                  scrollable: true,
                  content: Text([
                    if (existing != null) 'Разово $ruleDay в ${existing.time}.',
                    if (repeating != null) 'С повтором в ${repeating.time}.',
                    if (!state.isEnabled(target.category))
                      'Категория уведомлений отключена.',
                    if (canRepeat)
                      'Повтор заменяет разовые напоминания этого задания. Переход на разовое отключит повтор.',
                    if (target.category == 'habit')
                      'Напоминания повторяются по расписанию привычки, без дней паузы.',
                    if (!canOnce) 'Выбранная дата не подходит по расписанию.',
                  ].join('\n\n')),
                  actions: [
                    if (canOnce)
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, _Choice.once),
                          child: Text('Разово · $ruleDay')),
                    if (canRepeat)
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, _Choice.repeat),
                          child: Text(target.category == 'habit'
                              ? 'По расписанию'
                              : 'Каждый день')),
                    if (existing != null || repeating != null)
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, _Choice.off),
                          child: const Text('Отключить')),
                  ]));
      if (choice == null || !context.mounted) return;
      if (choice == _Choice.off) {
        final report = await deleteReminderRule(existing ?? repeating!);
        messenger.showSnackBar(
            SnackBar(content: Text(report.warning ?? 'Напоминание отключено')));
        return;
      }
      repeat = choice == _Choice.repeat;
      initial = repeat ? repeating ?? existing : existing ?? repeating;
    } else if (!canOnce) {
      throw const ReminderProblem('Выбери подходящий день по расписанию.');
    }
    final time = await showTimePicker(
        context: context,
        initialTime: initial == null
            ? TimeOfDay.now()
            : TimeOfDay(hour: initial.hour, minute: initial.minute),
        helpText: repeat
            ? 'Время повторяющегося напоминания'
            : 'Напоминание на $ruleDay');
    if (time == null) return;
    final report = await saveReminderRule(ReminderRule(target.category,
        target.id, repeat ? '' : ruleDay, time.hour, time.minute,
        repeat: repeat));
    messenger.showSnackBar(SnackBar(
        content: Text(report.warning ??
            (repeat
                ? 'Правило повторения сохранено'
                : 'Напоминание сохранено'))));
  } on ReminderProblem catch (problem) {
    messenger.showSnackBar(SnackBar(content: Text(problem.message)));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Не удалось настроить напоминание. Попробуй ещё раз.')));
  }
}
