import 'package:sqflite/sqflite.dart';

/// Deliberately process/session-local. Never stored in preferences, SQLite,
/// archives or backups. The application shell owns one instance per launch.
class DeveloperModeSession {
  bool _enabled = false;
  bool get enabled => _enabled;
  void setEnabled(bool value) {
    _enabled = value;
  }
}

// Fixed read-only row counts for existing journal tables. No arbitrary SQL,
// record fields, identifiers or hidden changes are exposed to the UI.
enum DiagnosticMetric {
  notes('Заметки', 'SELECT count(*) FROM notes'),
  noteAttachments('Вложения заметок', 'SELECT count(*) FROM note_attachments'),
  noteLabels('Теги и категории заметок', 'SELECT count(*) FROM note_labels'),
  dailies('Карточки дейликов (включая архив)',
      'SELECT count(*) FROM activities WHERE habit=0'),
  habits('Карточки привычек (включая архив)',
      'SELECT count(*) FROM activities WHERE habit=1'),
  completions('Отметки выполнения', 'SELECT count(*) FROM completions'),
  projects('Проекты', 'SELECT count(*) FROM projects'),
  projectSteps('Этапы проектов', 'SELECT count(*) FROM project_steps'),
  skills('Настроенные навыки',
      "SELECT count(*) FROM profile_entries WHERE kind='skill'"),
  traits('Настроенные подхарактеристики',
      "SELECT count(*) FROM profile_entries WHERE kind='trait'"),
  skillLinks(
      'Связи шаблонов навыков', 'SELECT count(*) FROM skill_template_links'),
  focus('Записи фокуса (включая активную)', 'SELECT count(*) FROM focus'),
  measures('Записи дневных показателей', 'SELECT count(*) FROM measures'),
  workouts('Записи упражнений', 'SELECT count(*) FROM workout_entries'),
  media('Медиафайлы (записи)', 'SELECT count(*) FROM media_assets'),
  realItems('Карточки реальных вещей', 'SELECT count(*) FROM real_items'),
  moods('Записи настроения', 'SELECT count(*) FROM calendar_moods'),
  calendarEvents(
      'Личные даты и события', 'SELECT count(*) FROM calendar_events'),
  dailyEvents(
      'Розыгрыши событий дня', 'SELECT count(*) FROM daily_event_rolls'),
  ledger('Записи журнала начислений и покупок',
      'SELECT count(*) FROM reward_ledger'),
  cycles('Записи игровых циклов', 'SELECT count(*) FROM character_cycles');

  const DiagnosticMetric(this.label, this._sql);
  final String label, _sql;
}

class DeveloperDiagnosticsSnapshot {
  DeveloperDiagnosticsSnapshot(
      this.schemaVersion, Map<DiagnosticMetric, int> counts)
      : counts = Map.unmodifiable(counts);

  final int schemaVersion;
  final Map<DiagnosticMetric, int> counts;
}

/// User-triggered read-only observation of the existing database. This
/// does not refresh progress, reconcile rewards, repair or initialize facts.
Future<DeveloperDiagnosticsSnapshot> readDeveloperDiagnostics(Database db) =>
    db.transaction((tx) async {
      final version = (await tx.rawQuery('PRAGMA user_version'))
          .single['user_version'] as int;
      final expressions = DiagnosticMetric.values
          .map((metric) => '(${metric._sql}) AS ${metric.name}')
          .join(', ');
      final row = (await tx.rawQuery('SELECT $expressions')).single;
      return DeveloperDiagnosticsSnapshot(version, {
        for (final metric in DiagnosticMetric.values)
          metric: row[metric.name] as int,
      });
    }, exclusive: false);

/// Actual SQLite FK check, exposed only as a count. The table-valued pragma
/// avoids retrieving violating record rowids or parent/table names.
Future<int> readForeignKeyViolationCount(DatabaseExecutor db) async =>
    (await db.rawQuery(
            'SELECT count(*) AS violations FROM pragma_foreign_key_check'))
        .single['violations'] as int;
