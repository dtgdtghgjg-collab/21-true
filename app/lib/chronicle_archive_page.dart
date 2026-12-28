import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'chronicle_history.dart';
import 'character_archive_page.dart';
import 'journal.dart' show dayKey;

class ChronicleArchivePage extends StatefulWidget {
  const ChronicleArchivePage({this.initialDay, this.initialFilter, super.key});
  final DateTime? initialDay;
  final HistoryFilter? initialFilter;
  @override
  State<ChronicleArchivePage> createState() => _ChronicleArchivePageState();
}

class _ChronicleArchivePageState extends State<ChronicleArchivePage> {
  final query = TextEditingController();
  final entries = <HistoryEntry>[];
  late final cycles = readHistoryCycles();
  Timer? debounce;
  String? from, through;
  Set<HistoryKind>? categories;
  String get categoryValue => categories == null
      ? 'all'
      : categories!.length == 1
          ? categories!.single.name
          : 'ledger';
  int? cycle;
  HistoryCursor? next;
  bool loading = false;
  bool failed = false;
  int request = 0;

  @override
  void initState() {
    super.initState();
    final day = widget.initialDay, initial = widget.initialFilter;
    if (day != null) from = through = dayKey(day);
    if (initial != null) {
      from = initial.fromDay;
      through = initial.throughDay;
      categories = initial.categories;
      cycle = initial.cycleId;
      query.text = initial.query;
    }
    unawaited(load(reset: true));
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    super.dispose();
  }

  Future<void> load({required bool reset}) async {
    if (!reset && (loading || next == null)) return;
    final generation = ++request;
    final cursor = reset ? null : next;
    final filter = HistoryFilter(
        fromDay: from,
        throughDay: through,
        categories: categories,
        cycleId: cycle,
        query: query.text);
    setState(() {
      loading = true;
      failed = false;
      if (reset) {
        entries.clear();
        next = null;
      }
    });
    try {
      final page = await readHistoryPage(filter, cursor: cursor);
      if (!mounted || generation != request) return;
      setState(() {
        entries.addAll(page.entries);
        next = page.nextCursor;
        loading = false;
      });
    } catch (_) {
      if (!mounted || generation != request) return;
      setState(() {
        loading = false;
        failed = true;
      });
    }
  }

  void reload() {
    debounce?.cancel();
    unawaited(load(reset: true));
  }

