import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'backups.dart' show maxBackupBytes;
import 'journal.dart';
import 'note_export_selection.dart';
import 'project_progress.dart';

// This is a human-readable archive, deliberately not a journal backup.
const categoryArchiveFormat = 'archive/category-export';

enum ArchiveCategory {
  profile('Личный профиль', 'Имя, сведения, аватар, характеристики и навыки', [
    'user_profile',
    'user_profile_fields',
    'profile_entries',
    'progress_tags',
    'character_baselines'
  ]),
  notes(
      'Заметки',
      'Текст, теги, категории, вложения и существующие метаданные. Можно выбрать период.',
      ['notes', 'note_labels', 'note_attachments', 'media_assets']),
  calendar(
      'Календарь',
      'Сохранённое настроение, личные эмоции и записи событий, не включая заметки и игровые данные',
      ['calendar_moods', 'calendar_mood_emotions', 'calendar_events']),
  dailies('Дейлики и привычки',
      'Дела, их расписание, отметки, история исправлений и пауз', [
    'activities',
    'pauses',
    'activity_revisions',
    'activity_occurrence_overrides',
    'activity_schedule_changes',
    'activity_families',
    'activity_reward_modes',
    'revision_reward_modes',
    'completions',
    'completion_details',
    'completion_changes',
    'completion_change_details'
  ]),
  workouts(
      'Тренировки',
      'Упражнения, вес, подходы, повторы, дополнительные поля и метаданные',
      ['workout_entries', 'workout_metadata', 'workout_fields']),
  measures('Измерения', 'Ручные записи воды, сна, шагов и цели', ['measures']),
  focus('Фокус', 'Сохранённые фокус-сессии', ['focus']),
  projects(
      'Проекты и боссы',
      'Этапы, связи, изображения, дедлайны, условия, подтверждения побед и история',
      [
        'projects',
        'project_steps',
        'project_boss',
        'project_step_links',
        'project_step_history',
        'project_reward_ranks',
        'project_boss_images',
        'project_victory_details',
        'project_step_victory_names'
      ]),
  realThings(
      'Реальные вещи',
      'Личные вещи, только их прикреплённые фотографии и периоды использования. Текст связанных событий и заметок отдельно относится к календарю и заметкам.',
      [
        'real_items',
        'real_item_uses',
        'real_item_use_note_links',
        'media_assets'
      ]),
  collection(
      'Покупки и комната',
      'Сохранённые покупки и размещённые предметы, без реконструкции трофеев',
      ['purchases', 'room', 'cycle_purchases', 'cycle_room']),
  reminders(
      'Правила напоминаний',
      'Расписание и настройки, без идентификаторов системных уведомлений',
      ['reminder_rules', 'reminder_settings']),
  gameProgress(
      'Игровой прогресс и журнал наград',
      'Циклы, источники XP и валют, исправления и списания. Включает зафиксированные названия выполненных дел и проектов.',
      [
        'character_cycles',
        'cycle_cutoffs',
        'reward_sources',
        'activity_source_details',
        'source_tags',
        'completion_source_links',
        'activity_day_claims',
        'focus_source_links',
        'measure_source_links',
        'measure_day_claims',
        'project_source_links',
        'project_source_details',
        'reward_ledger'
      ]),
  characterArchive(
      'Архив персонажей',
      'Полные сохранённые снимки завершённых персонажей, включая прежние характеристики, награды, предметы и игровую историю.',
      ['character_archive']);

  const ArchiveCategory(this.label, this.description, this.tables);
  final String label, description;
  final List<String> tables;
}

