import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'media_assets.dart';
import 'wallpaper_controller.dart';
import 'wallpaper_import.dart';
import 'wallpaper_store.dart';
import 'wallpaper_view.dart';

class WallpaperSettingsPage extends StatefulWidget {
  const WallpaperSettingsPage({
    required this.controller,
    this.initialScope = 'calendar',
    this.pickImage = pickLocalWallpaperImage,
    this.open = openJournal,
    super.key,
  });
  final WallpaperCoordinator controller;
  final String initialScope;
  final Future<PreparedWallpaperImage?> Function() pickImage;
  final Future<Database> Function() open;

  @override
  State<WallpaperSettingsPage> createState() => _WallpaperSettingsPageState();
}

class _WallpaperSettingsPageState extends State<WallpaperSettingsPage> {
  late String _scope;
  WallpaperConfig _config = const WallpaperConfig();
  List<MediaAssetInfo> _assets = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scope = wallpaperScopes.containsKey(widget.initialScope)
        ? widget.initialScope
        : 'calendar';
    unawaited(_reload());
  }

  Future<void> _reload() async {
    try {
      final db = await widget.open();
      final config = await readWallpaperConfig(db);
      final assets = await readMediaAssets(db, kind: 'image');
      if (!mounted) return;
      setState(() {
        _config = config;
        _assets = assets;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Не удалось прочитать обои: $error';
      });
    }
  }

  Future<void> _mutate(Future<void> Function(Database) action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final db = await widget.open();
      await action(db);
      await _reload();
      await widget.controller.refreshSettings();
    } catch (error) {
      if (mounted) setState(() => _error = 'Не удалось сохранить: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _set(Map<String, Object?> changes) {
    final scope = _scope;
    return _mutate((db) => updateWallpaperSetting(db, scope, changes));
  }

  MediaAssetInfo? _info(String id) {
    for (final asset in _assets) {
      if (asset.id == id) return asset;
    }
    return null;
  }

  String _assetLabel(MediaAssetInfo info) => info.label.trim().isEmpty
      ? 'Изображение ${info.width ?? '?'}×${info.height ?? '?'}'
      : info.label;

  String _choiceLabel(WallpaperChoice choice) {
    final info = _info(choice.assetId);
    return info == null ? 'Изображение #${choice.id}' : _assetLabel(info);
  }

  Future<WallpaperTransform?> _preview({
    required Uint8List bytes,
    required bool animated,
    WallpaperTransform transform = defaultWallpaperTransform,
  }) =>
      showDialog<WallpaperTransform>(
        context: context,
        builder: (_) => _WallpaperPlacementDialog(
          bytes: bytes,
          animated: animated,
          initial: transform,
          allowAnimation: _config.preferences.animateWallpapers &&
              !_config.preferences.motionSaving,
        ),
      );

  Future<void> _import() async {
    if (_busy) return;
    final scope = _scope;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final prepared = await widget.pickImage();
      if (prepared == null || !mounted) return;
      final placement = await _preview(
        bytes: prepared.bytes,
        animated: prepared.info.frameCount > 1,
      );
      if (placement == null || !mounted) return;
      await addImportedWallpaper(await widget.open(), scope, prepared,
          transform: placement);
      await _reload();
      await widget.controller.refreshSettings();
    } catch (error) {
      if (mounted) setState(() => _error = 'Не удалось импортировать: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reuse() async {
    if (_assets.isEmpty || _busy) return;
    final scope = _scope;
    final asset = await showDialog<MediaAssetInfo>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Выбрать сохранённое изображение'),
        children: [
          for (final item in _assets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, item),
              child: Text(_assetLabel(item)),
            ),
        ],
      ),
    );
    if (asset == null || !mounted) return;
    await _mutate((db) async {
      final bytes = await readMediaAssetBytes(db, asset.id);
      if (!mounted) return;
      final placement =
          await _preview(bytes: bytes, animated: (asset.frameCount ?? 1) > 1);
      if (placement == null || !mounted) return;
      await addExistingWallpaper(db, scope, asset.id, transform: placement);
    });
  }

  Future<void> _edit(WallpaperChoice choice) async {
    await _mutate((db) async {
      final bytes = await readMediaAssetBytes(db, choice.assetId);
      if (!mounted) return;
      final placement = await _preview(
        bytes: bytes,
        animated: (_info(choice.assetId)?.frameCount ?? 1) > 1,
        transform: choice.transform,
      );
      if (placement != null && mounted) {
        await editWallpaperChoice(db, choice, placement);
      }
    });
  }

  Future<void> _remove(WallpaperChoice choice) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить обои для этой вкладки?'),
        content: const Text(
          'Правила и назначения этих обоев будут удалены. Само сохранённое изображение останется доступно в библиотеке.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (yes == true && mounted) {
      await _mutate((db) => removeWallpaperChoice(db, choice));
    }
  }

  Future<void> _move(
      List<WallpaperChoice> choices, int index, int delta) async {
    final ids = choices.map((c) => c.id).toList();
    final scope = _scope;
    final target = index + delta;
    if (target < 0 || target >= ids.length) return;
    final id = ids.removeAt(index);
    ids.insert(target, id);
    await _mutate((db) => reorderWallpapers(db, scope, ids));
  }

  Future<void> _rule({WallpaperRule? existing}) async {
    final mode = existing?.kind ?? _config.setting(_scope).mode;
    final scope = _scope;
    final choices = _config.forScope(scope);
    if (choices.isEmpty || mode == 'manual') return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WallpaperRuleDialog(
        scope: scope,
        kind: mode,
        choices: choices,
        label: _choiceLabel,
        existing: existing,
        save: (rule) async => saveWallpaperRule(await widget.open(), rule),
      ),
    );
    if (saved == true && mounted) {
      await _reload();
      await widget.controller.refreshSettings();
    }
  }

  Future<void> _removeRule(WallpaperRule rule) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить правило смены обоев?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (yes == true && mounted) {
      await _mutate((db) => deleteWallpaperRule(db, rule));
    }
  }

  Widget _choiceField(String title, String field, int? id,
      List<WallpaperChoice> choices, String none) {
    final selected = choices.any((c) => c.id == id) ? id : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge),
        DropdownButton<int>(
          key: ValueKey('$_scope/$field/${selected ?? 0}'),
          isExpanded: true,
          value: selected,
          hint: Text(none),
          items: [
            DropdownMenuItem<int>(value: null, child: Text(none)),
            for (final choice in choices)
              DropdownMenuItem(
                  value: choice.id,
                  child: Text(_choiceLabel(choice),
                      overflow: TextOverflow.ellipsis)),
          ],
          onChanged: _busy ? null : (value) => unawaited(_set({field: value})),
        ),
      ],
    );
  }

  Widget _heading(String title) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      );

  String _ruleLabel(WallpaperRule rule) {
    final choice = _config.byId(rule.scope, rule.choice);
    final title =
        choice == null ? 'Отсутствующее изображение' : _choiceLabel(choice);
    if (rule.kind == 'time') {
      return '$title\n${_minuteLabel(rule.startMinute!)} – ${_minuteLabel(rule.endMinute!)}';
    }
    if (rule.kind == 'holiday' || rule.kind == 'season') {
      return '$title\n${rule.firstDay} – ${rule.lastDay}';
    }
    return title;
  }

  @override
  Widget build(BuildContext context) {
    final setting = _config.setting(_scope);
    final choices = _config.forScope(_scope);
    final prefs = _config.preferences;
    final rules = _config.rules
        .where((r) => r.scope == _scope && r.kind == setting.mode)
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Обои и анимации')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                Text('Вкладка', style: Theme.of(context).textTheme.labelLarge),
                DropdownButton<String>(
                  isExpanded: true,
                  value: _scope,
                  items: [
                    for (final e in wallpaperScopes.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() {
                              _scope = value;
                              _error = null;
                            });
                          }
                        },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Использовать обои этой вкладки'),
                  value: setting.enabled,
                  onChanged: _busy
                      ? null
                      : (v) => unawaited(_set({'enabled': v ? 1 : 0})),
                ),
                _heading('Изображения'),
                const Text(
                    'Добавьте собственные изображения. Ничего не меняется без выбора и включения.'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('import-wallpaper'),
                      onPressed: _busy ? null : _import,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('Импорт'),
                    ),
                    OutlinedButton(
                      onPressed: _busy || _assets.isEmpty ? null : _reuse,
                      child: const Text('Из библиотеки'),
                    ),
                  ],
                ),
                if (choices.isEmpty)
                  const Text('Для выбранной вкладки обоев пока нет.'),
                for (var index = 0; index < choices.length; index++)
                  Card(
                    child: ListTile(
                      title: Text(_choiceLabel(choices[index])),
                      subtitle: Text('Порядок: ${index + 1}'),
                      onTap: _busy ? null : () => _edit(choices[index]),
                      trailing: PopupMenuButton<String>(
                        enabled: !_busy,
                        onSelected: (action) {
                          final choice = choices[index];
                          switch (action) {
                            case 'edit':
                              unawaited(_edit(choice));
                              break;
                            case 'up':
                              unawaited(_move(choices, index, -1));
                              break;
                            case 'down':
                              unawaited(_move(choices, index, 1));
                              break;
                            case 'delete':
                              unawaited(_remove(choice));
                              break;
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                              value: 'edit',
                              child: Text('Положение и предпросмотр')),
                          PopupMenuItem(
                              value: 'up',
                              enabled: index > 0,
                              child: const Text('Выше')),
                          PopupMenuItem(
                              value: 'down',
                              enabled: index + 1 < choices.length,
                              child: const Text('Ниже')),
                          const PopupMenuItem(
                              value: 'delete',
                              child: Text('Удалить назначение')),
                        ],
                      ),
                    ),
                  ),
                _heading('Выбор и автоматическая смена'),
                _choiceField('Обычные обои', 'base_choice_id',
                    setting.baseChoice, choices, 'Без обоев'),
                DropdownButton<String>(
                  isExpanded: true,
                  value: setting.mode,
                  items: [
                    for (final e in wallpaperModes.entries)
                      DropdownMenuItem(
                          value: e.key,
                          child:
                              Text(e.value, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) {
                          if (v != null) unawaited(_set({'mode': v}));
                        },
                ),
                if (setting.mode == 'open')
                  DropdownButton<String>(
                    isExpanded: true,
                    value: setting.openOrder,
                    items: const [
                      DropdownMenuItem(
                          value: 'cycle',
                          child: Text('По порядку при запуске')),
                      DropdownMenuItem(
                          value: 'random', child: Text('Случайно при запуске')),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) {
                            if (v != null) unawaited(_set({'open_order': v}));
                          },
                  ),
                if (setting.mode != 'manual') ...[
                  const Text(
                      'Правила действуют только в выбранном режиме. Другие режимы не удаляются.'),
                  for (final rule in rules)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_ruleLabel(rule)),
                      onTap: _busy ? null : () => _rule(existing: rule),
                      trailing: IconButton(
                        tooltip: 'Удалить правило',
                        onPressed: _busy ? null : () => _removeRule(rule),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy || choices.isEmpty ? null : () => _rule(),
                    icon: const Icon(Icons.add),
                    label: const Text('Добавить правило'),
                  ),
                ],
                _choiceField(
                    'Ручное переопределение',
                    'override_choice_id',
                    setting.overrideChoice,
                    choices,
                    'Следовать выбранному режиму'),
                const Text(
                    'Ручное переопределение сохраняется до отмены. Если правило не совпадает, используются обычные обои.'),
                _heading('Движение и навигация'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Анимированные обои'),
                  value: prefs.animateWallpapers,
                  onChanged: _busy
                      ? null
                      : (v) => unawaited(_mutate((db) =>
                          updateVisualPreferences(
                              db, {'animate_wallpapers': v ? 1 : 0}))),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Переходы между вкладками'),
                  value: prefs.animateTransitions,
                  onChanged: _busy
                      ? null
                      : (v) => unawaited(_mutate((db) =>
                          updateVisualPreferences(
                              db, {'animate_transitions': v ? 1 : 0}))),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Переключать вкладки свайпом'),
                  value: prefs.swipeTabs,
                  onChanged: _busy
                      ? null
                      : (v) => unawaited(_mutate((db) =>
                          updateVisualPreferences(
                              db, {'swipe_tabs': v ? 1 : 0}))),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Экономить ресурсы'),
                  subtitle: const Text(
                      'Отключить тяжёлые анимации и переходы; не отменяет ваши настройки.'),
                  value: prefs.motionSaving,
                  onChanged: _busy
                      ? null
                      : (v) => unawaited(_mutate((db) =>
                          updateVisualPreferences(
                              db, {'motion_saving': v ? 1 : 0}))),
                ),
              ],
            ),
    );
  }
}

