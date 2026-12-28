import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import 'analytics_service.dart';
import 'character_archive_page.dart';
import 'chronicle_archive_page.dart';
import 'chronicle_history.dart';
import 'journal.dart';
import 'measures.dart';
// Bind exact transaction-safe legacy reader exposed by focus, and shared
// history route in main; no readProgress/reconcile from analytics queries.
import 'legacy_progress.dart' show readLegacyProgressIn;

typedef OpenAnalyticsHistory = Future<void> Function(
    AnalyticsRange range, int cycleId, LedgerMetric metric);
const _spanLabels = {
  AnalyticsSpan.day: 'День',
  AnalyticsSpan.week: 'Неделя',
  AnalyticsSpan.month: 'Месяц',
  AnalyticsSpan.year: 'Год',
  AnalyticsSpan.custom: 'Период',
};
const _metricLabels = {
  LedgerMetric.xp: 'XP',
  LedgerMetric.peseta: 'Песеты',
  LedgerMetric.isotret: 'Изотрет'
};
DateTime _localDay(DateTime day) => DateTime(day.year, day.month, day.day);

String _bucketLabel(BuildContext context, AnalyticsBucket bucket) {
  final m = MaterialLocalizations.of(context);
  final first = m.formatMediumDate(_localDay(bucket.first));
  if (bucket.days == 1) return first;
  return '$first — ${m.formatMediumDate(_localDay(bucket.last))}';
}

String _plus(int n) => n > 0 ? '+$n' : n.toString();
String _duration(Duration d) =>
    '${d.inMinutes} мин${d.inSeconds % 60 == 0 ? '' : ' ${d.inSeconds % 60} с'}';

class AnalyticsDashboardPage extends StatefulWidget {
  const AnalyticsDashboardPage(
      {super.key, required this.initialDay, this.openHistory});
  final DateTime initialDay;
  final OpenAnalyticsHistory? openHistory;
  @override
  State<AnalyticsDashboardPage> createState() => _AnalyticsDashboardPageState();
}

class _AnalyticsDashboardPageState extends State<AnalyticsDashboardPage> {
  late DateTime anchor = DateUtils.dateOnly(widget.initialDay);
  AnalyticsSpan span = AnalyticsSpan.day;
  LedgerMetric metric = LedgerMetric.xp;
  late Measure measure = Measure.values.first;
  late AnalyticsRange range = AnalyticsRange.anchored(span, anchor);
  late Future<AnalyticsSnapshot> data = load();
  Future<AnalyticsSnapshot> load() async =>
      readAnalytics(await openJournal(), range,
          readLegacy: readLegacyProgressIn);
  void update(AnalyticsSpan selected, AnalyticsRange next, DateTime day) {
    setState(() {
      span = selected;
      range = next;
      anchor = day;
      data = load();
    });
  }