const _tableLabels = {
  'user_profile': 'Профиль и аватар',
  'user_profile_fields': 'Поля о себе',
  'profile_entries': 'Характеристики и навыки',
  'notes': 'Текстовые заметки',
  'note_metadata': 'Метаданные заметок',
  'note_labels': 'Теги и категории заметок',
  'note_attachments': 'Связи вложений заметок',
  'calendar_moods': 'Настроение по датам',
  'calendar_mood_emotions': 'Отмеченные эмоции',
  'calendar_events': 'События календаря',
  'activities': 'Дела и привычки',
  'pauses': 'Паузы',
  'activity_revisions': 'Редакции дел',
  'activity_occurrence_overrides': 'Переносы запланированных дат',
  'activity_schedule_changes': 'История изменений расписания',
  'completions': 'Отметки',
  'completion_details': 'Данные фактического выполнения',
  'completion_changes': 'История исправлений отметок',
  'completion_change_details': 'Подробности исправлений',
  'workout_entries': 'Записи упражнений',
  'workout_metadata': 'Метаданные тренировок',
  'workout_fields': 'Дополнительные поля тренировок',
  'measures': 'Измерения и цели',
  'measure_metadata': 'Метаданные измерений',
  'focus': 'Фокус-сессии',
  'projects': 'Проекты',
  'project_steps': 'Этапы',
  'project_boss': 'Облик и условия босса',
  'project_step_links': 'Связи этапов с делами',
  'project_step_history': 'Даты выполнения этапов',
  'real_items': 'Сохранённые вещи',
  'real_item_uses': 'Периоды использования',
  'real_item_use_note_links': 'Даты связанных заметок (без текста)',
  'media_assets': 'Связанные медиафайлы (уникальные)',
  'purchases': 'Покупки',
  'room': 'Размещение в комнате',
  'reminder_rules': 'Правила напоминаний',
  'reminder_settings': 'Настройки напоминаний',
  'progress_tags': 'Имена характеристик и навыков',
  'character_baselines': 'Выбранные начальные значения',
  'activity_families': 'Семейства заданий',
  'activity_reward_modes': 'Режимы наград',
  'revision_reward_modes': 'История режимов наград',
  'project_reward_ranks': 'Выбранные ранги боссов',
  'project_boss_images': 'Изображения боссов',
  'project_victory_details': 'Время подтверждённых побед',
  'project_step_victory_names': 'Названия завершённых связанных дел',
  'cycle_purchases': 'Покупки по персонажам',
  'cycle_room': 'Размещение по персонажам',
  'character_cycles': 'Игровые циклы',
  'cycle_cutoffs': 'Границы циклов',
  'reward_sources': 'Источники наград',
  'activity_source_details': 'Сохранённые параметры наград за дела',
  'source_tags': 'Привязки к характеристикам и навыкам',
  'completion_source_links': 'Связи отметок с источниками наград',
  'activity_day_claims': 'Учёт наград за выполнение',
  'focus_source_links': 'Связи фокус-сессий',
  'measure_source_links': 'Связи измерений',
  'measure_day_claims': 'Учёт целей измерений',
  'project_source_links': 'Связи побед с наградами',
  'project_source_details': 'Снимки наград за боссов',
  'reward_ledger': 'Операции XP и валют',
  'character_archive': 'Полные снимки прошлых персонажей',
};
const _referenceLabels = {
  'linked_activity_names': 'Названия дел, связанных с этапами',
  'reminder_activity_names': 'Названия дел, для которых созданы напоминания',
  'reminder_project_names':
      'Названия проектов, для которых созданы напоминания',
  'selected_cycle_names': 'Справочные даты и идентификаторы связанных циклов',
  'reward_tag_names': 'Названия характеристик и навыков, связанных с наградами',
  'reward_focus_names': 'Названия фокус-сессий, связанных с наградами',
};

class CategoryArchive {
  const CategoryArchive(
      this.created, this.bytes, this.counts, this.referenceCounts,
      {this.noteRange});
  final DateTime created;
  final Uint8List bytes;
  final Map<ArchiveCategory, Map<String, int>> counts;
  final Map<String, int> referenceCounts;
  final NoteExportRange? noteRange;
  int get tableRows =>
      counts.values.expand((v) => v.values).fold(0, (a, b) => a + b);
  int get referenceRows => referenceCounts.values.fold(0, (a, b) => a + b);
}