class _WallpaperPlacementDialog extends StatefulWidget {
  const _WallpaperPlacementDialog({
    required this.bytes,
    required this.animated,
    required this.initial,
    required this.allowAnimation,
  });
  final Uint8List bytes;
  final bool animated;
  final bool allowAnimation;
  final WallpaperTransform initial;

  @override
  State<_WallpaperPlacementDialog> createState() =>
      _WallpaperPlacementDialogState();
}

class _WallpaperPlacementDialogState extends State<_WallpaperPlacementDialog> {
  late String _fit;
  late double _x, _y, _zoom;
  late bool _animate;
  @override
  void initState() {
    super.initState();
    final t = widget.initial;
    _fit = t.fit;
    _x = t.x;
    _y = t.y;
    _zoom = t.zoom;
    _animate = t.animate;
  }

  WallpaperTransform get _transform =>
      (fit: _fit, x: _x, y: _y, zoom: _zoom, animate: _animate);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Предпросмотр'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: SizedBox(
                  width: 140,
                  height: 245,
                  child: WallpaperImageView(
                    bytes: widget.bytes,
                    transform: _transform,
                    animated: widget.animated,
                    allowAnimation: widget.allowAnimation &&
                        !MediaQuery.disableAnimationsOf(context),
                  ),
                ),
              ),
              DropdownButton<String>(
                value: _fit,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 'cover', child: Text('Заполнить')),
                  DropdownMenuItem(
                      value: 'contain', child: Text('Вместить целиком')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _fit = v);
                },
              ),
              const Text('Масштаб'),
              Slider(
                  min: 1,
                  max: 3,
                  value: _zoom,
                  onChanged: (v) => setState(() => _zoom = v)),
              const Text('Положение по горизонтали'),
              Slider(
                  min: -1,
                  max: 1,
                  value: _x,
                  onChanged: (v) => setState(() => _x = v)),
              const Text('Положение по вертикали'),
              Slider(
                  min: -1,
                  max: 1,
                  value: _y,
                  onChanged: (v) => setState(() => _y = v)),
              if (widget.animated)
                SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Анимировать'),
                    value: _animate,
                    onChanged: (v) => setState(() => _animate = v)),
              TextButton(
                  onPressed: () => setState(() {
                        _fit = 'cover';
                        _zoom = 1;
                        _x = 0;
                        _y = 0;
                      }),
                  child: const Text('Сбросить положение')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(context, _transform),
              child: const Text('Сохранить положение')),
        ],
      );
}

