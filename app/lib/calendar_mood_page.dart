import 'package:material_ui/material_ui.dart';

import 'calendar_data.dart';
import 'journal.dart';

class MoodPage extends StatefulWidget {
  const MoodPage(this.day, {this.clock = DateTime.now, super.key});
  final DateTime day;
  final DateTime Function() clock;
  @override
  State<MoodPage> createState() => _MoodPageState();
}

class _MoodPageState extends State<MoodPage> {
  static const pageSize = 30;
  late DateTime day =
      DateTime(widget.day.year, widget.day.month, widget.day.day);
  final custom = TextEditingController();
  int? level;
  Set<String> emotions = {};
  MoodEntry? entry;
  List<MoodEntry> history = [];
  int offset = 0;
  bool busy = true, loaded = false;
  String? status;

  bool get actualDay =>
      dayKey(day).compareTo(dayKey(widget.clock().toLocal())) <= 0;
  bool get editable => actualDay && loaded && !busy;
  bool get dirty =>
      level != entry?.level ||
      custom.text.trim() != (entry?.customText ?? '') ||
      !emotions.containsAll(entry?.emotions ?? const []) ||
      emotions.length != (entry?.emotions.length ?? 0);

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    custom.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() {
      busy = true;
      loaded = false;
      status = null;
    });
    try {
      final db = await openJournal();
      final result = await db.transaction((tx) async => (
            mood: await readCalendarMood(tx, day),
            rows:
                await readMoodHistory(tx, limit: pageSize + 1, offset: offset),
          ));
      if (!mounted) return;
      entry = result.mood;
      history = result.rows;
      level = entry?.level;
      emotions = (entry?.emotions ?? const <String>[]).toSet();
      custom.text = entry?.customText ?? '';
      loaded = true;
    } catch (_) {
      status = 'Не удалось загрузить настроение.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> discardDraft() async {
    if (!loaded || !dirty) return true;
    return await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: const Text('Не сохранять изменения?'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Продолжить редактирование')),
                      TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Не сохранять')),
                    ])) ==
        true;
  }

  Future<void> selectDay(DateTime next) async {
    if (!await discardDraft() || !mounted) return;
    day = next;
    await load();
  }

  Future<void> pickDay() async {
    final now = widget.clock().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final selected = await showDatePicker(
        context: context,
        initialDate: day.isAfter(today) ? today : day,
        firstDate: DateTime(1899),
        lastDate: today);
    if (selected != null && mounted) await selectDay(selected);
  }

  Future<void> save() async {
    if (!editable) return;
    setState(() => busy = true);
    try {
      final changed = await saveCalendarMood(
          await openJournal(), day, level, emotions, custom.text,
          at: widget.clock());
      if (!mounted) return;
      await load();
      if (loaded) {
        setState(
            () => status = changed ? 'Настроение сохранено' : 'Без изменений');
      }
    } on ArgumentError catch (problem) {
      if (mounted) setState(() => status = problem.message.toString());
    } catch (_) {
      if (mounted) {
        setState(() => status =
            'Не удалось сохранить запись. Изменения в форме остались.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> clear() async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text('Удалить настроение за ${dayKey(day)}?'),
                content: const Text(
                    'Оценка и выбранные эмоции этой даты будут удалены.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Удалить')),
                ]));
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await clearCalendarMood(await openJournal(), day);
      if (mounted) await load();
    } catch (_) {
      if (mounted) setState(() => status = 'Не удалось удалить запись.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> page(int next) async {
    setState(() => busy = true);
    try {
      final rows = await readMoodHistory(await openJournal(),
          limit: pageSize + 1, offset: next);
      if (mounted) {
        setState(() {
          history = rows;
          offset = next;
        });
      }
    } catch (_) {
      if (mounted) setState(() => status = 'Не удалось загрузить историю.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String summary(MoodEntry row) => [
        if (row.level != null) 'Уровень ${row.level} из $moodMax',
        ...row.emotions.map((e) => calendarEmotions[e] ?? e),
        if (row.customText.isNotEmpty) row.customText,
      ].join(' · ');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Настроение')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          ListTile(
              title: Text(dayKey(day)),
              trailing: const Icon(Icons.calendar_month),
              onTap: busy ? null : pickDay),
          if (busy) const LinearProgressIndicator(),
          if (!actualDay)
            const Text(
                'Будущая дата: настроение можно записать только за сегодня или прошедший день.'),
          if (loaded) ...[
            const Text('Уровень настроения · необязательно'),
            const Text('0 — низкое · 5 — среднее · 10 — высокое'),
            Wrap(spacing: 6, children: [
              for (var n = moodMin; n <= moodMax; n++)
                ChoiceChip(
                    label: Text('$n'),
                    selected: level == n,
                    onSelected: editable
                        ? (v) => setState(() => level = v ? n : null)
                        : null),
              ChoiceChip(
                  label: const Text('Без оценки'),
                  selected: level == null,
                  onSelected:
                      editable ? (_) => setState(() => level = null) : null),
            ]),
            const SizedBox(height: 12),
            const Text('Эмоции · можно выбрать несколько'),
            Wrap(spacing: 6, children: [
              for (final item in calendarEmotions.entries)
                FilterChip(
                    label: Text(item.value),
                    selected: emotions.contains(item.key),
                    onSelected: editable
                        ? (v) => setState(() {
                              if (v) {
                                emotions.add(item.key);
                              } else {
                                emotions.remove(item.key);
                              }
                            })
                        : null),
            ]),
            TextField(
                controller: custom,
                enabled: editable,
                maxLines: 2,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    labelText: 'Свои эмоции (необязательно)')),
            FilledButton(
                onPressed: editable ? save : null,
                child: const Text('Сохранить')),
            if (entry != null)
              TextButton(
                  onPressed: busy ? null : clear,
                  child: const Text('Удалить запись')),
          ],
          if (status != null) Text(status!),
          if (!loaded && !busy)
            TextButton(onPressed: load, child: const Text('Повторить')),
          const Divider(),
          const ListTile(
              title: Text('История настроения'),
              subtitle: Text('Только то, что ты записал сам.')),
          if (history.isEmpty && !busy) const Text('Пока нет записей'),
          for (final row in history.take(pageSize))
            ListTile(
                title: Text(row.day),
                subtitle: Text(summary(row)),
                onTap: busy ? null : () => selectDay(DateTime.parse(row.day))),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            TextButton(
                onPressed:
                    busy || offset == 0 ? null : () => page(offset - pageSize),
                child: const Text('Назад')),
            TextButton(
                onPressed: busy || history.length <= pageSize
                    ? null
                    : () => page(offset + pageSize),
                child: const Text('Дальше')),
          ]),
        ]),
      );
}