/// Capture selection, counts and content in the same read-only transaction.
/// References are projections for understanding IDs, never other categories'
/// full records. No system paths or platform notification IDs are added.
Future<CategoryArchive> prepareCategoryArchive(
    Database db, Set<ArchiveCategory> selected,
    {DateTime? at, String? noteFromDay, String? noteThroughDay}) async {
  final categories = ArchiveCategory.values.where(selected.contains).toList();
  if (categories.isEmpty) {
    throw const FormatException('Выбери хотя бы одну категорию.');
  }
  final noteRange = selected.contains(ArchiveCategory.notes)
      ? NoteExportRange(fromDay: noteFromDay, throughDay: noteThroughDay)
      : NoteExportRange();
  final created = (at ?? DateTime.now());
  final data = await db.transaction((tx) async {
    final schema =
        Sqflite.firstIntValue(await tx.rawQuery('PRAGMA user_version'));
    final available = (await tx.query('sqlite_master',
            columns: ['name'], where: "type='table'"))
        .map((r) => r['name'])
        .toSet();
    final tables = <String, List<Map<String, Object?>>>{};
    final counts = <ArchiveCategory, Map<String, int>>{};
    for (final category in categories) {
      // Future metadata is included only when that known table really exists.
      final names = [
        ...category.tables,
        if (category == ArchiveCategory.notes &&
            available.contains('note_metadata'))
          'note_metadata',
        if (category == ArchiveCategory.measures &&
            available.contains('measure_metadata'))
          'measure_metadata'
      ];
      final categoryCounts = <String, int>{};
      for (final name in names) {
        if (!available.contains(name)) {
          throw StateError('Missing archive table: $name');
        }
        if (name == 'media_assets' &&
            (category == ArchiveCategory.notes ||
                category == ArchiveCategory.realThings)) {
          // Linked media belongs only to its explicitly chosen category.
          // A shared asset is written once if both categories are chosen.
          final rows = category == ArchiveCategory.notes
              ? await readNoteExportMediaIn(tx, noteRange)
              : await tx.rawQuery("""
                SELECT m.* FROM media_assets m
                WHERE m.kind='image' AND EXISTS(
                  SELECT 1 FROM real_items i WHERE i.image_asset_id=m.id
                ) ORDER BY m.id
              """);
          final merged = mergeUniqueExportMedia(
              tables[name] ?? const <Map<String, Object?>>[], rows);
          tables[name] = merged.rows;
          categoryCounts[name] = merged.added;
        } else {
          tables[name] = category == ArchiveCategory.notes
              ? await readNoteExportRowsIn(tx, name, noteRange)
              : await tx.query(name);
          categoryCounts[name] = tables[name]!.length;
        }
      }
      counts[category] = categoryCounts;
    }
    final refs = <String, List<Map<String, Object?>>>{};
    if (categories.contains(ArchiveCategory.projects) &&
        !categories.contains(ArchiveCategory.dailies)) {
      refs['linked_activity_names'] = [
        for (final row in await projectSteps(tx, created))
          if (row['activity_id'] != null)
            {
              'step_id': row['id'],
              'activity_id': row['activity_id'],
              'day': row['linked_day'],
              'title': row['activity_title']
            }
      ];
    }
    if (categories.contains(ArchiveCategory.reminders)) {
      if (!categories.contains(ArchiveCategory.dailies)) {
        refs['reminder_activity_names'] = await tx.rawQuery('''
          SELECT r.category,r.entity_id,r.day,COALESCE(v.title,a.title) AS title
          FROM reminder_rules r JOIN activities a ON a.id=r.entity_id
          LEFT JOIN activity_revisions v ON v.id=(
            SELECT x.id FROM activity_revisions x
            WHERE x.activity_id=a.id AND
              (x.effective_day IS NULL OR x.effective_day<=COALESCE(NULLIF(r.day,''),?))
            ORDER BY x.effective_day DESC,x.id DESC LIMIT 1)
          WHERE r.category IN ('daily','habit')
          ORDER BY r.category,r.entity_id,r.day
        ''', [dayKey(created)]);
      }
      if (!categories.contains(ArchiveCategory.projects)) {
        refs['reminder_project_names'] = await tx.rawQuery('''
          SELECT r.entity_id,r.day,p.title,p.deadline
          FROM reminder_rules r JOIN projects p ON p.id=r.entity_id
          WHERE r.category='project' ORDER BY r.entity_id,r.day
        ''');
      }
    }
    // A full sealed character archive is never included as a dependency.
    // Its own category must be selected explicitly.
    if (!categories.contains(ArchiveCategory.gameProgress)) {
      final cycleIds = <int>{
        for (final name in [
          'character_baselines',
          'cycle_purchases',
          'cycle_room',
          'character_archive'
        ])
          for (final row in tables[name] ?? const <Map<String, Object?>>[])
            row['cycle_id'] as int
      };
      if (cycleIds.isNotEmpty) {
        refs['selected_cycle_names'] = (await tx.query('character_cycles',
                columns: [
              'id',
              'rule_version',
              'status',
              'start_day',
              'closed_day'
            ]))
            .where((row) => cycleIds.contains(row['id']))
            .toList();
      }
    } else {
      if (!categories.contains(ArchiveCategory.profile)) {
        refs['reward_tag_names'] = await tx.rawQuery('''
            SELECT t.id,t.kind,t.display_name FROM progress_tags t
            WHERE EXISTS(SELECT 1 FROM source_tags s WHERE s.tag_id=t.id)
            OR EXISTS(SELECT 1 FROM reward_ledger l WHERE l.target_tag_id=t.id)
            ORDER BY t.id
        ''');
      }
      if (!categories.contains(ArchiveCategory.focus)) {
        refs['reward_focus_names'] = await tx.rawQuery('''
          SELECT DISTINCT f.id,f.task FROM focus f
          JOIN focus_source_links l ON l.focus_id=f.id ORDER BY f.id
        ''');
      }
    }
    return (schema: schema, tables: tables, counts: counts, refs: refs);
  });
  final bytes = utf8.encode(jsonEncode({
    'format': categoryArchiveFormat,
    'application': '21',
    'version': 1,
    'schemaVersion': data.schema,
    'created': created.toUtc().toIso8601String(),
    'categories': [for (final category in categories) category.name],
    if (noteRange.limited) 'noteRange': noteRange.toJson(),
    'tables': data.tables,
    'references': data.refs,
  }));
  if (bytes.length > maxBackupBytes) {
    throw const FormatException(
        'Архив больше 64 МиБ. Выбери меньше категорий.');
  }
  return CategoryArchive(created, bytes, data.counts,
      {for (final entry in data.refs.entries) entry.key: entry.value.length},
      noteRange: noteRange.limited ? noteRange : null);
}

