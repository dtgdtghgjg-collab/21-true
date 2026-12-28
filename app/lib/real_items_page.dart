import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'backups.dart' show assertPortableBudgetIn;
import 'journal.dart';
import 'media_assets.dart';
import 'real_items.dart';
import 'real_item_note_picker.dart';
import 'wallpaper_import.dart' show pickLocalWallpaperImage;

class PreparedRealItemImage {
  const PreparedRealItemImage(this.bytes, this.mime, this.label);
  final Uint8List bytes;
  final String mime, label;
}

typedef PrepareRealItemImage = Future<PreparedRealItemImage?> Function(
    BuildContext);
Future<PreparedRealItemImage?> prepareLocalRealItemImage(BuildContext _) async {
  final chosen =
      await pickLocalWallpaperImage(maxSide: 1024, allowAnimated: false);
  return chosen == null
      ? null
      : PreparedRealItemImage(chosen.bytes, chosen.mime, chosen.label);
}

String _error(Object e) => e is RealItemProblem
    ? e.message
    : e is FormatException
        ? e.message
        : 'Не удалось обработать запись. Проверь и попробуй ещё раз.';
String _date(BuildContext c, String key) =>
    MaterialLocalizations.of(c).formatMediumDate(DateTime.parse(key));
String _interval(BuildContext c, RealItemUse u) => u.endDay == null
    ? 'С ${_date(c, u.startDay)} · без даты окончания'
    : '${_date(c, u.startDay)} — ${_date(c, u.endDay!)}';
String _useText(BuildContext c, RealItemUse u) => [
      _interval(c, u),
      if (u.details.isNotEmpty) u.details,
      if (u.eventTitle != null)
        'Событие: ${u.eventTitle} · ${_date(c, u.eventDay!)}',
      if (u.eventOutsideInterval) 'Событие перенесено за пределы периода.',
      if (u.noteCount > 0) 'Связано заметок: ${u.noteCount}'
    ].join('\n');
Future<bool> _confirm(BuildContext context, String title, String content,
        String button) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) =>
            AlertDialog(title: Text(title), content: Text(content), actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Отмена')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true), child: Text(button))
            ])) ==
    true;

class _PagedRows<T> extends StatefulWidget {
  const _PagedRows(
      {super.key,
      required this.load,
      required this.row,
      required this.empty,
      this.header,
      this.card = false});
  final Future<RealItemPage<T>> Function(int?) load;
  final Widget Function(T) row;
  final Widget empty;
  final Widget? header;
  final bool card;
  @override
  State<_PagedRows<T>> createState() => _PagedRowsState<T>();
}

class _PagedRowsState<T> extends State<_PagedRows<T>> {
  final rows = <T>[];
  int? next;
  bool busy = false, loaded = false;
  String? error;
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
      final data = await widget.load(loaded ? next : null);
      if (mounted) {
        setState(() {
          rows.addAll(data.items);
          next = data.nextId;
          loaded = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loaded && rows.isEmpty && error == null) return widget.empty;
    final body =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.header != null && rows.isNotEmpty) widget.header!,
      for (final entry in rows) widget.row(entry),
      if (error != null)
        TextButton(
            onPressed: busy ? null : more, child: Text('$error Повторить')),
      if (next != null && error == null)
        TextButton(
            onPressed: busy ? null : more, child: const Text('Ещё записи')),
      if (busy) const LinearProgressIndicator(),
    ]);
    return widget.card ? Card(child: body) : body;
  }
}

class RealItemsPage extends StatefulWidget {
  const RealItemsPage(
      {super.key,
      required this.initialDay,
      this.prepareImage = prepareLocalRealItemImage,
      this.onItemOpened,
      this.onChanged});
  final DateTime initialDay;
  final PrepareRealItemImage? prepareImage;
  final VoidCallback? onItemOpened, onChanged;
  @override
  State<RealItemsPage> createState() => _RealItemsPageState();
}

class _RealItemsPageState extends State<RealItemsPage> {
  bool archived = false;
  int revision = 0;
  void refresh() {
    if (mounted) setState(() => revision++);
  }

  Future<void> create() async {
    final result = await Navigator.push<int>(
        context,
        MaterialPageRoute(
            builder: (_) => _ItemEditor(prepareImage: widget.prepareImage)));
    if (mounted && result != null) {
      widget.onChanged?.call();
      refresh();
    }
  }

