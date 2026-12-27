import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'activities.dart';
import 'backup_page.dart';
import 'backups.dart';
import 'journal.dart';
import 'chronicle.dart';
import 'workouts.dart';

void main() => runApp(
      const MaterialApp(
        locale: Locale('ru'),
        supportedLocales: [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: CalendarScreen(),
      ),
    );

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen>
    with WidgetsBindingObserver {
  final editor = TextEditingController();
  DateTime day = DateTime.now();
  String saved = '';
  bool busy = true;
  bool loaded = false;
  String status = '';

  int tab = 0;
  Timer? backupTimer;
  bool checkingBackup = false;
  bool viewingBackups = false;
  bool backupFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scheduleBackups();
    load(day);
  }

  void scheduleBackups() {
    backupTimer?.cancel();
    checkBackup();
    backupTimer =
        Timer.periodic(const Duration(minutes: 1), (_) => checkBackup());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      scheduleBackups();
    } else {
      backupTimer?.cancel();
    }
  }

  Future<void> checkBackup() async {
    if (checkingBackup || viewingBackups) return;
    checkingBackup = true;
    try {
      await backupIfDue();
      if (mounted && backupFailed) setState(() => backupFailed = false);
    } catch (_) {
      if (mounted && !backupFailed) setState(() => backupFailed = true);
    } finally {
      checkingBackup = false;
    }
  }

  Future<void> showBackups() async {
    viewingBackups = true;
    final restored = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => const BackupPage()));
    viewingBackups = false;
    if (!mounted) return;
    if (restored == true) {
      setState(() => tab = 0);
      await load(day);
      if (mounted && loaded) setState(() => status = 'Журнал восстановлен');
    }
  }

  Future<void> load(DateTime date) async {
    setState(() {
      busy = true;
      loaded = false;
      day = date;
      status = '';
      editor.clear();
    });
    try {
      final db = await openJournal();
      final rows = await db.query(
        'notes',
        where: 'day = ?',
        whereArgs: [dayKey(date)],
      );
      if (!mounted) return;
      saved = rows.isEmpty ? '' : rows.single['body'] as String;
      editor.text = saved;
      loaded = true;
    } catch (_) {
      status = 'Не удалось открыть заметку.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    setState(() => busy = true);
    final body = editor.text;
    try {
      final db = await openJournal();
      await db.insert(
          'notes',
          {
            'day': dayKey(day),
            'body': body,
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
      saved = body;
      status = 'Сохранено на устройстве';
      unawaited(checkBackup());
    } catch (_) {
      status = 'Не удалось сохранить. Попробуй ещё раз.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (mounted && picked != null) await load(picked);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    backupTimer?.cancel();
    editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dirty = loaded && editor.text != saved;
    return Scaffold(
      appBar: AppBar(
          title: Text(['Календарь', 'Дела на день', 'Тренировки'][tab]),
          actions: [
            IconButton(
                onPressed: busy || dirty ? null : showBackups,
                tooltip: 'Резервные копии',
                icon: const Icon(Icons.backup_outlined)),
          ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (index) => setState(() => tab = index),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.calendar_month), label: 'Календарь'),
          NavigationDestination(icon: Icon(Icons.checklist), label: 'Дела'),
          NavigationDestination(
              icon: Icon(Icons.fitness_center), label: 'Тренировки'),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(20),
          children: [
            if (backupFailed)
              const Text(
                  'Не удалось создать резервную копию. Приложение повторит попытку.'),
            OutlinedButton.icon(
              onPressed: busy || dirty ? null : pickDay,
              icon: const Icon(Icons.calendar_month),
              label:
                  Text(MaterialLocalizations.of(context).formatFullDate(day)),
            ),
            const SizedBox(height: 16),
            if (tab == 1)
              Activities(key: ValueKey(dayKey(day)), day: day)
            else if (tab == 2)
              WorkoutLog(key: ValueKey(dayKey(day)), day: day)
            else ...[
              TextField(
                controller: editor,
                enabled: loaded && !busy,
                minLines: 5,
                maxLines: null,
                decoration: const InputDecoration(
                  labelText: 'Заметка о дне',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => status = ''),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: dirty && !busy ? save : null,
                child: const Text('Сохранить'),
              ),
              if (busy) const LinearProgressIndicator(),
              TextButton.icon(
                  onPressed: busy || dirty
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => Chronicle(dayKey(day)))),
                  icon: const Icon(Icons.auto_stories),
                  label: const Text('Журнал персонажа')),
              if (!loaded && !busy)
                TextButton(
                  onPressed: () => load(day),
                  child: const Text('Повторить загрузку'),
                ),
              if (status.isNotEmpty)
                Semantics(liveRegion: true, child: Text(status)),
            ],
          ],
        ),
      ),
    );
  }
}