String _minuteLabel(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

class _WallpaperRuleDialog extends StatefulWidget {
  const _WallpaperRuleDialog({
    required this.scope,
    required this.kind,
    required this.choices,
    required this.label,
    required this.existing,
    required this.save,
  });
  final String scope;
  final String kind;
  final List<WallpaperChoice> choices;
  final String Function(WallpaperChoice) label;
  final WallpaperRule? existing;
  final Future<void> Function(WallpaperRule) save;
  @override
  State<_WallpaperRuleDialog> createState() => _WallpaperRuleDialogState();
}

class _WallpaperRuleDialogState extends State<_WallpaperRuleDialog> {
  int? _choice;
  int? _start, _end;
  String? _first, _last;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    final r = widget.existing;
    _choice = r?.choice;
    _start = r?.startMinute;
    _end = r?.endMinute;
    _first = r?.firstDay;
    _last = r?.lastDay;
  }

  Future<void> _pickTime(bool start) async {
    final value = start ? _start : _end;
    final selected = await showTimePicker(
      context: context,
      initialTime: value == null
          ? TimeOfDay.now()
          : TimeOfDay(hour: value ~/ 60, minute: value % 60),
    );
    if (selected == null || !mounted) return;
    final minute = selected.hour * 60 + selected.minute;
    setState(() {
      if (start) {
        _start = minute;
      } else {
        _end = minute;
      }
    });
  }

  Future<void> _pickDate(bool first) async {
    final value = first ? _first : _last;
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      initialDate: value == null ? DateTime.now() : DateTime.parse(value),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (first) {
        _first = wallpaperDay(selected);
      } else {
        _last = wallpaperDay(selected);
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final choice = _choice;
    if (choice == null ||
        (widget.kind == 'time' &&
            (_start == null || _end == null || _start == _end)) ||
        ((widget.kind == 'holiday' || widget.kind == 'season') &&
            (_first == null ||
                _last == null ||
                _first!.compareTo(_last!) > 0))) {
      setState(() => _error = 'Выберите изображение и корректный интервал.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(WallpaperRule(
        id: widget.existing?.id,
        scope: widget.scope,
        choice: choice,
        kind: widget.kind,
        startMinute: _start,
        endMinute: _end,
        firstDay: _first,
        lastDay: _last,
      ));
      if (mounted) {
        setState(() => _saving = false);
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Проверьте правило: $error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: Text(
              widget.existing == null ? 'Новое правило' : 'Изменить правило'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButton<int>(
                  isExpanded: true,
                  hint: const Text('Изображение'),
                  value: _choice,
                  items: [
                    for (final choice in widget.choices)
                      DropdownMenuItem(
                          value: choice.id,
                          child: Text(widget.label(choice),
                              overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged:
                      _saving ? null : (v) => setState(() => _choice = v),
                ),
                if (widget.kind == 'time') ...[
                  TextButton(
                      onPressed: _saving ? null : () => _pickTime(true),
                      child: Text(
                          'Начало: ${_start == null ? "выбрать" : _minuteLabel(_start!)}')),
                  TextButton(
                      onPressed: _saving ? null : () => _pickTime(false),
                      child: Text(
                          'Конец: ${_end == null ? "выбрать" : _minuteLabel(_end!)}')),
                  const Text(
                      'Конец раньше начала означает интервал через полночь.'),
                ],
                if (widget.kind == 'holiday' || widget.kind == 'season') ...[
                  TextButton(
                      onPressed: _saving ? null : () => _pickDate(true),
                      child: Text('С: ${_first ?? "выбрать дату"}')),
                  TextButton(
                      onPressed: _saving ? null : () => _pickDate(false),
                      child: Text('По: ${_last ?? "выбрать дату"}')),
                  const Text(
                      'Обе даты включительно. Укажите даты самостоятельно.'),
                ],
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context, false),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Сохранить')),
          ],
        ),
      );
}
