import 'package:material_ui/material_ui.dart';

import 'backups.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  int? days;
  List<DateTime> copies = [];
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh([int? interval]) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (interval != null) await setBackupInterval(interval);
      final settings = await backupSettings();
      days = settings.days;
      copies = settings.copies;
    } catch (_) {
      error = 'Не удалось загрузить настройки копирования.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String label(DateTime time) {
    final format = MaterialLocalizations.of(context);
    return '${format.formatMediumDate(time)}, ${format.formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: true)}';
  }

  Future<void> restore(DateTime copy) async {
    final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Восстановить журнал?'),
                content: Text(
                    'Записи и прогресс будут заменены данными за ${label(copy)}. '
                    'Напоминания телефона сохранят своё расписание.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Восстановить')),
                ]));
    if (confirm != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await restoreBackup(copy);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Восстановление не удалось. Текущие записи сохранены.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Резервные копии')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text(
              'Две последние копии хранятся в приложении на этом устройстве. '
              'Когда подойдёт срок, открой «21» для создания копии.'),
          if (busy) const LinearProgressIndicator(),
          if (days != null)
            ListTile(
              title: const Text('Интервал'),
              trailing: DropdownButton<int>(
                  value: days,
                  items: [
                    for (final d in backupIntervals)
                      DropdownMenuItem(
                          value: d,
                          child: Text(switch (d) {
                            1 => 'Каждый день',
                            3 => 'Раз в 3 дня',
                            _ => 'Раз в неделю'
                          }))
                  ],
                  onChanged: busy ? null : (value) => refresh(value)),
            ),
          if (error != null) ...[
            Text(error!),
            TextButton(
                onPressed: busy ? null : refresh,
                child: const Text('Обновить')),
          ],
          if (!busy && error == null && copies.isEmpty)
            const Text('Первая копия появится после сохранения записей.'),
          for (final copy in copies)
            ListTile(
                title: Text(label(copy)),
                trailing: const Icon(Icons.restore),
                onTap: busy ? null : () => restore(copy)),
        ])),
      ));
}
