import 'package:material_ui/material_ui.dart';

import 'reminders.dart';

class ReminderPage extends StatefulWidget {
  const ReminderPage({super.key});
  @override
  State<ReminderPage> createState() => _ReminderPageState();
}

class _ReminderPageState extends State<ReminderPage> {
  ReminderState? data;
  ReminderSyncReport? report;
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh(
      [Future<ReminderSyncReport> Function()? operation]) async {
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      report =
          operation == null ? await syncReminderRules() : await operation();
      data = await readReminderState();
    } on ReminderProblem catch (problem) {
      error = problem.message;
    } catch (_) {
      error = 'Не удалось загрузить или изменить настройки напоминаний.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(ReminderRule rule) async {
    final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: rule.hour, minute: rule.minute));
    if (time != null && mounted) {
      await refresh(() => saveReminderRule(
          rule.withTime(time.hour, time.minute),
          requestPermission: false));
    }
  }

  String delivery(ReminderRule rule) {
    if (data?.isEnabled(rule.category) != true) return 'Категория отключена.';
    final planned =
        report?.plans.where((p) => p.rule.key == rule.key).toList() ?? [];
    if (planned.isEmpty) return 'Нет запланированных уведомлений.';
    if (planned.first.match != null) {
      return 'Системный повтор · ближайшее ${reminderDate(planned.first.when)}.';
    }
    if (rule.repeat) {
      return 'Запланировано ${planned.length} до ${reminderDate(planned.last.when)}. Открывай приложение для пополнения.';
    }
    return 'Запланировано на ${reminderDate(planned.first.when)}.';
  }

  @override
  Widget build(BuildContext context) {
    final state = data;
    return Scaffold(
        appBar: AppBar(title: const Text('Напоминания')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          if (report?.warning != null) Text(report!.warning!),
          ListTile(
              title: const Text('Разрешение системы'),
              subtitle: Text(report?.permission == true
                  ? 'Разрешено'
                  : report?.permission == false
                      ? 'Не разрешено'
                      : 'Не проверено'),
              trailing: TextButton(
                  onPressed: busy
                      ? null
                      : () => refresh(
                          () => syncReminderRules(requestPermission: true)),
                  child: const Text('Проверить'))),
          if (state != null) ...[
            SwitchListTile(
                title: const Text('Все напоминания'),
                subtitle: const Text('Правила сохраняются при выключении.'),
                value: state.enabled['all'] != false,
                onChanged: busy
                    ? null
                    : (v) => refresh(() => setReminderEnabled('all', v))),
            for (final entry in reminderCategories.entries)
              SwitchListTile(
                  title: Text(entry.value),
                  value: state.enabled[entry.key] != false,
                  onChanged: busy
                      ? null
                      : (v) => refresh(() => setReminderEnabled(entry.key, v))),
            const Divider(),
            const ListTile(
                title: Text('Запланированные правила'),
                subtitle: Text(
                    'Повторы с произвольным интервалом и паузами пополняются при открытии приложения.')),
            if (state.rules.isEmpty)
              const ListTile(title: Text('Пока нет правил')),
            for (final rule in state.rules)
              ListTile(
                  title: Text(state.targets[rule.group]?.title ??
                      'Недоступная запись · ${reminderCategories[rule.category]}'),
                  subtitle: Text(
                      '${rule.repeat ? 'С повтором' : rule.day} · ${rule.time}\n${delivery(rule)}'),
                  onTap: busy ? null : () => edit(rule),
                  trailing: IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Удалить правило',
                      onPressed: busy
                          ? null
                          : () => refresh(() => deleteReminderRule(rule)))),
          ],
          TextButton(
              onPressed: busy ? null : () => refresh(),
              child: const Text('Обновить')),
        ]));
  }
}