  Future<void> open(RealItem item) async {
    widget.onItemOpened?.call();
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => RealItemDetailPage(
                itemId: item.id,
                initialDay: widget.initialDay,
                prepareImage: widget.prepareImage,
                onChanged: widget.onChanged)));
    refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Реальные вещи')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
            'Личные вещи, фотографии и история использования. Без игровых наград и покупок.'),
        Wrap(spacing: 8, children: [
          ChoiceChip(
              label: const Text('Мои вещи'),
              selected: !archived,
              onSelected: (_) => setState(() => archived = false)),
          ChoiceChip(
              label: const Text('Архив вещей'),
              selected: archived,
              onSelected: (_) => setState(() => archived = true)),
        ]),
        if (!archived)
          FilledButton.icon(
              onPressed: create,
              icon: const Icon(Icons.add),
              label: const Text('Добавить вещь')),
        _PagedRows<RealItem>(
            key: ValueKey((archived, revision)),
            load: (after) async => readRealItems(await openJournal(),
                archived: archived, afterId: after),
            empty: Text(archived
                ? 'В архиве пока нет вещей.'
                : 'Пока нет сохранённых вещей.'),
            row: (item) => Card(
                child: ListTile(
                    leading: Icon(item.imageAssetId == null
                        ? Icons.inventory_2_outlined
                        : Icons.image_outlined),
                    title: Text(item.title),
                    subtitle: Text(
                        [
                          if (item.description.isNotEmpty) item.description,
                          'Записей использования: ${item.usageCount}'
                        ].join('\n'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => open(item))))
      ])));
}

class _ItemImage extends StatefulWidget {
  const _ItemImage({required this.id});
  final String id;
  @override
  State<_ItemImage> createState() => _ItemImageState();
}

class _ItemImageState extends State<_ItemImage> {
  late Future<Uint8List> bytes = load();
  Future<Uint8List> load() async =>
      readMediaAssetBytes(await openJournal(), widget.id);
  @override
  void didUpdateWidget(_ItemImage old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) bytes = load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
      future: bytes,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        if (s.data == null) return const Text('Изображение недоступно.');
        return Image.memory(s.data!,
            height: 140,
            fit: BoxFit.contain,
            semanticLabel: 'Фотография вещи',
            errorBuilder: (_, __, ___) =>
                const Text('Не удалось открыть изображение.'));
      });
}

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({this.item, this.prepareImage});
  final RealItem? item;
  final PrepareRealItemImage? prepareImage;
  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final title = TextEditingController(text: widget.item?.title ?? '');
  late final description =
      TextEditingController(text: widget.item?.description ?? '');
  late String? assetId = widget.item?.imageAssetId;
  PreparedRealItemImage? prepared;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    title.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> existing() async {
    final id = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => const _MediaPicker()));
    if (mounted && id != null) {
      setState(() {
        assetId = id;
        prepared = null;
        error = null;
      });
    }
  }

  Future<void> importImage() async {
    final pick = widget.prepareImage;
    if (pick == null || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final image = await pick(context);
      if (mounted && image != null) {
        setState(() {
          prepared = image;
          assetId = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final image = prepared;
    try {
      final id = await saveRealItem(await openJournal(),
          id: widget.item?.id,
          expectedUpdatedAt: widget.item?.updatedAt,
          title: title.text,
          description: description.text,
          imageAssetId: assetId,
          attachImage: image == null
              ? null
              : (tx) async => (await saveMediaAssetIn(tx, image.bytes,
                      mime: image.mime, durationMs: null, label: image.label))
                  .id, checkBudget: (tx) async {
        await assertPortableBudgetIn(tx);
      });
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
          appBar: AppBar(
              title: Text(
                  widget.item == null ? 'Новая вещь' : 'Редактировать вещь')),
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(16), children: [
            TextField(
                controller: title,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Название')),
            TextField(
                controller: description,
                enabled: !busy,
                maxLines: 4,
                decoration: const InputDecoration(
                    labelText: 'Описание (необязательно)')),
            if (prepared != null)
              Image.memory(prepared!.bytes,
                  height: 140,
                  fit: BoxFit.contain,
                  semanticLabel: 'Предпросмотр'),
            if (assetId != null) _ItemImage(id: assetId!),
            OutlinedButton.icon(
                onPressed: busy ? null : existing,
                icon: const Icon(Icons.photo_library),
                label: const Text('Выбрать из сохранённых изображений')),
            if (widget.prepareImage != null)
              OutlinedButton.icon(
                  onPressed: busy ? null : importImage,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Загрузить своё изображение')),
            if (prepared != null || assetId != null)
              TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                            assetId = null;
                            prepared = null;
                          }),
                  child: const Text('Снять изображение')),
            const Text(
                'Фото прикрепляется при сохранении; исходный файл не изменяется.'),
            if (error != null) Semantics(liveRegion: true, child: Text(error!)),
            FilledButton(
                onPressed: busy ? null : save,
                child: const Text('Сохранить вещь')),
            if (busy) const LinearProgressIndicator()
          ]))));
}