  Future<void> selectSpan(AnalyticsSpan selected) async {
    if (selected != AnalyticsSpan.custom) {
      update(selected, AnalyticsRange.anchored(selected, anchor), anchor);
      return;
    }
    final chosen = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200, 12, 31),
        initialDateRange: DateTimeRange(
            start: _localDay(range.first), end: _localDay(range.last)));
    if (!mounted || chosen == null) return;
    try {
      update(selected, AnalyticsRange(chosen.start, chosen.end), chosen.end);
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> chooseDay() async {
    if (span == AnalyticsSpan.custom) {
      await selectSpan(span);
      return;
    }
    final picked = await showDatePicker(
        context: context,
        initialDate: anchor,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200, 12, 31));
    if (!mounted || picked == null) return;
    update(span, AnalyticsRange.anchored(span, picked), picked);
  }

  Future<void> openLedger(AnalyticsSnapshot stats) async {
    final cycle = stats.activeCycleId;
    if (cycle == null) return;
    final callback = widget.openHistory;
    if (callback != null) {
      await callback(stats.range, cycle, metric);
      return;
    }
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => ChronicleArchivePage(
                initialDay: _localDay(stats.range.last),
                initialFilter: HistoryFilter(
                    fromDay: stats.range.firstKey,
                    throughDay: stats.range.lastKey,
                    categories: ledgerHistoryKinds,
                    cycleId: cycle))));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Аналитика')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final option in AnalyticsSpan.values)
            ChoiceChip(
                label: Text(_spanLabels[option]!),
                selected: span == option,
                onSelected: (_) => selectSpan(option))
        ]),
        OutlinedButton.icon(
            onPressed: chooseDay,
            icon: const Icon(Icons.calendar_month),
            label: Text(_bucketLabel(
                context, AnalyticsBucket(range.first, range.last)))),
        if (span == AnalyticsSpan.custom)
          const Text('До 366 дней за один просмотр.'),
        FutureBuilder<AnalyticsSnapshot>(
            future: data,
            builder: (context, state) {
              if (state.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (state.hasError || state.data == null) {
                return TextButton(
                    onPressed: () => setState(() {
                          data = load();
                        }),
                    child: const Text(
                        'Не удалось прочитать статистику. Повторить'));
              }
              final stats = state.data!,
                  whole = AnalyticsBucket(stats.range.first, stats.range.last);
              final buckets = analyticsBuckets(stats.range),
                  counts = stats.completions(whole);
              final total = stats.total(metric);
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text('Реальные действия',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge),
                                  const Text(
                                      'Отметки и измерения всех персонажей за выбранные даты.'),
                                  Text(
                                      'Дейлики: ${counts.daily} · Привычки: ${counts.habits}'),
                                  Text(
                                      'Завершённый фокус: ${_duration(stats.focus(whole))}'),
                                  ExpansionTile(
                                      title:
                                          const Text('Активность по периодам'),
                                      children: [
                                        for (final bucket in buckets)
                                          ListTile(
                                              title: Text(_bucketLabel(
                                                  context, bucket)),
                                              subtitle: Text(
                                                  'Дейлики: ${stats.completions(bucket).daily} · Привычки: ${stats.completions(bucket).habits}\nФокус: ${_duration(stats.focus(bucket))}')),
                                      ]),
                                ]))),
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text('Игровой прогресс',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge),
                                  Text(stats.legacy
                                      ? 'Прежние правила. Значения восстановлены из сохранённого прогресса; это не новый регистр начислений.'
                                      : 'Текущий персонаж · по дате действия; исправления пересчитывают прошлые даты.'),
                                  if (stats.activeStartDay != null &&
                                      stats.range.firstKey.compareTo(
                                              stats.activeStartDay!) <
                                          0)
                                    const Text(
                                        'Часть периода до создания текущего персонажа. Прошлый прогресс доступен в архиве.'),
                                  Wrap(spacing: 6, runSpacing: 6, children: [
                                    for (final m in LedgerMetric.values)
                                      ChoiceChip(
                                          label: Text(_metricLabels[m]!),
                                          selected: metric == m,
                                          onSelected: (_) =>
                                              setState(() => metric = m))
                                  ]),
                                  Text(_metricLabels[metric]!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  Text(
                                      'Начислено ${_plus(total.positive)} · Списано/исправлено ${total.negative}'),
                                  Text('Итог: ${_plus(signedNet(total))}'),
                                  ExpansionTile(
                                      initiallyExpanded: true,
                                      title: const Text(
                                          'График движения по датам'),
                                      children: [
                                        _SignedChart(
                                            buckets: buckets,
                                            amountFor: (bucket) =>
                                                stats.amount(metric, bucket))
                                      ]),
                                  if (stats.activeCycleId != null)
                                    TextButton.icon(
                                        onPressed: () => openLedger(stats),
                                        icon: const Icon(Icons.history),
                                        label: const Text(
                                            'Операции журнала за период')),
                                  TextButton.icon(
                                      onPressed: () => Navigator.push<void>(
                                          context,
                                          MaterialPageRoute(
                                              builder: (_) =>
                                                  const CharacterArchivePage())),
                                      icon: const Icon(
                                          Icons.inventory_2_outlined),
                                      label: const Text('Архив персонажей')),
                                ]))),
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text('Измерения',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge),
                                  const Text(
                                      'Среднее вычисляется только по записанным дням. Пропуск — не ноль и не невыполненная цель.'),
                                  Wrap(spacing: 6, runSpacing: 6, children: [
                                    for (final kind in Measure.values)
                                      ChoiceChip(
                                          label: Text(kind.label),
                                          selected: measure == kind,
                                          onSelected: (_) =>
                                              setState(() => measure = kind))
                                  ]),
                                  _MeasureSummaryLine(
                                      summary:
                                          stats.measure(measure.name, whole),
                                      unit: measure.unit),
                                  ExpansionTile(
                                      initiallyExpanded: true,
                                      title: const Text('Измерения по датам'),
                                      children: [
                                        for (final bucket in buckets)
                                          _MeasurementBucketRow(
                                              bucket: bucket,
                                              summary: stats.measure(
                                                  measure.name, bucket),
                                              unit: measure.unit,
                                              value: bucket.days == 1
                                                  ? (stats.measurements[measure
                                                      .name]?[bucket.firstKey])
                                                  : null),
                                      ]),
                                ]))),
                    Card(
                        child: ListTile(
                            leading: const Icon(Icons.insights),
                            title:
                                const Text('История характеристик и навыков'),
                            subtitle: Text(stats.legacy
                                ? 'Прежние оценки доступны в развитии и архиве'
                                : stats.activeStartDay != null &&
                                        stats.range.lastKey.compareTo(stats.activeStartDay!) <
                                            0
                                    ? 'Текущий персонаж ещё не существовал в этот период'
                                    : 'Изменения XP по сохранённым начислениям текущего персонажа'),
                            trailing: const Icon(Icons.chevron_right),
                            enabled: stats.activeCycleId != null &&
                                (stats.activeStartDay == null ||
                                    stats.range.lastKey
                                            .compareTo(stats.activeStartDay!) >=
                                        0),
                            onTap: stats.activeCycleId == null ||
                                    (stats.activeStartDay != null &&
                                        stats.range.lastKey.compareTo(stats.activeStartDay!) <
                                            0)
                                ? null
                                : () => Navigator.push<void>(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) => _TagPickerPage(
                                            cycleId: stats.activeCycleId!,
                                            range: stats.range))))),
                  ]);
            })
      ])));
}

