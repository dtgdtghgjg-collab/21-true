import 'package:material_ui/material_ui.dart';

import 'calendar_data.dart';
import 'journal.dart';

class CalendarEventsPage extends StatefulWidget {
  const CalendarEventsPage(this.day, {this.clock = DateTime.now, super.key});
  final DateTime day;
  final DateTime Function() clock;
  @override
  State<CalendarEventsPage> createState() => _CalendarEventsPageState();
}

class _CalendarEventsPageState extends State<CalendarEventsPage> {
  late DateTime day =
      DateTime(widget.day.year, widget.day.month, widget.day.day);
  List<CalendarDateEvent> events = [];
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final rows = await readCalendarEvents(await openJournal(), day);
      if (mounted) events = rows;
    } catch (_) {
      error = 'Не удалось загрузить события.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickDay() async {
    final next = await showDatePicker(
        context: context,
        initialDate: day,
        firstDate: DateTime(1899),
        lastDate: DateTime(2200));
    if (next != null && mounted) {
      day = next;
      await load();
    }
  }

  Future<void> edit([CalendarDateEvent? event]) async {
    final result = await Navigator.push<DateTime>(
        context,
        MaterialPageRoute(
            builder: (_) => _EventEditor(day, event, widget.clock)));
    if (result != null && mounted) {
      day = result;
      await load();
    }
  }

  Future<void> remove(CalendarDateEvent event) async {
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Удалить событие?'),
                content: Text('«${event.title}» · ${event.day}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Удалить')),
                ]));
    if (confirm != true || !mounted) return;
    setState(() => busy = true);
    try {
      await deleteCalendarEvent(await openJournal(), event.id);
      if (mounted) await load();
    } catch (_) {
      if (mounted) setState(() => error = 'Не удалось удалить событие.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String subtitle(CalendarDateEvent event) {
    final minute = event.minute;
    final time = minute == null
        ? 'Без указания времени'
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
    return [
      calendarEventKinds[event.kind] ?? event.kind,
      time,
      if (event.day.compareTo(dayKey(widget.clock().toLocal())) > 0)
        'Запланировано',
      if (event.details.isNotEmpty) event.details
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('События и памятные даты')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          ListTile(
              title: Text(dayKey(day)),
              trailing: const Icon(Icons.calendar_month),
              onTap: busy ? null : pickDay),
          FilledButton.icon(
              onPressed: busy ? null : () => edit(),
              icon: const Icon(Icons.add),
              label: const Text('Добавить событие')),
          if (busy) const LinearProgressIndicator(),
          if (error != null) ...[
            Text(error!),
            TextButton(
                onPressed: busy ? null : load, child: const Text('Повторить'))
          ],
          if (!busy && error == null && events.isEmpty)
            const Text('На этот день нет событий.'),
          for (final event in events)
            ListTile(
                title: Text(event.title),
                subtitle: Text(subtitle(event)),
                onTap: busy ? null : () => edit(event),
                trailing: IconButton(
                    onPressed: busy ? null : () => remove(event),
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Удалить событие')),
        ]),
      );
}

class _EventEditor extends StatefulWidget {
  const _EventEditor(this.initialDay, this.existing, this.clock);
  final DateTime initialDay;
  final CalendarDateEvent? existing;
  final DateTime Function() clock;
  @override
  State<_EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<_EventEditor> {
  late DateTime day = widget.existing == null
      ? widget.initialDay
      : DateTime.parse(widget.existing!.day);
  late String kind = widget.existing?.kind ?? 'personal';
  late final title = TextEditingController(text: widget.existing?.title ?? '');
  late final details =
      TextEditingController(text: widget.existing?.details ?? '');
  late int? minute = widget.existing?.minute;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    title.dispose();
    details.dispose();
    super.dispose();
  }

  Future<void> pickDay() async {
    final next = await showDatePicker(
        context: context,
        initialDate: day,
        firstDate: DateTime(1899),
        lastDate: DateTime(2200));
    if (next != null && mounted) setState(() => day = next);
  }

  Future<void> pickTime() async {
    final initial = minute;
    final chosen = await showTimePicker(
        context: context,
        initialTime: initial == null
            ? TimeOfDay.now()
            : TimeOfDay(hour: initial ~/ 60, minute: initial % 60));
    if (chosen != null && mounted) {
      setState(() => minute = chosen.hour * 60 + chosen.minute);
    }
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await saveCalendarEvent(await openJournal(),
          id: widget.existing?.id,
          day: day,
          kind: kind,
          title: title.text,
          minute: minute,
          details: details.text,
          at: widget.clock());
      if (mounted) Navigator.pop(context, day);
    } on ArgumentError catch (problem) {
      if (mounted) setState(() => error = problem.message.toString());
    } catch (_) {
      if (mounted) {
        setState(() =>
            error = 'Не удалось сохранить событие. Введённые данные остались.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = minute;
    return Scaffold(
      appBar: AppBar(
          title: Text(
              widget.existing == null ? 'Новое событие' : 'Изменить событие')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
            controller: title,
            enabled: !busy,
            decoration: const InputDecoration(labelText: 'Название')),
        DropdownButtonFormField<String>(
            initialValue: kind,
            decoration: const InputDecoration(labelText: 'Категория'),
            items: [
              for (final e in calendarEventKinds.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value))
            ],
            onChanged: busy
                ? null
                : (v) {
                    if (v != null) setState(() => kind = v);
                  }),
        ListTile(
            title: Text(dayKey(day)),
            trailing: const Icon(Icons.calendar_month),
            onTap: busy ? null : pickDay),
        ListTile(
            title: Text(m == null
                ? 'Время не указано'
                : MaterialLocalizations.of(context)
                    .formatTimeOfDay(TimeOfDay(hour: m ~/ 60, minute: m % 60))),
            onTap: busy ? null : pickTime,
            trailing: m == null
                ? const Icon(Icons.schedule)
                : IconButton(
                    onPressed:
                        busy ? null : () => setState(() => minute = null),
                    icon: const Icon(Icons.close),
                    tooltip: 'Убрать время')),
        TextField(
            controller: details,
            enabled: !busy,
            maxLines: 3,
            decoration:
                const InputDecoration(labelText: 'Описание (необязательно)')),
        if (error != null) Text(error!),
        if (busy) const LinearProgressIndicator(),
        FilledButton(
            onPressed: busy ? null : save, child: const Text('Сохранить')),
      ]),
    );
  }
}