class _MediaPicker extends StatefulWidget {
  const _MediaPicker();
  @override
  State<_MediaPicker> createState() => _MediaPickerState();
}

class _MediaPickerState extends State<_MediaPicker> {
  late Future<List<MediaAssetInfo>> data = load();
  Future<List<MediaAssetInfo>> load() async =>
      readMediaAssets(await openJournal(), kind: 'image');
  Future<void> preview(MediaAssetInfo asset) async {
    late final Uint8List bytes;
    try {
      bytes = await readMediaAssetBytes(await openJournal(), asset.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_error(e))));
      }
      return;
    }
    if (!mounted) return;
    final id = await Navigator.push<String>(
        context,
        MaterialPageRoute(
            builder: (c) => Scaffold(
                appBar: AppBar(title: const Text('Предпросмотр')),
                body: SafeArea(
                    child:
                        ListView(padding: const EdgeInsets.all(16), children: [
                  Image.memory(bytes,
                      height: 180,
                      fit: BoxFit.contain,
                      semanticLabel: 'Изображение'),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, asset.id),
                      child: const Text('Выбрать изображение'))
                ])))));
    if (mounted && id != null) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Сохранённые изображения')),
      body: SafeArea(
          child: FutureBuilder<List<MediaAssetInfo>>(
              future: data,
              builder: (c, s) {
                if (s.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (s.hasError) {
                  return Center(
                      child: TextButton(
                          onPressed: () => setState(() {
                                data = load();
                              }),
                          child: const Text(
                              'Не удалось прочитать изображения. Повторить')));
                }
                final values = s.data ?? [];
                if (values.isEmpty) {
                  return const Center(
                      child: Text('Нет сохранённых изображений.'));
                }
                return ListView.builder(
                    itemCount: values.length,
                    itemBuilder: (c, i) {
                      final asset = values[i];
                      return ListTile(
                          leading: const Icon(Icons.image_outlined),
                          title: Text(asset.label.isEmpty
                              ? 'Изображение'
                              : asset.label),
                          subtitle: Text(
                              '${asset.width ?? '?'} × ${asset.height ?? '?'} · ${asset.mime}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => preview(asset));
                    });
              })));
}

class RealItemDetailPage extends StatefulWidget {
  const RealItemDetailPage(
      {super.key,
      required this.itemId,
      required this.initialDay,
      this.prepareImage = prepareLocalRealItemImage,
      this.onChanged});
  final int itemId;
  final DateTime initialDay;
  final PrepareRealItemImage? prepareImage;
  final VoidCallback? onChanged;
  @override
  State<RealItemDetailPage> createState() => _RealItemDetailPageState();
}

class _RealItemDetailPageState extends State<RealItemDetailPage> {
  late Future<RealItem?> data = load();
  int revision = 0;
  bool busy = false;
  String? error;
  Future<RealItem?> load() async =>
      readRealItemIn(await openJournal(), widget.itemId);
  void refresh({bool changed = false}) {
    if (!mounted) return;
    setState(() {
      data = load();
      revision++;
      error = null;
    });
    if (changed) widget.onChanged?.call();
  }

  Future<void> mutate(Future<void> Function() action,
      {bool close = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      if (!mounted) return;
      if (close) {
        widget.onChanged?.call();
        Navigator.pop(context);
      } else {
        refresh(changed: true);
      }
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(RealItem item) async {
    final id = await Navigator.push<int>(
        context,
        MaterialPageRoute(
            builder: (_) =>
                _ItemEditor(item: item, prepareImage: widget.prepareImage)));
    if (mounted && id != null) refresh(changed: true);
  }

  Future<void> use(RealItem item, [RealItemUse? entry]) async {
    final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => _UseEditor(
                item: item, initialDay: widget.initialDay, entry: entry)));
    if (mounted && saved == true) refresh(changed: true);
  }

  Future<void> archive(RealItem item) async {
    final ok = item.archived ||
        await _confirm(
            context,
            'Перенести в архив?',
            'Вещь и записи использования сохранятся. Её можно восстановить.',
            'В архив');
    if (!mounted || !ok) return;
    await mutate(() async => archiveRealItem(await openJournal(), item.id,
        archive: !item.archived, expectedUpdatedAt: item.updatedAt));
  }

  Future<void> remove(RealItem item) async {
    final ok = await _confirm(
        context,
        'Удалить вещь навсегда?',
        '«${item.title}» и записей использования: ${item.usageCount}. Это необратимо. '
            'Связанные события календаря и сохранённые изображения останутся.',
        'Удалить навсегда');
    if (!mounted || !ok) return;
    await mutate(
        () async => deleteArchivedRealItem(await openJournal(), item.id,
            expectedUseCount: item.usageCount,
            expectedUpdatedAt: item.updatedAt),
        close: true);
  }

  Future<void> removeUse(RealItemUse entry) async {
    final ok = await _confirm(context, 'Удалить запись использования?',
        'Сама вещь и событие календаря останутся.', 'Удалить запись');
    if (!mounted || !ok) return;
    await mutate(() async => deleteRealItemUse(
        await openJournal(), entry.itemId, entry.id,
        expectedUpdatedAt: entry.updatedAt));
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
          appBar: AppBar(title: const Text('Вещь')),
          body: SafeArea(
              child: FutureBuilder<RealItem?>(
                  future: data,
                  builder: (c, s) {
                    if (s.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (s.hasError) {
                      return Center(
                          child: TextButton(
                              onPressed: () => refresh(),
                              child: const Text(
                                  'Не удалось загрузить. Повторить')));
                    }
                    final item = s.data;
                    if (item == null) {
                      return const Center(
                          child: Text('Вещь больше недоступна.'));
                    }
                    return ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Text(item.title,
                              style: Theme.of(context).textTheme.headlineSmall),
                          if (item.description.isNotEmpty)
                            Text(item.description),
                          if (item.imageAssetId != null)
                            _ItemImage(id: item.imageAssetId!),
                          if (item.archived) ...[
                            const Text(
                                'В архиве. Записи доступны для просмотра.'),
                            OutlinedButton(
                                onPressed: busy ? null : () => archive(item),
                                child: const Text('Восстановить вещь')),
                            TextButton(
                                onPressed: busy ? null : () => remove(item),
                                child: const Text('Удалить навсегда'))
                          ] else ...[
                            OutlinedButton(
                                onPressed: busy ? null : () => edit(item),
                                child: const Text('Редактировать вещь')),
                            OutlinedButton(
                                onPressed: busy ? null : () => archive(item),
                                child: const Text('Перенести в архив')),
                            FilledButton.icon(
                                onPressed: busy ? null : () => use(item),
                                icon: const Icon(Icons.add),
                                label:
                                    const Text('Указать период использования'))
                          ],
                          Text('История использования',
                              style: Theme.of(context).textTheme.titleLarge),
                          _PagedRows<RealItemUse>(
                              key: ValueKey(revision),
                              load: (after) async => readRealItemUses(
                                  await openJournal(), item.id, afterId: after),
                              empty:
                                  const Text('Записей использования пока нет.'),
                              row: (entry) => Card(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                        ListTile(
                                            title:
                                                Text(_interval(context, entry)),
                                            subtitle: Text([
                                              if (entry.details.isNotEmpty)
                                                entry.details,
                                              if (entry.eventTitle != null)
                                                'Событие: ${entry.eventTitle} · ${_date(context, entry.eventDay!)}',
                                              if (entry.eventOutsideInterval)
                                                'Событие перенесено за пределы периода.'
                                            ].join('\n'))),
                                        if (entry.noteCount > 0)
                                          TextButton.icon(
                                              onPressed: busy
                                                  ? null
                                                  : () => Navigator.push<void>(
                                                      context,
                                                      MaterialPageRoute(
                                                          builder: (_) =>
                                                              RealItemLinkedNotesPage(
                                                                  useId: entry
                                                                      .id))),
                                              icon: const Icon(Icons.notes),
                                              label: Text(
                                                  'Связанные заметки: ${entry.noteCount}')),
                                        if (!item.archived)
                                          Wrap(
                                              alignment: WrapAlignment.end,
                                              children: [
                                                TextButton(
                                                    onPressed: busy
                                                        ? null
                                                        : () =>
                                                            use(item, entry),
                                                    child:
                                                        const Text('Изменить')),
                                                TextButton(
                                                    onPressed: busy
                                                        ? null
                                                        : () =>
                                                            removeUse(entry),
                                                    child: const Text(
                                                        'Удалить запись'))
                                              ])
                                      ]))),
                          if (error != null)
                            Semantics(liveRegion: true, child: Text(error!)),
                          if (busy) const LinearProgressIndicator()
                        ]);
                  }))));
}