// Exact labelled bars remain readable at 375px and without relying on color.
class _SignedChart extends StatelessWidget {
  const _SignedChart({required this.buckets, required this.amountFor});
  final List<AnalyticsBucket> buckets;
  final SignedAmounts Function(AnalyticsBucket) amountFor;
  @override
  Widget build(BuildContext context) {
    final amounts = [for (final b in buckets) amountFor(b)];
    final scale = amounts.fold<int>(
        1, (n, a) => math.max(n, math.max(a.positive, -a.negative)));
    final colors = Theme.of(context).colorScheme;
    return Column(children: [
      for (var i = 0; i < buckets.length; i++)
        Semantics(
            excludeSemantics: true,
            label:
                '${_bucketLabel(context, buckets[i])}: начислено ${amounts[i].positive}, списано ${-amounts[i].negative}, итог ${signedNet(amounts[i])}',
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          children: [
                            Text(_bucketLabel(context, buckets[i])),
                            Text(
                                '${_plus(amounts[i].positive)} / ${amounts[i].negative} · ${_plus(signedNet(amounts[i]))}'),
                          ]),
                      const SizedBox(height: 4),
                      Row(children: [
                        Expanded(
                            child: Align(
                                alignment: Alignment.centerRight,
                                child: FractionallySizedBox(
                                    widthFactor: -amounts[i].negative / scale,
                                    child: ColoredBox(
                                        color: colors.error,
                                        child: const SizedBox(height: 8))))),
                        ColoredBox(
                            color: colors.outline,
                            child: const SizedBox(width: 1, height: 12)),
                        Expanded(
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                    widthFactor: amounts[i].positive / scale,
                                    child: ColoredBox(
                                        color: colors.primary,
                                        child: const SizedBox(height: 8)))))
                      ])
                    ]))),
    ]);
  }
}

class _MeasureSummaryLine extends StatelessWidget {
  const _MeasureSummaryLine({required this.summary, required this.unit});
  final MeasurementSummary summary;
  final String unit;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(summary.observedMean == null
            ? 'Среднее: нет записей'
            : 'Среднее: ${summary.observedMean!.toStringAsFixed(1)} $unit'),
        Text(
            'Записано: ${summary.observed} · Без записи: ${summary.missing} · Цель достигнута: ${summary.hits}'),
      ]);
}

class _MeasurementBucketRow extends StatelessWidget {
  const _MeasurementBucketRow(
      {required this.bucket,
      required this.summary,
      required this.unit,
      this.value});
  final AnalyticsBucket bucket;
  final MeasurementSummary summary;
  final String unit;
  final RecordValue? value;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_bucketLabel(context, bucket)),
        if (summary.observed == 0)
          const Text('Нет записи')
        else if (value != null) ...[
          Text(
              '${value!.amount} / ${value!.goal} $unit · ${value!.goalHit ? 'Цель достигнута' : 'Цель не достигнута'}'),
          LinearProgressIndicator(
              value: (value!.amount / value!.goal).clamp(0.0, 1.0).toDouble()),
        ] else ...[
          _MeasureSummaryLine(summary: summary, unit: unit),
          LinearProgressIndicator(
              value: summary.hits / summary.observed,
              semanticsLabel: 'Доля достигнутых целей среди записанных дней')
        ]
      ]));
}