Future<bool> saveCategoryArchive(CategoryArchive archive) async {
  final file = await FilePicker.saveFile(
      fileName:
          '21-category-archive-${archive.created.millisecondsSinceEpoch}.json',
      mimeType: 'application/json',
      bytes: archive.bytes);
  return file != null;
}

class CategoryExportPage extends StatefulWidget {
  const CategoryExportPage(
      {super.key,
      this.openArchiveDatabase = openJournal,
      this.saveArchive = saveCategoryArchive});
  final Future<Database> Function() openArchiveDatabase;
  final Future<bool> Function(CategoryArchive) saveArchive;

  @override
  State<CategoryExportPage> createState() => _CategoryExportPageState();
}

class _CategoryExportPageState extends State<CategoryExportPage> {
  final selected = <ArchiveCategory>{};
  CategoryArchive? archive;
  DateTimeRange? noteRange;
  bool busy = false;
  String? error;

  Future<void> chooseNoteRange() async {
    if (busy) return;
    final selectedRange = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200, 12, 31),
        initialDateRange: noteRange);
    if (!mounted || selectedRange == null) return;
    setState(() {
      noteRange = selectedRange;
      archive = null;
      error = null;
    });
  }

  String noteRangeLabel(BuildContext context) {
    final range = noteRange;
    if (range == null) return 'Период заметок: все даты';
    final locale = MaterialLocalizations.of(context);
    return 'Период заметок: ${locale.formatMediumDate(range.start)} — ${locale.formatMediumDate(range.end)}';
  }

  Future<void> prepare() async {
    if (busy || selected.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
      archive = null;
    });
    try {
      final prepared = await prepareCategoryArchive(
          await widget.openArchiveDatabase(), selected,
          noteFromDay: noteRange == null ? null : dayKey(noteRange!.start),
          noteThroughDay: noteRange == null ? null : dayKey(noteRange!.end));
      if (mounted) setState(() => archive = prepared);
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => error =
            'Не удалось прочитать выбранные категории. Журнал не изменён.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final prepared = archive;
    if (busy || prepared == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await widget.saveArchive(prepared);
      if (mounted && saved) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Архив сохранён в выбранный файл. Журнал не изменён.')));
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Не удалось сохранить архив.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
          appBar: AppBar(title: const Text('Экспорт категорий')),
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text(
                'Выбери категории. Для заметок можно ограничить даты. Архив JSON предназначен для чтения и анализа: он не восстанавливает журнал и не заменяет полную резервную копию.'),
            const SizedBox(height: 12),
            for (final category in ArchiveCategory.values)
              CheckboxListTile(
                  title: Text(category.label),
                  subtitle: Text(category.description),
                  value: selected.contains(category),
                  onChanged: busy
                      ? null
                      : (checked) => setState(() {
                            if (checked == true) {
                              selected.add(category);
                            } else {
                              selected.remove(category);
                            }
                            archive = null;
                            error = null;
                          })),
            if (selected.contains(ArchiveCategory.notes)) ...[
              OutlinedButton.icon(
                  onPressed: busy ? null : chooseNoteRange,
                  icon: const Icon(Icons.calendar_month),
                  label: Text(noteRangeLabel(context))),
              if (noteRange != null)
                TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                              noteRange = null;
                              archive = null;
                              error = null;
                            }),
                    child: const Text('Заметки за всё время')),
              const Text(
                  'Период применяется только к заметкам; остальные выбранные категории сохраняются за всё время.'),
            ],
            const Text(
                'Аватар сохраняется с профилем, изображения боссов — в проектах, фотографии вещей — в реальных вещах. Вложения заметок включаются лишь при выборе заметок за указанные даты. Общий медиафайл сохраняется один раз. Ссылки на дела и проекты содержат только справочную информацию о выбранных связях.'),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: busy || selected.isEmpty ? null : prepare,
                child: const Text('Проверить состав')),
            if (archive != null) ...[
              _ArchivePreview(archive!),
              FilledButton.icon(
                  onPressed: busy ? null : save,
                  icon: const Icon(Icons.save_alt),
                  label: const Text('Выбрать место и сохранить')),
            ],
            if (busy) const LinearProgressIndicator(),
            if (error != null) Semantics(liveRegion: true, child: Text(error!)),
          ]))));
}

class _ArchivePreview extends StatelessWidget {
  const _ArchivePreview(this.archive);
  final CategoryArchive archive;
  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Состав архива',
                style: Theme.of(context).textTheme.titleMedium),
            if (archive.noteRange != null)
              Text('Период заметок: ${archive.noteRange!.description}'),
            Text(
                'Строк данных: ${archive.tableRows} · Справочных строк: ${archive.referenceRows}'),
            Text(
                'Размер JSON: ${(archive.bytes.length / 1024).toStringAsFixed(1)} КиБ'),
            for (final entry in archive.counts.entries)
              ExpansionTile(
                  title: Text(entry.key.label),
                  subtitle: Text(
                      'Строк данных: ${entry.value.values.fold(0, (a, b) => a + b)}'),
                  children: [
                    for (final table in entry.value.entries)
                      ListTile(
                          title: Text(_tableLabels[table.key]!),
                          trailing: Text('${table.value}'))
                  ]),
            for (final entry in archive.referenceCounts.entries)
              ListTile(
                  title: Text(_referenceLabels[entry.key]!),
                  trailing: Text('${entry.value}')),
            const Text(
                'Будет сохранён именно этот снимок. Чтобы обновить его, снова проверь состав.'),
          ])));
}
