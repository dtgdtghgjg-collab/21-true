import 'package:material_ui/material_ui.dart';

import 'journal.dart';
import 'real_items.dart';

String _dayLabel(BuildContext context, String key) =>
    MaterialLocalizations.of(context).formatFullDate(DateTime.parse(key));
String _loadError(Object e) => e is RealItemProblem
    ? e.message
    : 'Не удалось прочитать сохранённые заметки.';

class _NoteRows extends StatefulWidget {
  const _NoteRows({required this.load, required this.row, required this.empty});
  final Future<RealItemNotePage> Function(String?) load;
  final Widget Function(RealItemNoteChoice note) row;
  final String empty;
  @override
  State<_NoteRows> createState() => _NoteRowsState();
}

class _NoteRowsState extends State<_NoteRows> {
  final notes = <RealItemNoteChoice>[];
  String? next;
  String? error;
  bool loaded = false, busy = false;
  @override
  void initState() {
    super.initState();
    more();
  }

  Future<void> more() async {
    if (busy || (loaded && next == null)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final page = await widget.load(loaded ? next : null);
      if (!mounted) return;
      setState(() {
        notes.addAll(page.notes);
        next = page.nextDay;
        loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => error = _loadError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (loaded && notes.isEmpty && error == null) Text(widget.empty),
        for (final note in notes) widget.row(note),
        if (error != null)
          TextButton(
              onPressed: busy ? null : more, child: Text('$error Повторить')),
        if (next != null && error == null)
          TextButton(
              onPressed: busy ? null : more, child: const Text('Ещё заметки')),
        if (busy) const LinearProgressIndicator(),
      ]);
}

/// The selection is only a local draft; the use editor persists it atomically.
class RealItemNoteLinksPicker extends StatefulWidget {
  const RealItemNoteLinksPicker(
      {super.key,
      required this.startDay,
      required this.endDay,
      required this.selected});
  final String startDay;
  final String? endDay;
  final Set<String> selected;
  @override
  State<RealItemNoteLinksPicker> createState() =>
      _RealItemNoteLinksPickerState();
}

class _RealItemNoteLinksPickerState extends State<RealItemNoteLinksPicker> {
  late final selected = Set<String>.of(widget.selected);
  int selectedLimit = 40;
  bool outside(String day) =>
      day.compareTo(widget.startDay) < 0 ||
      (widget.endDay != null && day.compareTo(widget.endDay!) > 0);
  void toggle(String day, bool value) {
    setState(() {
      if (value) {
        selected.add(day);
      } else {
        selected.remove(day);
      }
    });
  }

  Future<void> chooseDate() async {
    final first = DateTime.parse(widget.startDay);
    final last = widget.endDay == null
        ? DateTime(2200, 12, 31)
        : DateTime.parse(widget.endDay!);
    if (last.isBefore(first)) return;
    final picked = await showDatePicker(
        context: context, initialDate: first, firstDate: first, lastDate: last);
    if (!mounted || picked == null) return;
    try {
      final key = dayKey(picked);
      final page = await readRealItemNoteChoices(await openJournal(), key, key);
      if (!mounted) return;
      if (page.notes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('На эту дату нет сохранённой заметки.')));
      } else {
        toggle(key, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_loadError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = selected.toList()..sort((a, b) => b.compareTo(a));
    final outsideCount = days.where(outside).length;
    return Scaffold(
        appBar: AppBar(title: const Text('Связать с заметками')),
        bottomNavigationBar: SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(
                    onPressed: () =>
                        Navigator.pop(context, Set<String>.of(selected)),
                    child: Text('Применить связи (${selected.length})')))),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text(
              'Выбери уже сохранённые заметки по датам использования. Новые заметки здесь не создаются.'),
          if (outsideCount > 0)
            Text(
                'Связей за пределами периода: $outsideCount. Перед сохранением измени период или явно сними эти связи.'),
          if (days.isNotEmpty)
            ExpansionTile(
                title: Text('Выбранные даты: ${days.length}'),
                children: [
                  for (final day in days.take(selectedLimit))
                    ListTile(
                        title: Text(_dayLabel(context, day)),
                        subtitle:
                            outside(day) ? const Text('Вне периода') : null,
                        trailing: IconButton(
                            tooltip: 'Снять связь',
                            icon: const Icon(Icons.close),
                            onPressed: () => toggle(day, false))),
                  if (days.length > selectedLimit)
                    TextButton(
                        onPressed: () => setState(() => selectedLimit += 40),
                        child: const Text('Ещё выбранные даты'))
                ]),
          OutlinedButton.icon(
              onPressed: chooseDate,
              icon: const Icon(Icons.calendar_month),
              label: const Text('Найти заметку по дате')),
          const Divider(),
          _NoteRows(
              load: (before) async => readRealItemNoteChoices(
                  await openJournal(), widget.startDay, widget.endDay,
                  beforeDay: before),
              empty: 'В этом периоде нет сохранённых заметок.',
              row: (note) => CheckboxListTile(
                  title: Text(_dayLabel(context, note.day)),
                  subtitle: note.empty
                      ? const Text('Пустая сохранённая заметка')
                      : null,
                  value: selected.contains(note.day),
                  onChanged: (checked) => toggle(note.day, checked == true)))
        ])));
  }
}

class RealItemLinkedNotesPage extends StatelessWidget {
  const RealItemLinkedNotesPage({super.key, required this.useId});
  final int useId;
  Future<void> showNote(BuildContext context, String day) async {
    try {
      final body = await readRealItemNoteBody(await openJournal(), useId, day);
      if (!context.mounted) return;
      await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
                  title: Text(_dayLabel(c, day)),
                  content: SingleChildScrollView(
                      child: SelectableText(body == null
                          ? 'Связь или заметка больше недоступна.'
                          : body.isEmpty
                              ? 'Пустая сохранённая заметка.'
                              : body)),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Закрыть'))
                  ]));
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_loadError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Связанные заметки')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
            'Просмотр связанных записей. Редактирование заметок остаётся в календаре.'),
        _NoteRows(
            load: (before) async => readLinkedRealItemNotes(
                await openJournal(), useId, beforeDay: before),
            empty: 'Связанных заметок больше нет.',
            row: (note) => ListTile(
                title: Text(_dayLabel(context, note.day)),
                subtitle: note.empty
                    ? const Text('Пустая сохранённая заметка')
                    : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showNote(context, note.day)))
      ])));
}
