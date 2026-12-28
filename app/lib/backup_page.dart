import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'backups.dart';
import 'category_export.dart';
import 'reminders.dart';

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

  Future<void> createCopy() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final created = await backupIfDue(manual: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(created ? 'Копия создана.' : 'Журнал пока пуст.')));
      await refresh();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Не удалось создать копию.';
        });
      }
    }
  }

  Future<bool?> confirmRestore(String description) => showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
              title: const Text('Восстановить журнал?'),
              content: Text('$description '
                  'Системные напоминания будут пересозданы из сохранённых правил. В старых копиях правил может не быть.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Отмена')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Восстановить')),
              ]));

  Future<void> transfer({required bool importing}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (importing) {
        final file = await FilePicker.pickFile(
            type: FileType.custom, allowedExtensions: ['json']);
        if (file == null) return;
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in file.readAsByteStream()) {
          if (bytes.length + chunk.length > maxBackupBytes) {
            throw const FormatException('Размер копии превышает 64 МиБ.');
          }
          bytes.add(chunk);
        }
        final backup = JournalBackup.read(bytes.takeBytes());
        await backup.validate();
        if (!mounted) return;
        final confirm = await confirmRestore(
            'Текущий журнал будет заменён данными из файла «${file.name}» за ${label(backup.created)}. Заметок в копии: ${backup.noteCount}.');
        if (confirm != true || !mounted) return;
        await backup.restore();
        await finishRestore();
      } else {
        final file = await FilePicker.saveFile(
            fileName:
                '21-journal-${DateTime.now().millisecondsSinceEpoch}.json',
            mimeType: 'application/json',
            bytes: await exportJournal());
        if (file != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Копия сохранена в файл.')));
        }
      }
    } on FormatException catch (e) {
      error = 'Не удалось обработать копию. ${e.message}';
    } catch (_) {
      error = importing
          ? 'Не удалось восстановить журнал из файла. Текущие записи сохранены.'
          : 'Не удалось сохранить файл.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> finishRestore() async {
    String? warning;
    try {
      warning = (await syncReminderRules()).warning;
    } catch (_) {
      warning = 'Не удалось обновить системное расписание. '
          'Приложение повторит попытку при открытии.';
    }
    if (!mounted) return;
    if (warning != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Журнал восстановлен. $warning')));
    }
    Navigator.pop(context, true);
  }

  Future<void> restore(DateTime copy) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await validateLocalBackup(copy);
      if (!mounted) return;
      final confirm = await confirmRestore(
          'Записи и прогресс будут заменены данными за ${label(copy)}.');
      if (confirm != true || !mounted) return;
      await restoreBackup(copy);
      await finishRestore();
    } on FormatException catch (e) {
      if (mounted) {
        error = 'Копия не прошла проверку. ${e.message}';
      }
    } catch (_) {
      error = 'Восстановление не удалось. Текущие записи сохранены.';
    } finally {
      if (mounted) setState(() => busy = false);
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
          OutlinedButton.icon(
              onPressed: busy ? null : createCopy,
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Создать копию сейчас')),
          OutlinedButton.icon(
              onPressed: busy ? null : () => transfer(importing: false),
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('Сохранить журнал в файл')),
          OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const CategoryExportPage())),
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text('Экспорт выбранных категорий')),
          OutlinedButton.icon(
              onPressed: busy ? null : () => transfer(importing: true),
              icon: const Icon(Icons.file_download_outlined),
              label: const Text('Восстановить из файла')),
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
