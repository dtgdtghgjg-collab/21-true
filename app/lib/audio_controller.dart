import 'dart:async';

import 'audio_settings.dart';

typedef ReadSoundConfig = Future<SoundConfig> Function();
typedef LocalAudioPath = Future<String> Function(String assetId);

// A transient listen operation only; this key is never a stored sound slot.
const _attachmentPreviewSlot = 'attachment_preview';

abstract class SoundPlayer {
  Future<void> load(String path);
  Future<void> configure(
      {required int startMs, int? endMs, required bool loop});
  Future<void> setVolume(double gain);
  Future<void> play();
  Future<void> stop();
  Future<void> dispose();
}

abstract class AudioBackend {
  bool get supported;
  Stream<bool> get interruptions;
  Stream<double> get systemVolumes;
  Future<double?> readSystemVolume();
  Future<void> prepare();
  SoundPlayer createPlayer();
  Future<void> dispose();
}

/// One tab player plus at most one intentional effect. All commands are
/// serialized, but the control queue never awaits playback/loop completion.
class AudioController {
  AudioController(this.backend, this.readConfig, this.localPath);
  final AudioBackend backend;
  final ReadSoundConfig readConfig;
  final LocalAudioPath localPath;
  SoundPlayer? _music, _fx;
  StreamSubscription<bool>? _interruptions;
  StreamSubscription<double>? _systemVolumes;
  Future<void>? _tail;
  SoundConfig? _config;
  String? _tab;
  SoundRule? _currentMusic, _currentFx;
  bool _ready = false, _foreground = false, _blocked = false, _preview = false;
  bool _closing = false;
  int _fxEpoch = 0, _musicEpoch = 0;
  double? _systemVolume;
  String? lastStatus;
  bool get needsUserResume => _blocked;
  bool get systemVolumeKnown => _systemVolume != null;
  bool get supported => backend.supported;

  Future<void> _enqueue(Future<void> Function() action) {
    if (!supported || _closing) {
      return Future.value();
    }
    final previous = _tail;
    final run = (previous ?? Future<void>.value()).then((_) async {
      try {
        await action();
      } catch (_) {
        lastStatus =
            'Не удалось воспроизвести аудио. Проверь файл и настройки телефона.';
        try {
          await _stopAll();
        } catch (_) {}
      }
    });
    _tail = run;
    unawaited(run.whenComplete(() {
      if (identical(_tail, run)) {
        _tail = null;
      }
    }));
    return run;
  }

  Future<void> _prepare() async {
    if (_ready) {
      return;
    }
    await backend.prepare();
    _music = backend.createPlayer();
    _fx = backend.createPlayer();
    _ready = true;
    _systemVolume = await backend.readSystemVolume();
    _interruptions = backend.interruptions.listen((began) {
      if (began) {
        unawaited(_enqueue(() async {
          _blocked = true;
          lastStatus = 'Звук приостановлен. Возобнови вручную.';
          await _stopAll();
        }));
      }
    });
    _systemVolumes = backend.systemVolumes.listen((v) {
      unawaited(_enqueue(() async {
        _systemVolume = v;
        if (_currentMusic != null) {
          await _music!.setVolume(_gain(_currentMusic!));
        }
        if (_currentFx != null) {
          await _fx!.setVolume(_gain(_currentFx!));
        }
      }));
    });
  }

  double _gain(SoundRule rule) {
    final p = _config?.preferences ?? const SoundPreferences();
    return effectiveSoundGain(
        rule.volume,
        rule.music
            ? p.musicVolume
            : rule.slot == 'notification' || rule.slot == _attachmentPreviewSlot
                ? 100
                : p.effectsVolume,
        p.adaptiveCap,
        _systemVolume);
  }

  bool get _canPlay => _foreground && !_blocked;
  Future<void> _stopMusic() async {
    _musicEpoch++;
    _currentMusic = null;
    await _music?.stop();
  }

  Future<void> _stopFx() async {
    _fxEpoch++;
    _currentFx = null;
    await _fx?.stop();
  }

  Future<void> _stopAll() async {
    _preview = false;
    await _stopFx();
    await _stopMusic();
  }

  Future<void> _load(SoundPlayer player, SoundRule r,
      {required bool loop}) async {
    final path = await localPath(r.assetId!);
    await player.load(path);
    await player.configure(
        startMs: r.trimStartMs, endMs: r.trimEndMs, loop: loop);
    await player.setVolume(_gain(r));
  }