class _UseEditor extends StatefulWidget {
  const _UseEditor({required this.item, required this.initialDay, this.entry});
  final RealItem item;
  final DateTime initialDay;
  final RealItemUse? entry;
  @override
  State<_UseEditor> createState() => _UseEditorState();
}

class _UseEditorState extends State<_UseEditor> {
  late String start = widget.entry?.startDay ?? dayKey(widget.initialDay);
  late String? end = widget.entry?.endDay;
  late RealItemEvent? event = widget.entry?.eventId == null
      ? null
      : RealItemEvent(widget.entry!.eventId!, widget.entry!.eventDay!,
          widget.entry!.eventTitle!);
  late final details = TextEditingController(text: widget.entry?.details ?? '');
  late Set<String>? noteDays = widget.entry == null ? <String>{} : null;
  bool busy = false, loadingNotes = false;
  String? error, noteError;
  @override
  void initState() {
    super.initState();
    if (widget.entry != null) loadNoteLinks();
  }

  Future<void> loadNoteLinks() async {
    final entry = widget.entry;
    if (entry == null || loadingNotes) return;
    setState(() {
      loadingNotes = true;
      noteError = null;
    });
    try {
      final values = await readRealItemNoteDays(await openJournal(), entry.id);
      if (mounted) setState(() => noteDays = values);
    } catch (e) {
      if (mounted) setState(() => noteError = _error(e));
    } finally {
      if (mounted) setState(() => loadingNotes = false);
    }
  }

