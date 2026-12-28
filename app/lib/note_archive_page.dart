import 'package:material_ui/material_ui.dart';

import 'journal.dart';
import 'note_archive.dart';
import 'note_extras_page.dart';

/// Browsing the archive is read-only. NoteExtrasPage performs only explicit
/// attachment/label edits. The optional calendar action returns a date to the
/// caller; it never changes the shared note editor or creates a note itself.
class NoteArchivePage extends StatefulWidget {
  const NoteArchivePage(
      {super.key, this.onChanged, this.allowOpenCalendar = false});
  final VoidCallback? onChanged;
  final bool allowOpenCalendar;
  @override
  State<NoteArchivePage> createState() => _NoteArchivePageState();
}

class _NoteArchivePageState extends State<NoteArchivePage> {
  final query = TextEditingController(),
      tag = TextEditingController(),
      category = TextEditingController();
  DateTimeRange? range;
  NoteArchiveLabelKind? kind;
  NoteArchiveFilter applied = NoteArchiveFilter();
  final entries = <NoteArchiveEntry>[];
  String? next, error;
  bool busy = false, loaded = false;
  int epoch = 0;

  @override
  void initState() {
    super.initState();
    load(reset: true);
  }

  @override
  void dispose() {
    query.dispose();
    tag.dispose();
    category.dispose();
    super.dispose();
  }

  Future<void> load({required bool reset}) async {
    if (!reset && (busy || next == null)) return;
    final token = reset ? ++epoch : epoch;
    final cursor = reset ? null : next;
    final filter = applied;
    setState(() {
      busy = true;
      error = null;
      if (reset) {
        entries.clear();
        next = null;
        loaded = false;
      }
    });
    try {
      final page = await readNoteArchivePage(await openJournal(), filter,
          beforeDay: cursor);
      if (!mounted || token != epoch) return;
      setState(() {
        entries.addAll(page.entries);
        next = page.nextDay;
        loaded = true;
        busy = false;
      });
    } catch (e) {
      if (!mounted || token != epoch) return;
      setState(() {
        error = e is FormatException
            ? e.message
            : 'Не удалось прочитать архив заметок.';
        busy = false;
      });
    }
  }

  Future<void> search() async {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      applied = NoteArchiveFilter(
          fromDay: range == null ? null : dayKey(range!.start),
          throughDay: range == null ? null : dayKey(range!.end),
          query: query.text,
          tag: tag.text,
          category: category.text,
          kind: kind);
    } on FormatException catch (e) {
      setState(() => error = e.message);
      return;
    }
    await load(reset: true);
  }

  Future<void> chooseRange() async {
    final selected = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200, 12, 31),
        initialDateRange: range);
    if (mounted && selected != null) setState(() => range = selected);
  }

  String dayLabel(String key) =>
      MaterialLocalizations.of(context).formatFullDate(DateTime.parse(key));
  String rangeText() {
    final value = range;
    if (value == null) return 'Все даты';
    return '${dayLabel(dayKey(value.start))} — ${dayLabel(dayKey(value.end))}';
  }

  Future<void> open(NoteArchiveEntry entry) async {
    var changed = false;
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => NoteExtrasPage(
                day: DateTime.parse(entry.day),
                onChanged: () {
                  changed = true;
                  if (mounted) widget.onChanged?.call();
                })));
    if (mounted && changed) await load(reset: true);
  }

  Widget controls() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text(
            'Сохранённые заметки за все годы. Поиск по тексту, меткам и датам.'),
        const SizedBox(height: 8),
        TextField(
            controller: query,
            decoration: const InputDecoration(
                labelText: 'Поиск',
                hintText: 'Текст заметки или название метки',
                prefixIcon: Icon(Icons.search)),
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => search()),
        Wrap(spacing: 6, runSpacing: 4, children: [
          ChoiceChip(
              label: const Text('Текст и метки'),
              selected: kind == null,
              onSelected: (_) => setState(() => kind = null)),
          ChoiceChip(
              label: const Text('Теги'),
              selected: kind == NoteArchiveLabelKind.tag,
              onSelected: (_) =>
                  setState(() => kind = NoteArchiveLabelKind.tag)),
          ChoiceChip(
              label: const Text('Категории'),
              selected: kind == NoteArchiveLabelKind.category,
              onSelected: (_) =>
                  setState(() => kind = NoteArchiveLabelKind.category)),
        ]),
        ExpansionTile(title: const Text('Дополнительные фильтры'), children: [
          TextField(
              controller: tag,
              decoration: const InputDecoration(
                  labelText: 'Тег (точно, необязательно)')),
          TextField(
              controller: category,
              decoration: const InputDecoration(
                  labelText: 'Категория (точно, необязательно)')),
          OutlinedButton.icon(
              onPressed: chooseRange,
              icon: const Icon(Icons.calendar_month),
              label: Text(rangeText())),
          if (range != null)
            TextButton(
                onPressed: () => setState(() => range = null),
                child: const Text('Все даты')),
        ]),
        FilledButton.icon(
            onPressed: search,
            icon: const Icon(Icons.search),
            label: const Text('Найти')),
        const SizedBox(height: 8),
        if (loaded) Text('Найдено в просмотренных датах: ${entries.length}'),
      ]);

  Widget row(NoteArchiveEntry entry) {
    final labels = entry.labels
        .take(4)
        .map((label) => label.kind == 'tag' ? '#${label.label}' : label.label)
        .join(' · ');
    final summary = [
      entry.excerpt.isEmpty ? 'Пустая сохранённая заметка' : entry.excerpt,
      if (labels.isNotEmpty) labels,
      if (entry.labels.length > 4) 'Ещё меток: ${entry.labels.length - 4}',
      if (entry.attachmentCount > 0) 'Вложений: ${entry.attachmentCount}',
    ].join('\n');
    return Card(
        child: ListTile(
            title: Text(dayLabel(entry.day)),
            subtitle:
                Text(summary, maxLines: 5, overflow: TextOverflow.ellipsis),
            leading: const Icon(Icons.notes),
            trailing: widget.allowOpenCalendar
                ? IconButton(
                    tooltip: 'Открыть дату в календаре',
                    icon: const Icon(Icons.calendar_month),
                    onPressed: busy
                        ? null
                        : () =>
                            Navigator.pop(context, DateTime.parse(entry.day)))
                : const Icon(Icons.chevron_right),
            onTap: busy ? null : () => open(entry)));
  }

  Widget footer() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          TextButton(
              onPressed: busy ? null : () => load(reset: !loaded),
              child: Text('$error Повторить')),
        if (!busy && error == null && loaded && entries.isEmpty)
          Text(next == null
              ? 'По выбранным условиям заметок не найдено.'
              : 'В просмотренной части совпадений пока нет.'),
        if (next != null && error == null)
          OutlinedButton(
              onPressed: busy ? null : () => load(reset: false),
              child: Text(entries.isEmpty
                  ? 'Продолжить поиск по предыдущим датам'
                  : 'Ещё заметки')),
      ]);

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Архив заметок')),
      body: SafeArea(
          child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: entries.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) return controls();
                if (index == entries.length + 1) return footer();
                return row(entries[index - 1]);
              })));
}