  Future<void> _startMusic() async {
    if (!_canPlay || _preview) {
      return;
    }
    final c = _config;
    final r = c?.rules['tab/$_tab/music'];
    if (c?.preferences.musicEnabled != true ||
        r?.enabled != true ||
        r?.assetId == null) {
      return;
    }
    await _prepare();
    await _stopMusic();
    final player = _music!;
    await _load(player, r!, loop: r.loop);
    _currentMusic = r;
    final epoch = ++_musicEpoch;
    unawaited(player.play().then<void>((_) {
      if (epoch == _musicEpoch) {
        _currentMusic = null;
      }
    }, onError: (Object error, StackTrace stack) {
      if (epoch == _musicEpoch) {
        _currentMusic = null;
        lastStatus = 'Не удалось воспроизвести музыку вкладки.';
      }
    }));
  }

  Future<void> _playFx(SoundRule rule, {bool preview = false}) async {
    if (!_canPlay || rule.assetId == null) {
      return;
    }
    await _prepare();
    await _stopFx();
    final player = _fx!;
    await _load(player, rule, loop: false);
    _currentFx = rule;
    final epoch = ++_fxEpoch;
    unawaited(player.play().then<void>((_) {
      if (epoch != _fxEpoch) {
        return;
      }
      _currentFx = null;
      if (preview) {
        unawaited(stopPreview());
      }
    }, onError: (Object error, StackTrace stack) {
      if (epoch != _fxEpoch) {
        return;
      }
      lastStatus = 'Не удалось воспроизвести выбранный звук.';
      if (preview) {
        unawaited(stopPreview());
      }
    }));
  }

  Future<void> _event(String slot) async {
    if (!_canPlay || _preview || _config?.preferences.effectsEnabled != true) {
      return;
    }
    final r = _config?.rules[slot];
    if (r?.enabled == true && r?.assetId != null) {
      await _playFx(r!);
    }
  }

  Future<void> refreshSettings() => _enqueue(() async {
        await _stopAll();
        _config = await readConfig();
        lastStatus = null;
        await _startMusic();
      });

  Future<void> selectTab(String id, {bool playEnter = true}) =>
      _enqueue(() async {
        if (!soundTabLabels.containsKey(id)) {
          return;
        }
        if (_tab == id) {
          if (_config == null || !playEnter) {
            await _stopAll();
            _config = await readConfig();
            await _startMusic();
          }
          return;
        }
        final previous = _tab;
        _tab = id;
        await _stopAll();
        _config = await readConfig();
        await _startMusic();
        if (playEnter && previous != null) {
          final enter = _config?.rules['tab/$id/enter'];
          // Prefer explicit per-tab enter; otherwise use global transition.
          await _event(
              enter != null ? 'tab/$id/enter' : SoundEvent.transition.slot);
        }
      });

  Future<void> playEvent(SoundEvent event) => _enqueue(() async {
        if (event == SoundEvent.notification) {
          return;
        } // OS owns actual notifications.
        _config ??= await readConfig();
        await _event(event.slot);
      });

  Future<void> setForeground(bool foreground) => _enqueue(() async {
        if (_foreground == foreground) {
          return;
        }
        _foreground = foreground;
        await _stopAll();
        if (foreground) {
          _config = await readConfig();
          await _startMusic();
        }
      });

  Future<void> resumeByUser() => _enqueue(() async {
        _blocked = false;
        lastStatus = null;
        _config = await readConfig();
        await _startMusic();
      });

  /// Explicitly listen to one saved audio asset, independent of sound packs.
  /// Uses the same local validated cache, system mute and adaptive gain cap.
  /// No loop, no rule persistence, and normal tab music is restored on stop.
  Future<void> previewAsset(String assetId, {int volume = 100}) => preview(
        SoundRule(
          packId: 0,
          slot: _attachmentPreviewSlot,
          assetId: assetId,
          enabled: true,
          volume: volume.clamp(0, 100).toInt(),
        ),
      );

  Future<void> preview(SoundRule rule) => _enqueue(() async {
        if (!_canPlay) {
          lastStatus = 'Возобнови звук перед прослушиванием.';
          return;
        }
        if (rule.assetId == null || rule.assetId!.isEmpty) {
          lastStatus = 'Аудиофайл не выбран.';
          return;
        }
        lastStatus = null;
        _config ??= await readConfig();
        await _stopAll();
        _preview = true;
        try {
          await _playFx(rule, preview: true);
        } catch (_) {
          // A missing/invalid attachment must not leave the tab music paused.
          _preview = false;
          await _stopFx();
          lastStatus = 'Не удалось воспроизвести выбранный звук.';
          await _startMusic();
        }
      });

  Future<void> stopPreview() => _enqueue(() async {
        if (!_preview) {
          return;
        }
        _preview = false;
        await _stopFx();
        await _startMusic();
      });

  Future<void> shutdown() async {
    if (!supported || _closing) {
      return;
    }
    _closing = true;
    await _tail;
    try {
      await _stopAll();
      await _interruptions?.cancel();
      await _systemVolumes?.cancel();
      await _music?.dispose();
      await _fx?.dispose();
      await backend.dispose();
    } catch (_) {}
  }
}