  Future<void> chooseNotes() async {
    final days = noteDays;
    if (days == null || busy) return;
    if (end != null && end!.compareTo(start) < 0) {
      setState(() => error = 'Сначала исправь даты периода.');
      return;
    }
    final selected = await Navigator.push<Set<String>>(
        context,
        MaterialPageRoute(
            builder: (_) => RealItemNoteLinksPicker(
                startDay: start, endDay: end, selected: days)));
    if (mounted && selected != null) {
      setState(() {
        noteDays = selected;
        error = null;
      });
    }
  }

  bool outsideNotes(String key) =>
      key.compareTo(start) < 0 || (end != null && key.compareTo(end!) > 0);

  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  Future<void> chooseDate(bool isStart) async {
    final first = isStart ? DateTime(1900) : DateTime.parse(start),
        last = DateTime(2200, 12, 31);
    final old = DateTime.parse(isStart ? start : end ?? start);
    final initial = old.isBefore(first)
        ? first
        : old.isAfter(last)
            ? last
            : old;
    final picked = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: first,
        lastDate: last);
    if (!mounted || picked == null) return;
    setState(() {
      if (isStart) {
        start = dayKey(picked);
      } else {
        end = dayKey(picked);
      }
      error = null;
    });
  }

  Future<void> chooseEvent() async {
    if (end != null && end!.compareTo(start) < 0) {
      setState(() => error = 'Сначала исправь даты периода.');
      return;
    }
    final value = await Navigator.push<RealItemEvent>(
        context,
        MaterialPageRoute(
            builder: (_) => _EventPicker(start: start, end: end)));
    if (mounted && value != null) {
      setState(() {
        event = value;
        error = null;
      });
    }
  }

  Future<void> save() async {
    if (busy || noteDays == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await saveRealItemUse(await openJournal(),
          id: widget.entry?.id,
          expectedUpdatedAt: widget.entry?.updatedAt,
          itemId: widget.item.id,
          startDay: start,
          endDay: end,
          eventId: event?.id,
          details: details.text,
          noteDays: noteDays);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
          appBar: AppBar(title: const Text('Период использования')),
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(widget.item.title,
                style: Theme.of(context).textTheme.titleLarge),
            OutlinedButton.icon(
                onPressed: busy ? null : () => chooseDate(true),
                icon: const Icon(Icons.calendar_month),
                label: Text('Начало: ${_date(context, start)}')),
            OutlinedButton.icon(
                onPressed: busy ? null : () => chooseDate(false),
                icon: const Icon(Icons.event_available),
                label: Text(end == null
                    ? 'Указать дату окончания'
                    : 'Конец: ${_date(context, end!)}')),
            if (end != null)
              TextButton(
                  onPressed: busy ? null : () => setState(() => end = null),
                  child: const Text('Снять дату окончания')),
            if (end == null) const Text('Без указанной даты окончания.'),
            TextField(
                controller: details,
                enabled: !busy,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: 'Заметка об использовании (необязательно)')),
            if (event != null)
              Text('Событие: ${event!.title} · ${_date(context, event!.day)}'),
            OutlinedButton.icon(
                onPressed: busy ? null : chooseEvent,
                icon: const Icon(Icons.link),
                label: Text(event == null
                    ? 'Связать с событием календаря'
                    : 'Изменить связь с событием')),
            if (event != null)
              TextButton(
                  onPressed: busy ? null : () => setState(() => event = null),
                  child: const Text('Снять связь')),
            const Text(
                'Связь использует существующее событие; отдельное событие не создаётся.'),
            if (loadingNotes) const LinearProgressIndicator(),
            if (noteError != null)
              TextButton(
                  onPressed: loadingNotes ? null : loadNoteLinks,
                  child: Text('$noteError Повторить')),
            if (noteDays != null) ...[
              Text('Связано заметок: ${noteDays!.length}'),
              if (noteDays!.any(outsideNotes))
                const Text(
                    'Есть заметки вне периода: измени даты или явно сними связи.'),
              OutlinedButton.icon(
                  onPressed: busy ? null : chooseNotes,
                  icon: const Icon(Icons.notes),
                  label: const Text('Связать с заметками')),
            ],
            if (error != null) Semantics(liveRegion: true, child: Text(error!)),
            FilledButton(
                onPressed: busy || noteDays == null ? null : save,
                child: const Text('Сохранить использование')),
            if (busy) const LinearProgressIndicator()
          ]))));
}

