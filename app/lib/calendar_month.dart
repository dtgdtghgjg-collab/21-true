import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'calendar_data.dart';
import 'journal.dart';

DateTime calendarMonthStart(DateTime date) =>
    DateTime.utc(date.year, date.month);

/// A Monday-first grid containing only dates from the displayed month.
List<DateTime?> calendarMonthCells(DateTime month) {
  final first = calendarMonthStart(month);
  final leading = first.weekday - 1;
  final count = DateTime.utc(first.year, first.month + 1, 0).day;
  final cells = ((leading + count + 6) ~/ 7) * 7;
  return [
    for (var i = 0; i < cells; i++)
      if (i < leading || i >= leading + count)
        null
      else
        DateTime(first.year, first.month, i - leading + 1)
  ];
}

typedef CalendarMonthMarkers = ({
  Set<String> notes,
  Set<String> moods,
  Map<String, int> events,
  Map<String, int> deadlines,
  Map<String, int> victories
});

Future<CalendarMonthMarkers> readCalendarMonthMarkers(
    DatabaseExecutor db, DateTime month) async {
  final start = calendarMonthStart(month);
  final first = dayKey(start);
  final last = dayKey(DateTime.utc(start.year, start.month + 1, 0));
  final range = [first, last];
  // Only the displayed month is read. An empty/whitespace body is a note
  // only when the user explicitly attached media or saved a tag/category.
  final noteRows = await db.rawQuery(
      'SELECT n.day,n.body,'
      '(EXISTS(SELECT 1 FROM note_attachments a WHERE a.note_day=n.day) '
      'OR EXISTS(SELECT 1 FROM note_labels l WHERE l.note_day=n.day)) AS has_extras '
      'FROM notes n WHERE n.day BETWEEN ? AND ?',
      range);
  final personal = await readCalendarMarkers(db, first, last);
  final deadlines = await db.rawQuery(
      'SELECT deadline AS day,COUNT(*) AS count FROM projects '
      'WHERE deadline BETWEEN ? AND ? GROUP BY deadline',
      range);
  final victories = await db.rawQuery(
      'SELECT won_on AS day,COUNT(*) AS count FROM projects '
      'WHERE won_on BETWEEN ? AND ? GROUP BY won_on',
      range);
  return (
    notes: {
      for (final row in noteRows)
        if ((row['body'] as String).trim().isNotEmpty || row['has_extras'] == 1)
          row['day'] as String,
    },
    moods: personal.moodDays,
    events: personal.eventCounts,
    deadlines: {
      for (final row in deadlines) row['day'] as String: row['count'] as int
    },
    victories: {
      for (final row in victories) row['day'] as String: row['count'] as int
    }
  );
}

enum _Mark {
  note('Заметка', Icons.circle),
  mood('Настроение', Icons.circle_outlined),
  event('Событие', Icons.square),
  deadline('Текущий дедлайн', Icons.flag),
  victory('Победа', Icons.star);

  const _Mark(this.label, this.icon);
  final String label;
  final IconData icon;

  Color color(ColorScheme colors) => switch (this) {
        _Mark.note => colors.primary,
        _Mark.mood => colors.tertiary,
        _Mark.event => colors.secondary,
        _Mark.deadline => colors.error,
        _Mark.victory => colors.onSurface
      };
}

class CalendarMonth extends StatefulWidget {
  const CalendarMonth({
    super.key,
    required this.selectedDay,
    required this.selectionEnabled,
    required this.onSelectDay,
    this.revision = 0,
    this.openDatabase = openJournal,
    this.clock = DateTime.now,
  });
  final DateTime selectedDay;
  final bool selectionEnabled;
  final Future<void> Function(DateTime) onSelectDay;
  final int revision;
  final Future<Database> Function() openDatabase;
  final DateTime Function() clock;

  @override
  State<CalendarMonth> createState() => _CalendarMonthState();
}

