import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'activities.dart';
import 'app_audio.dart';
import 'app_icon_settings.dart';
import 'audio_settings_page.dart';
import 'backup_page.dart';
import 'backups.dart';
import 'journal.dart';
import 'note_storage.dart';
import 'note_extras_page.dart';
import 'note_archive_page.dart';
import 'calendar_month.dart';
import 'calendar_mood_page.dart';
import 'calendar_events_page.dart';
import 'analytics_dashboard.dart';
import 'chronicle.dart';
import 'activity_progress.dart';
import 'collection.dart';
import 'profile_home.dart';
import 'profile_page.dart';
import 'reminder_page.dart';
import 'projects.dart';
import 'real_items_page.dart';
import 'reminders.dart';
import 'character_archive_page.dart';
import 'character_catalog_page.dart';
import 'codex_page.dart';
import 'slow_shop_page.dart';
import 'slow_collection_page.dart';
import 'tab_motion.dart';
import 'wallpaper_controller.dart';
import 'wallpaper_settings_page.dart';
import 'wallpaper_view.dart';
import 'reaction_game.dart';
import 'concentration_game.dart';
import 'memory_game_page.dart';
import 'logic_puzzle_page.dart';
import 'chess_game_page.dart';
import 'daily_event_service.dart';
import 'daily_event_card.dart';
import 'developer_diagnostics.dart';
import 'developer_diagnostics_page.dart';

