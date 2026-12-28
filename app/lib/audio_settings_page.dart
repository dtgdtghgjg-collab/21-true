import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'app_audio.dart';
import 'audio_notifications.dart';
import 'journal.dart';
import 'media_assets.dart';
import 'reminders.dart';

class SoundSettingsPage extends StatefulWidget {
  const SoundSettingsPage({super.key});
  @override
  State<SoundSettingsPage> createState() => _SoundSettingsPageState();
}

class _SoundSettingsPageState extends State<SoundSettingsPage> {
  SoundConfig? _config;
  List<MediaAssetInfo> _assets = [];
  int? _editPack;
  int _loadGeneration = 0;
  bool _busy = false;
  String? _error;
  SoundPreferences get _prefs =>
      _config?.preferences ?? const SoundPreferences();

  // Only deliberate user actions on the current settings page may cue.
  void _cue(SoundEvent event) {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      unawaited(AudioCoordinator.instance.playEvent(event));
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  @override
  void dispose() {
    unawaited(AudioCoordinator.instance.stopPreview());
    super.dispose();
  }

  Future<void> _reload() async {
    final generation = ++_loadGeneration;
    final requested = _editPack;
    try {
      final db = await openJournal();
      final first = await readSoundConfig(db);
      var id = requested ?? first.preferences.activePackId;
      if (!first.packs.any((p) => p.id == id)) {
        id = first.packs.firstOrNull?.id;
      }
      final config = await readSoundConfig(db, editPackId: id);
      final assets = await readMediaAssets(db, kind: 'audio');
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() {
        _config = config;
        _assets = assets;
        _editPack = id;
      });
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = 'Не удалось загрузить звуковые настройки.');
      }
    }
  }

  Future<void> _change(Future<void> Function(DatabaseExecutor) action,
      {bool tapOnSuccess = true}) async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final db = await openJournal();
      await db.transaction((tx) async {
        await action(tx);
        final prepared = await resolveNotificationSound(tx);
        if (prepared.warning != null) {
          throw FormatException(prepared.warning!);
        }
      });
      await AudioCoordinator.instance.refreshSettings();
      final report = await syncReminderRules();
      await _reload();
      if (mounted &&
          nativeAudioSupported &&
          (!report.applied || report.warning != null)) {
        setState(() => _error = report.applied
            ? report.warning
            : 'Настройки сохранены, но системную очередь не удалось обновить. Прежний звук может ещё действовать. ${report.warning ?? ''}');
        if (!report.applied) {
          _cue(SoundEvent.error);
        }
      } else if (mounted && _error == null && tapOnSuccess) {
        _cue(SoundEvent.tap);
      }
    } on FormatException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
        _cue(SoundEvent.error);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Не удалось сохранить звуковые настройки.');
        _cue(SoundEvent.error);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _preferences(
          {int? pack,
          bool noPack = false,
          bool? music,
          bool? effects,
          bool? notification,
          int? musicVolume,
          int? effectsVolume,
          int? adaptiveCap,
          bool noCap = false}) =>
      _change(
          (tx) => saveSoundPreferences(
              tx,
              SoundPreferences(
                  activePackId: noPack ? null : pack ?? _prefs.activePackId,
                  musicEnabled: music ?? _prefs.musicEnabled,
                  effectsEnabled: effects ?? _prefs.effectsEnabled,
                  notificationSoundEnabled:
                      notification ?? _prefs.notificationSoundEnabled,
                  musicVolume: musicVolume ?? _prefs.musicVolume,
                  effectsVolume: effectsVolume ?? _prefs.effectsVolume,
                  adaptiveCap:
                      noCap ? null : adaptiveCap ?? _prefs.adaptiveCap)),
          // Volume adjustments should never self-trigger a sound preview.
          tapOnSuccess: musicVolume == null &&
              effectsVolume == null &&
              adaptiveCap == null &&
              !noCap);

  Future<String?> _name(String title, {String initial = ''}) async {
    final field = TextEditingController(text: initial);
    final route = DialogRoute<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(title),
                content: TextField(
                    controller: field,
                    maxLength: 100,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Название')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, field.text),
                      child: const Text('Сохранить'))
                ]));
    final value = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    field.dispose();
    return value;
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
          context: context,
          builder: (ctx) =>
              AlertDialog(title: Text(title), content: Text(message), actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Отмена')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Удалить'))
              ])) ??
      false;

  Future<void> _newPack({int? copyFrom}) async {
    final name = await _name(copyFrom == null ? 'Новый набор' : 'Копия набора');
    if (name == null || !mounted) {
      return;
    }
    await _change((tx) async {
      _editPack = await createSoundPack(tx, name, copyFrom: copyFrom);
    });
  }

  Future<void> _import() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final asset = await importUserAudio();
      if (asset != null) {
        await _reload();
        if (mounted && _error == null) {
          _cue(SoundEvent.tap);
        }
      }
    } on FormatException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
        _cue(SoundEvent.error);
      }
    } catch (_) {
      if (mounted) {
        setState(
            () => _error = 'Не удалось открыть выбранный локальный аудиофайл.');
        _cue(SoundEvent.error);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _editRule(String slot) async {
    final pack = _editPack;
    if (pack == null) {
      return;
    }
    final old = _config?.rules[slot] ?? SoundRule(packId: pack, slot: slot);
    var assetId = old.assetId;
    var enabled = old.enabled, loop = old.loop;
    var volume = old.volume.toDouble();
    String? message;
    final start =
            TextEditingController(text: (old.trimStartMs / 1000).toString()),
        end = TextEditingController(
            text: old.trimEndMs == null
                ? ''
                : (old.trimEndMs! / 1000).toString());
    final assets = _assets
        .where((a) => slot != 'notification' || a.mime == 'audio/wav')
        .toList();
    MediaAssetInfo? selected() =>
        assets.where((a) => a.id == assetId).firstOrNull;
    SoundRule? draft() {
      final asset = selected();
      final begin = double.tryParse(start.text.replaceAll(',', '.'));
      final finish = end.text.trim().isEmpty
          ? null
          : double.tryParse(end.text.replaceAll(',', '.'));
      if (assetId == null) {
        return SoundRule(packId: pack, slot: slot, volume: volume.round());
      }
      if (asset == null ||
          begin == null ||
          !begin.isFinite ||
          begin < 0 ||
          (end.text.trim().isNotEmpty &&
              (finish == null || !finish.isFinite)) ||
          begin >= asset.durationMs! / 1000 ||
          (finish != null &&
              (finish <= begin || finish > asset.durationMs! / 1000))) {
        return null;
      }
      final startMs = (begin * 1000).round(),
          endMs = finish == null ? null : (finish * 1000).round();
      if (endMs != null && endMs <= startMs) {
        return null;
      }
      if (slot == 'notification' &&
          (endMs ?? asset.durationMs!) - startMs >= 30000) {
        return null;
      }
      return SoundRule(
          packId: pack,
          slot: slot,
          assetId: assetId,
          enabled: enabled,
          volume: volume.round(),
          loop: loop && old.music,
          trimStartMs: startMs,
          trimEndMs: endMs);
    }

    final route = DialogRoute<SoundRule>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, local) => AlertDialog(
                    title: Text(soundSlotLabels[slot]!),
                    content: SingleChildScrollView(
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          if (slot == 'notification')
                            const Text(
                                'Выбери WAV PCM 16 бит, фрагмент короче 30 секунд. Без файла используется системный звук; выключение — в настройке выше.'),
                          DropdownButton<String>(
                              isExpanded: true,
                              value: selected()?.id,
                              hint: const Text('Выбрать локальный файл'),
                              items: [
                                for (final a in assets)
                                  DropdownMenuItem(
                                      value: a.id,
                                      child: Text(
                                          a.label.isEmpty ? a.mime : a.label,
                                          overflow: TextOverflow.ellipsis))
                              ],
                              onChanged: (v) => local(() {
                                    assetId = v;
                                    enabled = true;
                                    start.text = '0';
                                    end.clear();
                                    message = null;
                                  })),
                          if (assetId != null)
                            TextButton(
                                onPressed: () => local(() {
                                      assetId = null;
                                      enabled = false;
                                      start.text = '0';
                                      end.clear();
                                      message = null;
                                    }),
                                child: const Text('Убрать файл')),
                          if (selected() != null)
                            Text(
                                'Длительность: ${(selected()!.durationMs! / 1000).toStringAsFixed(2)} с'),
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Включён'),
                              value: enabled,
                              onChanged: assetId == null
                                  ? null
                                  : (v) => local(() => enabled = v)),
                          Text('Громкость: ${volume.round()}%'),
                          Slider(
                              value: volume,
                              max: 100,
                              divisions: 100,
                              onChanged: (v) => local(() => volume = v)),
                          if (old.music)
                            SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Зациклить'),
                                value: loop,
                                onChanged: (v) => local(() => loop = v)),
                          TextField(
                              controller: start,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Начало, секунды')),
                          TextField(
                              controller: end,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText:
                                      'Конец, секунды (пусто — до конца)')),
                          if (message != null)
                            Text(message!,
                                style: TextStyle(
                                    color: Theme.of(ctx).colorScheme.error)),
                          Wrap(children: [
                            TextButton(
                                onPressed: assetId == null
                                    ? null
                                    : () async {
                                        final r = draft();
                                        if (r == null) {
                                          local(() => message =
                                              'Проверь границы фрагмента.');
                                          return;
                                        }
                                        if (!nativeAudioSupported) {
                                          local(() => message =
                                              'Прослушивание проверяется на iPhone.');
                                          return;
                                        }
                                        await AudioCoordinator.instance
                                            .preview(r);
                                        if (ctx.mounted) {
                                          local(() => message = AudioCoordinator
                                              .instance.lastStatus);
                                        }
                                      },
                                child: const Text('Прослушать')),
                            TextButton(
                                onPressed: () => unawaited(
                                    AudioCoordinator.instance.stopPreview()),
                                child: const Text('Стоп')),
                          ])
                        ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Отмена')),
                      FilledButton(
                          onPressed: () {
                            final r = draft();
                            if (r == null) {
                              local(() => message =
                                  'Проверь файл и границы фрагмента (уведомление < 30 с).');
                              return;
                            }
                            Navigator.pop(ctx, r);
                          },
                          child: const Text('Сохранить'))
                    ])));
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    start.dispose();
    end.dispose();
    await AudioCoordinator.instance.stopPreview();
    if (result != null && mounted) {
      await _change((tx) => saveSoundRule(tx, result));
    }
  }

  Widget _volume(String name, int value, Future<void> Function(int) save) =>
      ListTile(
          title: Text('$name: $value%'),
          subtitle: Slider(
              value: value.toDouble(),
              min: 0,
              max: 100,
              divisions: 10,
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                        // Display drag without writing until release.
                        _draftVolumes[name] = v.round();
                      }),
              onChangeEnd: _busy
                  ? null
                  : (v) {
                      _draftVolumes.remove(name);
                      unawaited(save(v.round()));
                    }));
  final Map<String, int> _draftVolumes = {};

  Widget _slot(String slot) {
    final r = _config?.rules[slot];
    final asset = _assets.where((a) => a.id == r?.assetId).firstOrNull;
    return ListTile(
        title: Text(soundSlotLabels[slot]!),
        subtitle: Text(asset == null
            ? (slot == 'notification' ? 'Системный звук' : 'Без звука')
            : '${asset.label.isEmpty ? asset.mime : asset.label} · ${r!.enabled ? 'включён' : 'выключен'} · ${r.volume}%'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _busy || _editPack == null ? null : () => _editRule(slot));
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final active =
        config?.packs.where((p) => p.id == _prefs.activePackId).firstOrNull;
    final editing = config?.packs.where((p) => p.id == _editPack).firstOrNull;
    final body = config == null
        ? Center(
            child: _error == null
                ? const CircularProgressIndicator()
                : Text(_error!))
        : ListView(padding: const EdgeInsets.all(14), children: [
            const Text(
                'Только свои локальные файлы. Музыка и эффекты по умолчанию выключены. Максимум 8 МиБ на файл, 32 МиБ общей медиатеки.'),
            if (!nativeAudioSupported)
              const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                      'На этом устройстве настройки сохраняются; воспроизведение и доставка уведомлений проверяются на iPhone.')),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (nativeAudioSupported && _error != null)
              TextButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          final report = await syncReminderRules();
                          if (mounted) {
                            setState(() {
                              _busy = false;
                              _error = report.warning;
                            });
                          }
                        },
                  child: const Text('Повторить обновление уведомлений')),
            Text('Активный набор: ${active?.name ?? 'не выбран'}',
                style: Theme.of(context).textTheme.titleMedium),
            SwitchListTile(
                title: const Text('Фоновая музыка'),
                value: _prefs.musicEnabled,
                onChanged: _busy ? null : (v) => _preferences(music: v)),
            _volume('Музыка', _draftVolumes['Музыка'] ?? _prefs.musicVolume,
                (v) => _preferences(musicVolume: v)),
            SwitchListTile(
                title: const Text('Звуковые эффекты'),
                value: _prefs.effectsEnabled,
                onChanged: _busy ? null : (v) => _preferences(effects: v)),
            _volume('Эффекты', _draftVolumes['Эффекты'] ?? _prefs.effectsVolume,
                (v) => _preferences(effectsVolume: v)),
            SwitchListTile(
                title: const Text('Звук системных уведомлений'),
                value: _prefs.notificationSoundEnabled,
                subtitle: const Text(
                    'Разрешения и громкость уведомлений контролирует iOS.'),
                onChanged: _busy ? null : (v) => _preferences(notification: v)),
            SwitchListTile(
                title: const Text('Ограничивать громкость приложения'),
                subtitle: const Text(
                    'Учитывает доступную системную громкость, не меняет её. Не отменяет бесшумный режим.'),
                value: _prefs.adaptiveCap != null,
                onChanged: _busy
                    ? null
                    : (v) =>
                        _preferences(adaptiveCap: v ? 30 : null, noCap: !v)),
            if (_prefs.adaptiveCap != null)
              _volume(
                  'Ограничение',
                  _draftVolumes['Ограничение'] ?? _prefs.adaptiveCap!,
                  (v) => _preferences(adaptiveCap: v)),
            if (AudioCoordinator.instance.needsUserResume)
              TextButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          await AudioCoordinator.instance.resumeByUser();
                          if (mounted) {
                            setState(() {});
                          }
                        },
                  child: const Text('Возобновить звук')),
            const Divider(),
            Text('Наборы звуков',
                style: Theme.of(context).textTheme.titleLarge),
            DropdownButton<int>(
                isExpanded: true,
                value: editing?.id,
                hint: const Text('Выбрать набор для правки'),
                items: [
                  for (final p in config.packs)
                    DropdownMenuItem(value: p.id, child: Text(p.name))
                ],
                onChanged: _busy
                    ? null
                    : (id) {
                        setState(() => _editPack = id);
                        unawaited(_reload());
                      }),
            Wrap(spacing: 6, children: [
              OutlinedButton(
                  onPressed: _busy ? null : () => _newPack(),
                  child: const Text('Создать')),
              if (editing != null) ...[
                OutlinedButton(
                    onPressed:
                        _busy ? null : () => _newPack(copyFrom: editing.id),
                    child: const Text('Копировать')),
                OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final name = await _name('Переименовать',
                                initial: editing.name);
                            if (name != null && mounted) {
                              await _change((tx) =>
                                  renameSoundPack(tx, editing.id, name));
                            }
                          },
                    child: const Text('Переименовать')),
                FilledButton(
                    onPressed: _busy || active?.id == editing.id
                        ? null
                        : () => _preferences(pack: editing.id),
                    child: const Text('Применить')),
                TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            if (await _confirm('Удалить набор?',
                                    'Файлы останутся в медиатеке.') &&
                                mounted) {
                              await _change(
                                  (tx) => deleteSoundPack(tx, editing.id));
                            }
                          },
                    child: const Text('Удалить набор')),
              ],
              if (active != null)
                TextButton(
                    onPressed: _busy ? null : () => _preferences(noPack: true),
                    child: const Text('Снять активный набор')),
            ]),
            const Divider(),
            Text('Медиатека', style: Theme.of(context).textTheme.titleLarge),
            FilledButton.icon(
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.audio_file),
                label: const Text('Добавить локальный WAV / MP3 / M4A')),
            for (final asset in _assets)
              ListTile(
                  title: Text(asset.label.isEmpty ? asset.mime : asset.label),
                  subtitle: Text(
                      '${(asset.byteLength / 1024).round()} КиБ · ${(asset.durationMs! / 1000).toStringAsFixed(1)} с'),
                  trailing: IconButton(
                      tooltip: 'Удалить файл',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _busy
                          ? null
                          : () async {
                              if (await _confirm('Удалить файл?',
                                      'Сначала убери его из всех наборов, где он используется.') &&
                                  mounted) {
                                await _change((tx) async {
                                  await deleteMediaAssetIn(tx, asset.id);
                                });
                              }
                            })),
            if (editing != null) ...[
              const Divider(),
              Text('Музыка и вход по вкладкам',
                  style: Theme.of(context).textTheme.titleLarge),
              for (final tab in mainMediaTabs) ...[
                _slot('tab/$tab/music'),
                _slot('tab/$tab/enter')
              ],
              const Divider(),
              Text('События', style: Theme.of(context).textTheme.titleLarge),
              for (final slot in soundEventSlots) _slot(slot),
            ]
          ]);
    return Scaffold(
        appBar: AppBar(title: const Text('Звуки и музыка')), body: body);
  }
}