class _EventPicker extends StatefulWidget {
  const _EventPicker({required this.start, required this.end});
  final String start;
  final String? end;
  @override
  State<_EventPicker> createState() => _EventPickerState();
}

class _EventPickerState extends State<_EventPicker> {
  late String day = widget.start;
  Future<void> chooseDate() async {
    final first = DateTime.parse(widget.start),
        last = widget.end == null
            ? DateTime(2200, 12, 31)
            : DateTime.parse(widget.end!);
    final value = await showDatePicker(
        context: context,
        initialDate: DateTime.parse(day),
        firstDate: first,
        lastDate: last);
    if (mounted && value != null) setState(() => day = dayKey(value));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Событие календаря')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(
            onPressed: chooseDate,
            icon: const Icon(Icons.calendar_month),
            label: Text(_date(context, day))),
        _PagedRows<RealItemEvent>(
            key: ValueKey(day),
            load: (after) async =>
                readRealItemEvents(await openJournal(), day, afterId: after),
            empty: const Text('На эту дату нет событий.'),
            row: (entry) => ListTile(
                title: Text(entry.title),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, entry)))
      ])));
}

class RealItemsCalendarCard extends StatefulWidget {
  const RealItemsCalendarCard(
      {super.key,
      required this.day,
      this.prepareImage = prepareLocalRealItemImage,
      this.onItemOpened,
      this.onChanged,
      this.enabled = true});
  final DateTime day;
  final bool enabled;
  final PrepareRealItemImage? prepareImage;
  final VoidCallback? onItemOpened, onChanged;
  @override
  State<RealItemsCalendarCard> createState() => _RealItemsCalendarCardState();
}

class _RealItemsCalendarCardState extends State<RealItemsCalendarCard> {
  int revision = 0;
  Future<void> open(RealItemUse entry) async {
    widget.onItemOpened?.call();
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => RealItemDetailPage(
                itemId: entry.itemId,
                initialDay: widget.day,
                prepareImage: widget.prepareImage,
                onChanged: widget.onChanged)));
    if (mounted) setState(() => revision++);
  }

  @override
  Widget build(BuildContext context) => _PagedRows<RealItemUse>(
      key: ValueKey((dayKey(widget.day), revision)),
      card: true,
      header: const ListTile(title: Text('Использование вещей')),
      empty: const SizedBox.shrink(),
      load: (after) async => readRealItemUsesOnDay(
          await openJournal(), dayKey(widget.day), afterId: after),
      row: (entry) => ListTile(
          title: Text(entry.itemTitle ?? 'Вещь'),
          subtitle: Text(_useText(context, entry)),
          trailing: const Icon(Icons.chevron_right),
          onTap: widget.enabled ? () => open(entry) : null));
}
