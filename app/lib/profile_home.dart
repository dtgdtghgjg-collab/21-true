import 'package:material_ui/material_ui.dart';

import 'activity_progress.dart';
import 'journal.dart';
import 'personal_profile.dart';
import 'workouts.dart';

class ProfileHome extends StatelessWidget {
  const ProfileHome(
      {super.key,
      required this.progress,
      required this.day,
      required this.restoreRevision,
      required this.onWorkouts,
      required this.onCharacterArchive,
      this.onCodex,
      required this.onProgress,
      this.onAnalytics,
      this.onAudioSettings,
      this.onWallpaperSettings,
      this.onAppIconSettings,
      required this.onChronicle,
      this.onNoteArchive,
      this.onDeveloperDiagnostics,
      required this.onReminders,
      required this.onBackups});
  final ActivityProgress? progress;
  final DateTime day;
  final int restoreRevision;
  final VoidCallback? onWorkouts,
      onBackups,
      onCharacterArchive,
      onCodex,
      onAnalytics,
      onAudioSettings,
      onWallpaperSettings,
      onAppIconSettings,
      onNoteArchive,
      onDeveloperDiagnostics;
  final VoidCallback onProgress, onChronicle, onReminders;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return ListView(padding: const EdgeInsets.all(16), children: [
      PersonalProfileCard(key: ValueKey(restoreRevision)),
      if (p != null)
        Card(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Уровень ${p.level} · Ранг ${p.rank}',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: p.levelXp / p.levelCostXp),
                      const SizedBox(height: 6),
                      Text(
                          '${p.xp} XP всего · Серия дейликов: ${p.dailyStreakOn(DateTime.now())} дн.'),
                      Text(
                          'Выполнено дел: ${p.activities} · Достижений: ${p.milestones.length}'),
                      for (final e in (p.milestones.entries.toList()
                            ..sort((a, b) => b.value.compareTo(a.value)))
                          .take(3))
                        Text('🏆 ${e.key}'),
                    ]))),
      ListTile(
          leading: const Icon(Icons.person_outline),
          title: const Text('Персонаж и архив'),
          subtitle:
              const Text('Создание персонажа и просмотр сохранённых циклов'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onCharacterArchive),
      if (onCodex != null)
        ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: const Text('Кодекс'),
            subtitle: const Text('Персонажи, предметы, достижения и коллекции'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onCodex),
      ListTile(
          leading: const Icon(Icons.insights),
          title: const Text('Прогресс и статистика'),
          subtitle: const Text('Уровни, ранги, XP, достижения и история валют'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onProgress),
      if (onAnalytics != null)
        ListTile(
            leading: const Icon(Icons.bar_chart),
            title: const Text('Аналитика'),
            subtitle: const Text(
                'Измерения, действия и игровой прогресс по периодам'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onAnalytics),
      ListTile(
          leading: const Icon(Icons.fitness_center),
          title: const Text('Тренировки'),
          subtitle: Text(
              'Выбранная дата: ${MaterialLocalizations.of(context).formatMediumDate(day)}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onWorkouts),
      ListTile(
          leading: const Icon(Icons.auto_stories),
          title: const Text('Журнал персонажа'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onChronicle),
      if (onNoteArchive != null)
        ListTile(
            leading: const Icon(Icons.notes),
            title: const Text('Архив заметок'),
            subtitle: const Text('Поиск по тексту, датам, тегам и категориям'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onNoteArchive),
      ListTile(
          leading: const Icon(Icons.notifications_outlined),
          title: const Text('Напоминания'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onReminders),
      if (onAudioSettings != null)
        ListTile(
            leading: const Icon(Icons.volume_up_outlined),
            title: const Text('Звуки'),
            subtitle: const Text('Звуки действий, вкладок и наборы'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onAudioSettings),
      if (onWallpaperSettings != null)
        ListTile(
            leading: const Icon(Icons.wallpaper_outlined),
            title: const Text('Обои и анимации'),
            subtitle: const Text('Изображения для вкладок и переходы'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onWallpaperSettings),
      if (onAppIconSettings != null)
        ListTile(
            leading: const Icon(Icons.apps_outlined),
            title: const Text('Иконка приложения'),
            subtitle: const Text('Системная иконка iOS'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onAppIconSettings),
      if (onDeveloperDiagnostics != null)
        ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Диагностика разработчика'),
            subtitle: const Text('Временный режим · только чтение'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onDeveloperDiagnostics),
      ListTile(
          leading: const Icon(Icons.backup_outlined),
          title: const Text('Резервные копии'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onBackups),
    ]);
  }
}

class ProfileWorkoutPage extends StatefulWidget {
  const ProfileWorkoutPage(
      {super.key, required this.initialDay, required this.onDayChanged});
  final DateTime initialDay;
  final Future<void> Function(DateTime) onDayChanged;
  @override
  State<ProfileWorkoutPage> createState() => _ProfileWorkoutPageState();
}

class _ProfileWorkoutPageState extends State<ProfileWorkoutPage> {
  late DateTime day = widget.initialDay;
  bool loading = false;
  Future<void> chooseDay() async {
    final picked = await showDatePicker(
        context: context,
        initialDate: day,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200));
    if (!mounted || picked == null || dayKey(picked) == dayKey(day)) return;
    setState(() => loading = true);
    await widget.onDayChanged(picked);
    if (!mounted) return;
    setState(() {
      day = picked;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Тренировки')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
        OutlinedButton.icon(
            key: const ValueKey('workout-day'),
            onPressed: loading ? null : chooseDay,
            icon: const Icon(Icons.calendar_month),
            label: Text(MaterialLocalizations.of(context).formatFullDate(day))),
        const SizedBox(height: 16),
        if (loading)
          const LinearProgressIndicator()
        else
          WorkoutLog(key: ValueKey(dayKey(day)), day: day)
      ])));
}
