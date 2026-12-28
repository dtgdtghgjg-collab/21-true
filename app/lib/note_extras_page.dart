import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'app_audio.dart';
import 'journal.dart';
import 'media_assets.dart';
import 'note_extras_store.dart';
import 'wallpaper_import.dart';
import 'wallpaper_view.dart';

/// Open only for an explicitly selected date. Body editing remains on the
/// calendar's existing autosaving editor; this page never calls saveNote.
class NoteExtrasPage extends StatefulWidget {
  const NoteExtrasPage({
    required this.day,
    this.onChanged,
    this.open = openJournal,
    this.pickImage = pickLocalWallpaperImage,
    this.pickAudio = pickLocalUserAudio,
    super.key,
  });
  final DateTime day;
  final VoidCallback? onChanged;
  final Future<Database> Function() open;
  final Future<PreparedWallpaperImage?> Function() pickImage;
  final Future<PreparedUserAudio?> Function() pickAudio;

  @override
  State<NoteExtrasPage> createState() => _NoteExtrasPageState();
}

class _NoteExtrasPageState extends State<NoteExtrasPage> {
  late final String _day = dayKey(widget.day);
  NoteExtrasSnapshot _snapshot = const NoteExtrasSnapshot();
  bool _loading = true;
  bool _loaded = false;
  bool _busy = false;
  bool _requestedPreview = false;
  String? _message;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    try {
      final result = await readNoteExtras(await widget.open(), _day);
      if (!mounted) return;
      setState(() {
        _snapshot = result;
        _loading = false;
        _loaded = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loaded = false;
        _failed = true;
        _message = 'Не удалось прочитать вложения: $error';
      });
    }
  }

  Future<void> _stopAudio() async {
    if (!_requestedPreview) return;
    _requestedPreview = false;
    await AudioCoordinator.instance.stopPreview();
  }

  void _startBusy() {
    setState(() {
      _busy = true;
      _message = null;
      _failed = false;
    });
  }

  Future<void> _run(
    Future<bool?> Function(Database db) action,
  ) async {
    if (_busy || !_loaded) return;
    _startBusy();
    try {
      await _stopAudio();
      final db = await widget.open();
      if (!mounted) return;
      final changed = await action(db);
      if (!mounted || changed == null) return;
      if (changed) {
        setState(() => _message = 'Изменения сохранены.');
        await _reload();
        if (mounted) widget.onChanged?.call();
      } else {
        setState(() => _message = 'Изменений нет.');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = 'Не удалось выполнить действие: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importImage() => _run((db) async {
        final prepared = await widget.pickImage();
        if (prepared == null || !mounted) return null;
        return importNoteMedia(
          db,
          _day,
          prepared.bytes,
          mime: prepared.mime,
          durationMs: prepared.info.durationMs,
          label: prepared.label,
        );
      });

  Future<void> _importAudio() => _run((db) async {
        final prepared = await widget.pickAudio();
        if (prepared == null || !mounted) return null;
        return importNoteMedia(
          db,
          _day,
          prepared.bytes,
          mime: prepared.mime,
          durationMs: prepared.durationMs,
          label: prepared.label,
        );
      });

  String _assetLabel(MediaAssetInfo asset) => asset.label.trim().isEmpty
      ? (asset.kind == 'image' ? 'Изображение' : 'Звук')
      : asset.label;

  String _assetInfo(MediaAssetInfo asset) {
    final size = (asset.byteLength / 1024).toStringAsFixed(1);
    if (asset.kind == 'image') {
      return '${asset.width ?? '?'}×${asset.height ?? '?'} · $size КиБ';
    }
    final duration = asset.durationMs == null
        ? ''
        : ' · ${(asset.durationMs! / 1000).toStringAsFixed(1)} с';
    return '$size КиБ$duration';
  }

  Future<void> _reuse() => _run((db) async {
        final attached = _snapshot.attachments.map((a) => a.asset.id).toSet();
        final choices = (await readMediaAssets(db))
            .where((a) =>
                (a.kind == 'image' || a.kind == 'audio') &&
                !attached.contains(a.id))
            .toList(growable: false);
        if (!mounted) return null;
        final selected = await showDialog<MediaAssetInfo>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Выбрать сохранённый файл'),
            content: SizedBox(
              width: double.maxFinite,
              height: 280,
              child: choices.isEmpty
                  ? const Center(child: Text('Других сохранённых файлов нет.'))
                  : ListView.builder(
                      itemCount: choices.length,
                      itemBuilder: (_, index) {
                        final asset = choices[index];
                        return ListTile(
                          leading: Icon(asset.kind == 'image'
                              ? Icons.image
                              : Icons.audiotrack),
                          title: Text(_assetLabel(asset)),
                          subtitle: Text(_assetInfo(asset)),
                          onTap: () => Navigator.pop(context, asset),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Отмена')),
            ],
          ),
        );
        if (selected == null || !mounted) return null;
        return attachExistingNoteMedia(db, _day, selected.id);
      });

  Future<bool> _confirm(String title, String detail) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(detail),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Отмена')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Удалить')),
            ],
          ),
        ) ==
        true;
  }

  Future<void> _removeAttachment(NoteAttachment attachment) => _run((db) async {
        if (!await _confirm('Убрать вложение?',
                'Связь с этой датой будет удалена. Файл останется в библиотеке и других местах.') ||
            !mounted) {
          return null;
        }
        return removeNoteAttachment(db, _day, attachment.asset.id);
      });

  Future<void> _addLabel() => _run((db) async {
        final choice = await showDialog<({String kind, String label})>(
          context: context,
          builder: (_) => const _NoteLabelDialog(),
        );
        if (choice == null || !mounted) return null;
        return addNoteLabel(db, _day, choice.kind, choice.label);
      });

  Future<void> _removeLabel(NoteLabel label) => _run((db) async {
        if (!await _confirm(
                'Убрать ${label.kind == 'tag' ? 'тег' : 'категорию'}?',
                label.label) ||
            !mounted) {
          return null;
        }
        return removeNoteLabel(db, _day, label.kind, label.canonicalLabel);
      });

  Future<void> _previewImage(MediaAssetInfo asset) async {
    if (_busy || !_loaded) return;
    _startBusy();
    try {
      await _stopAudio();
      final bytes = await readMediaAssetBytes(await widget.open(), asset.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_assetLabel(asset)),
          content: SizedBox(
            width: 280,
            height: 280,
            child: WallpaperImageView(
              bytes: bytes,
              transform: (
                fit: 'contain',
                x: 0.0,
                y: 0.0,
                zoom: 1.0,
                animate: false,
              ),
              animated: (asset.frameCount ?? 1) > 1,
              allowAnimation: false,
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Закрыть')),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = 'Не удалось открыть изображение: $error';
          _failed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _previewAudio(MediaAssetInfo asset) async {
    if (_busy || !_loaded || !nativeAudioSupported) return;
    _startBusy();
    try {
      await _stopAudio();
      _requestedPreview = true;
      await AudioCoordinator.instance.previewAsset(asset.id);
      if (mounted) {
        final status = AudioCoordinator.instance.lastStatus;
        if (status != null) {
          setState(() => _message = status);
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = 'Не удалось открыть звук: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopPressed() async {
    if (_busy) return;
    _startBusy();
    try {
      await _stopAudio();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    if (_requestedPreview) {
      _requestedPreview = false;
      unawaited(AudioCoordinator.instance.stopPreview());
    }
    super.dispose();
  }

  Widget _heading(String title) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy,
        child: Scaffold(
          appBar: AppBar(title: const Text('Вложения и теги')),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : !_loaded
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_message ?? 'Не удалось прочитать заметку.'),
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  _loading = true;
                                  _message = null;
                                });
                                unawaited(_reload());
                              },
                              child: const Text('Повторить'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(
                          MaterialLocalizations.of(context)
                              .formatFullDate(widget.day),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (_busy &&
                            (ModalRoute.of(context)?.isCurrent ?? true))
                          const LinearProgressIndicator(),
                        if (_message != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _message!,
                              style: _failed
                                  ? TextStyle(
                                      color:
                                          Theme.of(context).colorScheme.error)
                                  : null,
                            ),
                          ),
                        if (!_snapshot.noteExists)
                          const Text(
                            'Заметки пока нет. Она появится только после явного добавления.',
                          )
                        else if ((_snapshot.body ?? '').trim().isNotEmpty)
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text('Текст заметки'),
                            childrenPadding: const EdgeInsets.only(bottom: 12),
                            expandedCrossAxisAlignment:
                                CrossAxisAlignment.stretch,
                            children: [SelectableText(_snapshot.body!)],
                          )
                        else
                          const Text('Текст заметки пуст.'),
                        _heading('Вложения'),
                        const Text(
                            'Выберите свои локальные изображения или звуки. Предпросмотр запускается только по нажатию.'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: const ValueKey('note-add-image'),
                              onPressed: _busy ? null : _importImage,
                              icon: const Icon(
                                  Icons.add_photo_alternate_outlined),
                              label: const Text('Изображение'),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('note-add-audio'),
                              onPressed: _busy ? null : _importAudio,
                              icon: const Icon(Icons.audio_file_outlined),
                              label: const Text('Звук'),
                            ),
                            OutlinedButton(
                              key: const ValueKey('note-reuse-media'),
                              onPressed: _busy ? null : _reuse,
                              child: const Text('Из библиотеки'),
                            ),
                          ],
                        ),
                        if (_requestedPreview)
                          TextButton(
                            onPressed: _busy ? null : _stopPressed,
                            child: const Text('Стоп'),
                          ),
                        if (_snapshot.attachments.isEmpty)
                          const Text('Нет вложений.'),
                        for (final item in _snapshot.attachments)
                          Card(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ListTile(
                                  leading: Icon(item.asset.kind == 'image'
                                      ? Icons.image
                                      : Icons.audiotrack),
                                  title: Text(_assetLabel(item.asset)),
                                  subtitle: Text(_assetInfo(item.asset)),
                                  trailing: IconButton(
                                    tooltip: 'Убрать вложение',
                                    onPressed: _busy
                                        ? null
                                        : () => _removeAttachment(item),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  child: item.asset.kind == 'image'
                                      ? OutlinedButton(
                                          onPressed: _busy
                                              ? null
                                              : () => _previewImage(item.asset),
                                          child: const Text('Просмотреть'),
                                        )
                                      : OutlinedButton(
                                          onPressed: _busy ||
                                                  !nativeAudioSupported
                                              ? null
                                              : () => _previewAudio(item.asset),
                                          child: Text(nativeAudioSupported
                                              ? 'Прослушать'
                                              : 'Прослушивание на iPhone'),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        _heading('Теги и категории'),
                        OutlinedButton.icon(
                          key: const ValueKey('note-add-label'),
                          onPressed: _busy ? null : _addLabel,
                          icon: const Icon(Icons.add),
                          label: const Text('Добавить тег или категорию'),
                        ),
                        if (_snapshot.labels.isEmpty)
                          const Text('Нет тегов или категорий.'),
                        for (final label in _snapshot.labels)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(label.kind == 'tag'
                                ? Icons.label_outline
                                : Icons.folder_outlined),
                            title: Text(label.label),
                            subtitle:
                                Text(noteLabelKinds[label.kind] ?? label.kind),
                            trailing: IconButton(
                              tooltip: 'Убрать метку',
                              onPressed:
                                  _busy ? null : () => _removeLabel(label),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                      ],
                    ),
        ),
      );
}

class _NoteLabelDialog extends StatefulWidget {
  const _NoteLabelDialog();
  @override
  State<_NoteLabelDialog> createState() => _NoteLabelDialogState();
}

class _NoteLabelDialogState extends State<_NoteLabelDialog> {
  final _editor = TextEditingController();
  String _kind = 'tag';
  String? _error;

  void _submit() {
    if (normalizeNoteLabel(_editor.text).isEmpty) {
      setState(() => _error = 'Введите название.');
      return;
    }
    Navigator.pop(context, (kind: _kind, label: _editor.text));
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Новая метка'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButton<String>(
                value: _kind,
                isExpanded: true,
                items: [
                  for (final item in noteLabelKinds.entries)
                    DropdownMenuItem(value: item.key, child: Text(item.value)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _kind = value);
                },
              ),
              TextField(
                key: const ValueKey('note-label-text'),
                controller: _editor,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration:
                    InputDecoration(labelText: 'Название', errorText: _error),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(onPressed: _submit, child: const Text('Добавить')),
        ],
      );
}