class _CalendarMonthState extends State<CalendarMonth>
    with AutomaticKeepAliveClientMixin<CalendarMonth> {
  @override
  bool get wantKeepAlive => true;
  // Match the existing date picker bounds, including its final day.
  final firstDate = DateTime(1900), lastDate = DateTime(2200);
  late DateTime month = calendarMonthStart(widget.selectedDay);
  late Future<CalendarMonthMarkers> markers = load(month);

  Future<CalendarMonthMarkers> load(DateTime range) async {
    final db = await widget.openDatabase();
    return db.transaction((tx) => readCalendarMonthMarkers(tx, range));
  }

  void showMonth(DateTime next) {
    final start = calendarMonthStart(next);
    if (start.isBefore(calendarMonthStart(firstDate)) ||
        start.isAfter(calendarMonthStart(lastDate)) ||
        start == month) {
      return;
    }
    setState(() {
      month = start;
      markers = load(month);
    });
  }

  @override
  void didUpdateWidget(CalendarMonth oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different shared selected date (e.g. from training) anchors its month.
    if (dayKey(oldWidget.selectedDay) != dayKey(widget.selectedDay) &&
        calendarMonthStart(widget.selectedDay) != month) {
      month = calendarMonthStart(widget.selectedDay);
      markers = load(month);
    } else if (oldWidget.revision != widget.revision) {
      markers = load(month);
    }
  }

  void retry() => setState(() => markers = load(month));

  Widget legend(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(spacing: 12, runSpacing: 4, children: [
      for (final mark in _Mark.values)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(mark.icon, size: 13, color: mark.color(colors)),
          const SizedBox(width: 3),
          Text(mark.label, style: Theme.of(context).textTheme.bodySmall)
        ])
    ]);
  }

  Widget cell(
      BuildContext context, DateTime? date, CalendarMonthMarkers? data) {
    if (date == null) return const SizedBox.shrink();
    final key = dayKey(date);
    final selected = key == dayKey(widget.selectedDay);
    final today = key == dayKey(widget.clock());
    final enabled = widget.selectionEnabled &&
        !date.isBefore(firstDate) &&
        !date.isAfter(lastDate);
    final events = data?.events[key] ?? 0;
    final deadlines = data?.deadlines[key] ?? 0;
    final victories = data?.victories[key] ?? 0;
    final marks = [
      if (data?.notes.contains(key) == true) _Mark.note,
      if (data?.moods.contains(key) == true) _Mark.mood,
      if (events > 0) _Mark.event,
      if (deadlines > 0) _Mark.deadline,
      if (victories > 0) _Mark.victory
    ];
    final theme = Theme.of(context), colors = theme.colorScheme;
    final label = [
      MaterialLocalizations.of(context).formatFullDate(date),
      if (today) 'Сегодня',
      if (selected) 'Выбрано',
      if (marks.contains(_Mark.note)) 'Есть заметка',
      if (marks.contains(_Mark.mood)) 'Есть настроение и эмоции',
      if (events > 0) 'Событий: $events',
      if (deadlines > 0) 'Текущих дедлайнов: $deadlines',
      if (victories > 0) 'Побед проектов: $victories',
    ].join(', ');
    final VoidCallback? tap = enabled
        ? () {
            if (!selected) unawaited(widget.onSelectDay(date));
          }
        : null;
    return Semantics(
        key: ValueKey(('calendar-day', key)),
        label: label,
        button: true,
        enabled: enabled,
        selected: selected,
        onTap: tap,
        child: ExcludeSemantics(
            child: Tooltip(
                message: label,
                child: Material(
                    color:
                        selected ? colors.secondaryContainer : colors.surface,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: today
                            ? BorderSide(color: colors.primary, width: 1.5)
                            : BorderSide.none),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                        onTap: tap,
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('${date.day}',
                                  style: TextStyle(
                                      color: !enabled
                                          ? theme.disabledColor
                                          : selected
                                              ? colors.onSecondaryContainer
                                              : colors.onSurface,
                                      fontWeight: today || selected
                                          ? FontWeight.bold
                                          : FontWeight.normal)),
                              SizedBox(
                                  height: 14,
                                  child: Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: 1,
                                      children: [
                                        for (final mark in marks)
                                          Icon(mark.icon,
                                              size: 7,
                                              color: mark.color(colors))
                                      ]))
                            ]))))));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    const weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    final cells = calendarMonthCells(month);
    final todayMonth = calendarMonthStart(widget.clock());
    final locale = MaterialLocalizations.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        IconButton(
            key: const ValueKey('calendar-prev-month'),
            tooltip: 'Предыдущий месяц',
            onPressed: month == calendarMonthStart(firstDate)
                ? null
                : () => showMonth(DateTime.utc(month.year, month.month - 1)),
            icon: const Icon(Icons.chevron_left)),
        Expanded(
            child: Text(locale.formatMonthYear(month),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium)),
        IconButton(
            key: const ValueKey('calendar-next-month'),
            tooltip: 'Следующий месяц',
            onPressed: month == calendarMonthStart(lastDate)
                ? null
                : () => showMonth(DateTime.utc(month.year, month.month + 1)),
            icon: const Icon(Icons.chevron_right)),
        IconButton(
            key: const ValueKey('calendar-today'),
            tooltip: 'Показать текущий месяц',
            onPressed: month == todayMonth ? null : () => showMonth(todayMonth),
            icon: const Icon(Icons.today))
      ]),
      Row(children: [
        for (final name in weekdays)
          Expanded(child: Text(name, textAlign: TextAlign.center))
      ]),
      FutureBuilder<CalendarMonthMarkers>(
          key: ValueKey(month),
          future: markers,
          builder: (context, snapshot) {
            final data = snapshot.connectionState == ConnectionState.done &&
                    !snapshot.hasError
                ? snapshot.data
                : null;
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                      height: 4,
                      child: snapshot.connectionState != ConnectionState.done
                          ? const LinearProgressIndicator()
                          : null),
                  if (snapshot.hasError)
                    TextButton(
                        onPressed: retry,
                        child: const Text(
                            'Не удалось загрузить отметки. Повторить')),
                  GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisExtent:
                              (MediaQuery.textScalerOf(context).scale(16) + 26)
                                  .clamp(48.0, 96.0)
                                  .toDouble(),
                          crossAxisSpacing: 1,
                          mainAxisSpacing: 1),
                      itemCount: cells.length,
                      itemBuilder: (context, index) =>
                          cell(context, cells[index], data)),
                  legend(context),
                ]);
          }),
      if (!widget.selectionEnabled)
        const Text('Выбор дня станет доступен после сохранения записи.'),
    ]);
  }
}