  void searchChanged(String _) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 300), reload);
  }

  Future<void> pickDate(bool start) async {
    (String?, String?) bounds;
    try {
      bounds = await readHistoryBounds();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось загрузить даты архива.')));
      }
      return;
    }
    if (!mounted) return;
    final now = DateTime.now();
    final first = DateTime.tryParse(bounds.$1 ?? dayKey(now)) ?? now;
    final last = DateTime.tryParse(bounds.$2 ?? dayKey(now)) ?? now;
    final earliest = first.isBefore(now) ? first : now;
    final latest = last.isAfter(now) ? last : now;
    final chosen =
        DateTime.tryParse((start ? from : through) ?? dayKey(now)) ?? now;
    final selected = await showDatePicker(
        context: context,
        initialDate: chosen,
        firstDate: chosen.isBefore(earliest) ? chosen : earliest,
        lastDate: chosen.isAfter(latest) ? chosen : latest);
    if (selected == null || !mounted) return;
    final day = dayKey(selected);
    setState(() {
      if (start) {
        from = day;
        if (through != null && through!.compareTo(day) < 0) through = day;
      } else {
        through = day;
        if (from != null && from!.compareTo(day) > 0) from = day;
      }
    });
    reload();
  }

  Widget filters() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
          controller: query,
          onChanged: searchChanged,
          onSubmitted: (_) => reload(),
          decoration: InputDecoration(
              labelText: 'Поиск по истории',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Очистить поиск',
                  onPressed: () {
                    query.clear();
                    reload();
                  }))),
      DropdownButton<String>(
          isExpanded: true,
          value: categoryValue,
          items: [
            const DropdownMenuItem(value: 'all', child: Text('Все категории')),
            const DropdownMenuItem(
                value: 'ledger', child: Text('Начисления и операции')),
            for (final kind in HistoryKind.values)
              DropdownMenuItem(value: kind.name, child: Text(kind.label)),
          ],
          onChanged: (value) {
            setState(() => categories = value == null || value == 'all'
                ? null
                : value == 'ledger'
                    ? ledgerHistoryKinds
                    : {HistoryKind.values.byName(value)});
            reload();
          }),
      FutureBuilder<List<HistoryCycle>>(
          future: cycles,
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <HistoryCycle>[];
            if (rows.isEmpty) return const SizedBox.shrink();
            return DropdownButton<int>(
                isExpanded: true,
                value: cycle ?? 0,
                items: [
                  const DropdownMenuItem(
                      value: 0, child: Text('Все персонажи и личные записи')),
                  for (final row in rows)
                    DropdownMenuItem(value: row.id, child: Text(row.label)),
                ],
                onChanged: (value) {
                  setState(
                      () => cycle = value == null || value == 0 ? null : value);
                  reload();
                });
          }),
      Wrap(spacing: 8, children: [
        TextButton(
            onPressed: () => pickDate(true),
            child: Text(from == null ? 'С любой даты' : 'С $from')),
        TextButton(
            onPressed: () => pickDate(false),
            child: Text(through == null ? 'До любой даты' : 'До $through')),
        if (from != null || through != null)
          TextButton(
              onPressed: () {
                setState(() {
                  from = null;
                  through = null;
                });
                reload();
              },
              child: const Text('Все даты')),
      ]),
      TextButton(
          onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const CharacterArchivePage())),
          child: const Text('Архив прежнего персонажа и его наград')),
      if (categoryValue == 'season')
        const Text(
            'Сезонные трофеи прежнего персонажа сохранены в его архиве.'),
      const Divider(),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Архив хроники')),
        body: SafeArea(
            child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: entries.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) return filters();
            if (index <= entries.length) {
              return HistoryEntryTile(entries[index - 1]);
            }
            if (loading) {
              return const Center(
                  child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator()));
            }
            if (failed) {
              return TextButton(
                  onPressed: () => load(reset: entries.isEmpty),
                  child: const Text('Не удалось загрузить. Повторить'));
            }
            if (next != null) {
              return TextButton(
                  onPressed: () => load(reset: false),
                  child: const Text('Показать ещё'));
            }
            return entries.isEmpty
                ? const ListTile(title: Text('Записей по этим условиям нет'))
                : const SizedBox.shrink();
          },
        )),
      );
}

String _two(int value) => value.toString().padLeft(2, '0');
String _minute(int value) => '${_two(value ~/ 60)}:${_two(value % 60)}';
String? _recorded(HistoryEntry entry) {
  final value = entry.recordedAt;
  if (value == null) return null;
  final time =
      DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
  return '${entry.kind == HistoryKind.focus ? 'Начато' : 'Записано'} ${dayKey(time)} ${_two(time.hour)}:${_two(time.minute)}';
}

String? _amount(HistoryEntry entry) {
  final n = entry.amount;
  if (n == null || entry.asset == null) return null;
  final unit = switch (entry.asset) {
    'xp' => 'XP',
    'peseta' => 'P',
    'isotret' => 'I',
    'trait_xp' => 'XP характеристики',
    'skill_xp' => 'XP навыка',
    _ => entry.asset!,
  };
  return '${n > 0 ? '+' : ''}$n $unit';
}

class HistoryEntryTile extends StatelessWidget {
  const HistoryEntryTile(this.entry, {super.key});
  final HistoryEntry entry;
  @override
  Widget build(BuildContext context) {
    final actual = entry.eventMinute == null
        ? entry.day
        : '${entry.day} · ${_minute(entry.eventMinute!)}';
    final recorded = _recorded(entry);
    final amount = _amount(entry);
    final planned = entry.kind == HistoryKind.event &&
        entry.day.compareTo(dayKey(DateTime.now())) > 0;
    final info = [
      '$actual · ${entry.kind.label}',
      if (planned) 'Запланировано',
      if (amount != null) amount,
      if (recorded != null) recorded,
      if (entry.details.isNotEmpty) entry.details,
    ].join('\n');
    return ListTile(
      title: Text(entry.title),
      subtitle: Text(info, maxLines: 6, overflow: TextOverflow.ellipsis),
      onTap: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text(entry.title),
                content: SingleChildScrollView(child: Text(info)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Закрыть'))
                ],
              )),
    );
  }
}