class _TagPickerPage extends StatefulWidget {
  const _TagPickerPage({required this.cycleId, required this.range});
  final int cycleId;
  final AnalyticsRange range;
  @override
  State<_TagPickerPage> createState() => _TagPickerPageState();
}

class _TagPickerPageState extends State<_TagPickerPage> {
  final tags = <TagAnalyticsChoice>[];
  int? next = 0;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    more();
  }

  Future<void> more() async {
    if (busy || next == null) return;
    final cursor = next!;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final page = await readAnalyticsTags(await openJournal(), widget.cycleId,
          afterId: cursor);
      if (mounted) {
        setState(() {
          tags.addAll(page.tags);
          next = page.nextId;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Не удалось загрузить характеристики и навыки.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Характеристики и навыки')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        if (tags.isEmpty && !busy && error == null)
          const Text('Нет характеристик или навыков с историей.'),
        for (final tag in tags)
          ListTile(
              title: Text(tag.name),
              subtitle: Text([
                tag.kind == 'trait' ? 'Характеристика' : 'Навык',
                if (tag.group.isNotEmpty) tag.group
              ].join(' · ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                      builder: (_) => _TagAnalyticsPage(
                          cycleId: widget.cycleId,
                          range: widget.range,
                          choice: tag)))),
        if (error != null) Text(error!),
        if (next != null)
          TextButton(
              onPressed: busy ? null : more,
              child: Text(error == null ? 'Ещё' : 'Повторить')),
        if (busy) const LinearProgressIndicator(),
      ])));
}

class _TagAnalyticsPage extends StatefulWidget {
  const _TagAnalyticsPage(
      {required this.cycleId, required this.range, required this.choice});
  final int cycleId;
  final AnalyticsRange range;
  final TagAnalyticsChoice choice;
  @override
  State<_TagAnalyticsPage> createState() => _TagAnalyticsPageState();
}

class _TagAnalyticsPageState extends State<_TagAnalyticsPage> {
  late Future<TagAnalytics> data = load();
  Future<TagAnalytics> load() async => readTagAnalytics(
      await openJournal(), widget.cycleId, widget.choice, widget.range);
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.choice.name)),
      body: SafeArea(
          child: FutureBuilder<TagAnalytics>(
              future: data,
              builder: (context, state) {
                if (state.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (state.hasError || state.data == null) {
                  return Center(
                      child: TextButton(
                          onPressed: () => setState(() {
                                data = load();
                              }),
                          child:
                              const Text('Не удалось загрузить. Повторить')));
                }
                final tag = state.data!,
                    buckets = analyticsBuckets(widget.range),
                    last = widget.range.lastKey;
                return ListView(padding: const EdgeInsets.all(16), children: [
                  Text(
                      'Накоплено к концу периода: ${tag.earnedThrough(last)} XP'),
                  if (tag.choice.kind == 'trait')
                    Text(tag.choice.baseline == null
                        ? 'Начальная самооценка неизвестна'
                        : 'Начальная самооценка: ${tag.choice.baseline}'),
                  if (tag.displayedTraitValue(last) != null)
                    Text('Оценка: ${tag.displayedTraitValue(last)} / 100'),
                  if (tag.skillTier(last) != null)
                    Text('Ступень навыка: ${tag.skillTier(last)}'),
                  const Text(
                      'XP развития по журналу, включая отмены и исправления.'),
                  _SignedChart(
                      buckets: buckets,
                      amountFor: (bucket) => bucket.keys
                          .map((key) =>
                              tag.deltas[key] ?? (positive: 0, negative: 0))
                          .fold(
                              (positive: 0, negative: 0),
                              (a, b) => (
                                    positive: a.positive + b.positive,
                                    negative: a.negative + b.negative
                                  ))),
                  ExpansionTile(
                      title: const Text('Оценка по периодам'),
                      children: [
                        for (final bucket in buckets)
                          ListTile(
                              title: Text(_bucketLabel(context, bucket)),
                              subtitle: Text(bucket.lastKey
                                          .compareTo(tag.startDay) <
                                      0
                                  ? 'До создания персонажа'
                                  : '${tag.earnedThrough(bucket.lastKey)} XP · ${tag.choice.kind == 'trait' ? tag.displayedTraitValue(bucket.lastKey)?.toString() ?? 'Оценка неизвестна' : tag.skillTier(bucket.lastKey)?.toString() ?? 'Ступень неизвестна'}'))
                      ]),
                ]);
              })));
}