void main() => runApp(
      const MaterialApp(
        locale: Locale('ru'),
        supportedLocales: [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: CalendarScreen(),
      ),
    );

enum _Section {
  dailies('Дейлики', Icons.checklist),
  items('Предметы', Icons.inventory_2_outlined),
  games('Мини-игры', Icons.sports_esports_outlined),
  calendar('Календарь', Icons.calendar_month),
  profile('Профиль', Icons.person_outline);

  const _Section(this.title, this.icon);
  final String title;
  final IconData icon;
}

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    this.openNotes = openJournal,
    this.writeNote = saveNote,
  });

  final Future<Database> Function() openNotes;
  final Future<void> Function(Database db, String day, String body) writeNote;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen>
    with WidgetsBindingObserver {
  final editor = TextEditingController();
  final wallpaper = WallpaperCoordinator();
  final developerMode = DeveloperModeSession();
  DateTime day = DateTime.now();
  String saved = '';
  String? pendingBody;
  bool saving = false;
  bool busy = true;
  bool loaded = false;
  String status = '';

  _Section tab = _Section.calendar;
  late Future<ActivityProgress> progressData;
  String? progressDay;
  int restoreRevision = 0;
  int calendarMarkerRevision = 0;
  Timer? backupTimer;
  bool checkingBackup = false;
  bool viewingBackups = false;
  bool backupFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
      unawaited(_openActualDailyEvent());
    }
    unawaited(AudioCoordinator.instance.setForeground(
        lifecycle == null || lifecycle == AppLifecycleState.resumed));
    unawaited(AudioCoordinator.instance.selectTab(tab.name, playEnter: false));
    unawaited(wallpaper.start(tab.name,
        foreground:
            lifecycle == null || lifecycle == AppLifecycleState.resumed));
    progressData = readProgress(DateTime.now());
    progressDay = dayKey(DateTime.now());
    scheduleBackups();
    unawaited(syncReminderRules());
    load(day);
  }

  Future<void> _openActualDailyEvent() async {
    final opened = DateTime.now();
    try {
      await ensureDailyEvent(await openJournal(), at: opened);
    } catch (_) {
      // Optional local suggestions must never block normal app opening.
    }
  }

  void scheduleBackups() {
    backupTimer?.cancel();
    checkBackup();
    backupTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      checkBackup();
      // Also refresh at a new local day; a running focus session may finish
      // off its own screen, so the existing minute tick refreshes that case
      // only when such a session is present.
      unawaited(refreshTimeDependentProgress());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(AudioCoordinator.instance
        .setForeground(state == AppLifecycleState.resumed));
    wallpaper.setForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) {
      unawaited(_openActualDailyEvent());
      scheduleBackups();
      unawaited(syncReminderRules());
      refreshProgress();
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
      setState(() {
        tab = _Section.calendar;
        restoreRevision++;
      });
      unawaited(
          AudioCoordinator.instance.selectTab(tab.name, playEnter: false));
      unawaited(wallpaper.selectTab(tab.name, refresh: true));
      await load(day);
      if (mounted && loaded) setState(() => status = 'Журнал восстановлен');
      refreshProgress();
    }
  }

  void refreshProgress() {
    if (!mounted) return;
    final now = DateTime.now();
    setState(() {
      progressData = readProgress(now);
      progressDay = dayKey(now);
    });
  }

  // Focus can finish while another tab is open. _readProgress already uses
  // its end time; read the small active set here instead of scanning all
  // historical completions every minute when nothing changes.
  int? notifiedFocusEnd;
  Future<void> refreshTimeDependentProgress() async {
    if (!mounted) return;
    if (progressDay != dayKey(DateTime.now())) {
      refreshProgress();
      return;
    }
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final db = await openJournal();
      final rows = await db.query('focus',
          columns: ['ends'],
          where: 'active=1 AND ends<=?',
          whereArgs: [now],
          orderBy: 'ends DESC',
          limit: 1);
      final end = rows.firstOrNull?['ends'] as int?;
      if (!mounted) return;
      if (end != null && end != notifiedFocusEnd) {
        notifiedFocusEnd = end;
        refreshProgress();
      }
    } catch (_) {
      // The ordinary wallet refresh exposes storage errors to the user.
    }
  }

  void selectSection(int index) {
    final selected = _Section.values[index];
    if (selected == tab) return;
    setState(() => tab = selected);
    unawaited(AudioCoordinator.instance.selectTab(selected.name));
    unawaited(wallpaper.selectTab(selected.name));
    refreshProgress();
  }

  Future<void> openDetail(Widget page) async {
    await Navigator.push<void>(
        context, MaterialPageRoute(builder: (_) => page));
    refreshProgress();
  }

  Future<void> openWorkouts() async {
    await openDetail(ProfileWorkoutPage(initialDay: day, onDayChanged: load));
  }

  bool get calendarDateLocked =>
      busy || saving || (loaded && editor.text != saved);

  Future<void> chooseCalendarDay(DateTime picked) async {
    if (!mounted || calendarDateLocked || dayKey(picked) == dayKey(day)) return;
    final fromCalendar = tab == _Section.calendar;
    await load(picked);
    if (mounted &&
        fromCalendar &&
        tab == _Section.calendar &&
        loaded &&
        dayKey(picked) == dayKey(day)) {
      unawaited(AudioCoordinator.instance.playEvent(SoundEvent.tap));
    }
  }

  void refreshCalendarMarkers() {
    if (mounted) setState(() => calendarMarkerRevision++);
  }

  Future<void> openCalendarContext(Widget page) async {
    if (!mounted || calendarDateLocked) return;
    await Navigator.push<void>(
        context, MaterialPageRoute(builder: (_) => page));
    refreshCalendarMarkers();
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
      final db = await widget.openNotes();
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

  Future<void> save(String text) async {
    pendingBody = text;
    if (saving) return;
    final key = dayKey(day);
    final write = widget.writeNote;
    final hadNote = saved.trim().isNotEmpty;
    setState(() {
      saving = true;
      status = '';
    });
    try {
      final db = await widget.openNotes();
      while (pendingBody != null) {
        final body = pendingBody!;
        pendingBody = null;
        if (body == saved) continue;
        await write(db, key, body);
        saved = body;
      }
      status = 'Сохранено на устройстве';
      if (mounted) unawaited(checkBackup());
    } catch (_) {
      status = 'Не удалось сохранить. Попробуй ещё раз.';
      if (mounted && tab == _Section.calendar && dayKey(day) == key) {
        unawaited(AudioCoordinator.instance.playEvent(SoundEvent.error));
      }
    } finally {
      saving = false;
      if (mounted) {
        setState(() {
          if (hadNote != saved.trim().isNotEmpty) calendarMarkerRevision++;
        });
      }
    }
  }

  Future<void> pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (mounted && picked != null) await chooseCalendarDay(picked);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    backupTimer?.cancel();
    unawaited(AudioCoordinator.shutdown());
    wallpaper.dispose();
    editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dirty = saving || (loaded && editor.text != saved);
    return FutureBuilder<ActivityProgress>(
        future: progressData,
        builder: (context, snapshot) {
          final p = snapshot.data;
          return Scaffold(
            appBar: AppBar(title: Text(tab.title), actions: [
              IconButton(
                  onPressed: p == null
                      ? null
                      : () => openDetail(DevelopmentPage.fromProgress(p)),
                  tooltip: 'Характеристики и навыки',
                  icon: const Icon(Icons.insights)),
              IconButton(
                  onPressed: p == null
                      ? null
                      : () {
                          final slow = p.slowProgress;
                          openDetail(slow == null
                              ? ProgressPage(DateTime.now(), shopOnly: true)
                              : SlowShopPage(cycleId: slow.cycleId));
                        },
                  tooltip: 'Магазин',
                  icon: const Icon(Icons.storefront_outlined)),
              IconButton(
                  onPressed: busy || dirty ? null : showBackups,
                  tooltip: 'Резервные копии',
                  icon: const Icon(Icons.backup_outlined)),
            ]),
            bottomNavigationBar: NavigationBar(
              selectedIndex: tab.index,
              onDestinationSelected: selectSection,
              destinations: [
                for (final section in _Section.values)
                  NavigationDestination(
                      icon: Icon(section.icon), label: section.title)
              ],
            ),
            body: SafeArea(
                top: false,
                bottom: false,
                child: Column(children: [
                  Material(
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      child: SizedBox(
                          width: double.infinity,
                          child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              child: Semantics(
                                  label: 'Баланс на сегодня',
                                  container: true,
                                  child: Wrap(
                                      alignment: WrapAlignment.center,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 18,
                                      runSpacing: 6,
                                      children: [
                                        Text('Песеты · ${p?.pesetas ?? '—'}'),
                                        Text('Изотрет · ${p?.crystals ?? '—'}'),
                                        if (snapshot.hasError)
                                          TextButton(
                                              onPressed: refreshProgress,
                                              child: const Text('Повторить')),
                                      ]))))),
                  if (backupFailed)
                    const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Text(
                            'Не удалось создать резервную копию. Приложение повторит попытку.')),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: wallpaper,
                      child: sectionBody(p, snapshot.hasError, dirty),
                      builder: (context, content) {
                        final prefs = wallpaper.preferences;
                        return WallpaperBackdrop(
                          controller: wallpaper,
                          child: TabMotion(
                            index: tab.index,
                            count: _Section.values.length,
                            onSelect: selectSection,
                            swipeEnabled: prefs.swipeTabs,
                            transitionEnabled:
                                prefs.animateTransitions && !prefs.motionSaving,
                            locked: busy || dirty,
                            child: content!,
                          ),
                        );
                      },
                    ),
                  ),
                ])),
          );
        });
  }

  Widget sectionBody(
      ActivityProgress? progress, bool progressError, bool dirty) {
    switch (tab) {
      case _Section.items:
        final Widget inventory;
        if (progress == null) {
          inventory = Center(
              child: progressError
                  ? TextButton(
                      onPressed: refreshProgress,
                      child: const Text(
                          'Не удалось загрузить предметы. Повторить'))
                  : const Text('Загрузка коллекции…'));
        } else {
          final slow = progress.slowProgress;
          inventory = slow != null
              ? SlowCollectionPage(
                  cycleId: slow.cycleId, embedded: true, revision: progress)
              : CollectionPage(progress.milestones,
                  asOf: dayKey(DateTime.now()),
                  embedded: true,
                  activeDays: progress.activityDays,
                  purchases: progress.purchases);
        }
        return Column(children: [
          ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('Реальные вещи'),
              subtitle: const Text('Личные вещи и периоды использования'),
              trailing: const Icon(Icons.chevron_right),
              onTap: calendarDateLocked
                  ? null
                  : () => openCalendarContext(RealItemsPage(
                      initialDay: day,
                      onItemOpened: () => unawaited(AudioCoordinator.instance
                          .playEvent(SoundEvent.itemOpen)),
                      onChanged: refreshCalendarMarkers))),
          ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Каталог персонажей'),
              subtitle: const Text('Просмотр обликов и условий открытия'),
              trailing: const Icon(Icons.chevron_right),
              onTap: calendarDateLocked
                  ? null
                  : () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const CharacterCatalogPage()))),
          Expanded(child: inventory)
        ]);
      case _Section.games:
        return LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints:
                    BoxConstraints(maxHeight: constraints.maxHeight * 0.42),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const DailyEventCard(),
                      const Text('Мини-игры',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          OutlinedButton(
                            key: const ValueKey('game-reaction'),
                            onPressed: () =>
                                openDetail(const ReactionGamePage()),
                            child: const Text('Реакция'),
                          ),
                          OutlinedButton(
                            key: const ValueKey('game-concentration'),
                            onPressed: () =>
                                openDetail(const ConcentrationGamePage()),
                            child: const Text('Концентрация'),
                          ),
                          OutlinedButton(
                            key: const ValueKey('game-memory'),
                            onPressed: () => openDetail(const MemoryGamePage()),
                            child: const Text('Память'),
                          ),
                          OutlinedButton(
                            key: const ValueKey('game-logic'),
                            onPressed: () =>
                                openDetail(const LogicPuzzlePage()),
                            child: const Text('Логика'),
                          ),
                          OutlinedButton(
                            key: const ValueKey('game-chess'),
                            onPressed: () => openDetail(const ChessGamePage()),
                            child: const Text('Шахматы'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text('Проекты и боссы',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              Expanded(
                child: ProjectsPage(
                    embedded: true, onProgressChanged: refreshProgress),
              ),
            ],
          ),
        );
      case _Section.profile:
        return ProfileHome(
            progress: progress,
            day: day,
            restoreRevision: restoreRevision,
            onWorkouts: busy || dirty ? null : openWorkouts,
            onProgress: () => openDetail(ProgressPage(DateTime.now())),
            onCharacterArchive: busy || dirty
                ? null
                : () => openDetail(const CharacterArchivePage()),
            onCodex: calendarDateLocked
                ? null
                : () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                        builder: (_) => CodexPage(
                            approvedEventLabels: dailyEventDefinitions.values
                                .map((event) => event.title)
                                .toList(growable: false)))),
            onChronicle: () => openDetail(Chronicle(dayKey(day))),
            onNoteArchive: calendarDateLocked
                ? null
                : () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                        builder: (_) => NoteArchivePage(
                            onChanged: refreshCalendarMarkers))),
            onAnalytics: () =>
                openDetail(AnalyticsDashboardPage(initialDay: day)),
            onReminders: () => openDetail(const ReminderPage()),
            onAudioSettings: () => openDetail(const SoundSettingsPage()),
            onAppIconSettings: () => openDetail(const AppIconSettingsPage()),
            onWallpaperSettings: () => openDetail(
                WallpaperSettingsPage(controller: wallpaper, initialScope: tab.name)),
            onDeveloperDiagnostics: calendarDateLocked ? null : () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeveloperDiagnosticsPage(session: developerMode))),
            onBackups: busy || dirty ? null : showBackups);
      case _Section.dailies:
      case _Section.calendar:
        return ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(20),
          children: [
            OutlinedButton.icon(
                key: const ValueKey('selected-day'),
                onPressed: busy || dirty ? null : pickDay,
                icon: const Icon(Icons.calendar_month),
                label: Text(
                    MaterialLocalizations.of(context).formatFullDate(day))),
            if (tab == _Section.dailies)
              TextButton.icon(
                  onPressed: busy || dirty
                      ? null
                      : () {
                          final today = DateTime.now();
                          load(
                              DateTime(today.year, today.month, today.day - 1));
                        },
                  icon: const Icon(Icons.history),
                  label: const Text('Это было вчера')),
            const SizedBox(height: 16),
            if (tab == _Section.dailies)
              Activities(
                  key: ValueKey((dayKey(day), restoreRevision)),
                  day: day,
                  onProgressChanged: refreshProgress)
            else ...[
              CalendarMonth(
                  key: ValueKey(('calendar-month', restoreRevision)),
                  selectedDay: day,
                  selectionEnabled: !busy && !dirty,
                  onSelectDay: chooseCalendarDay,
                  revision: calendarMarkerRevision),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                TextButton.icon(
                    onPressed: busy || dirty
                        ? null
                        : () => openCalendarContext(MoodPage(day)),
                    icon: const Icon(Icons.mood),
                    label: const Text('Настроение и эмоции')),
                TextButton.icon(
                    onPressed: busy || dirty
                        ? null
                        : () => openCalendarContext(CalendarEventsPage(day)),
                    icon: const Icon(Icons.event),
                    label: const Text('События дня')),
              ]),
              const SizedBox(height: 12),
              TextField(
                  controller: editor,
                  enabled: loaded && !busy,
                  minLines: 5,
                  maxLines: null,
                  decoration: const InputDecoration(
                      labelText: 'Заметка о дне', border: OutlineInputBorder()),
                  onChanged: save),
              const SizedBox(height: 12),
              FilledButton(
                  onPressed: dirty && !busy && !saving
                      ? () => save(editor.text)
                      : null,
                  child: const Text('Сохранить')),
              TextButton.icon(
                  key: const ValueKey('note-extras'),
                  onPressed: calendarDateLocked
                      ? null
                      : () => openCalendarContext(NoteExtrasPage(day: day)),
                  icon: const Icon(Icons.attach_file),
                  label: const Text('Вложения и теги')),
              if (busy) const LinearProgressIndicator(),
              TextButton.icon(
                  onPressed: busy || dirty
                      ? null
                      : () => openDetail(Chronicle(dayKey(day))),
                  icon: const Icon(Icons.auto_stories),
                  label: const Text('Журнал персонажа')),
              ProjectCalendarCard(
                  key: ValueKey((dayKey(day), restoreRevision)),
                  day: day,
                  onProgressChanged: refreshProgress,
                  onProjectsChanged: refreshCalendarMarkers),
              RealItemsCalendarCard(
                  key: ValueKey((
                    'real-items',
                    dayKey(day),
                    restoreRevision,
                    calendarMarkerRevision
                  )),
                  day: day,
                  enabled: !calendarDateLocked,
                  onItemOpened: () => unawaited(
                      AudioCoordinator.instance.playEvent(SoundEvent.itemOpen)),
                  onChanged: refreshCalendarMarkers),
              if (!loaded && !busy)
                TextButton(
                    onPressed: () => load(day),
                    child: const Text('Повторить загрузку')),
              if (status.isNotEmpty)
                Semantics(liveRegion: true, child: Text(status)),
            ],
          ],
        );
    }
  }
}
