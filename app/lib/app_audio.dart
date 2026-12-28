import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'audio_controller.dart';
import 'audio_media_validation.dart';
import 'audio_settings.dart';
import 'journal.dart';
import 'media_assets.dart';

export 'audio_controller.dart';
export 'audio_settings.dart';

const _volumeChannel = MethodChannel('app21/audio');
const _volumeEvents = EventChannel('app21/audio/volume');
bool get nativeAudioSupported => Platform.isIOS;

class _NativePlayer implements SoundPlayer {
  _NativePlayer(this.session);
  final AudioSession session;
  int _generation = 0;
  final AudioPlayer player = AudioPlayer(
      handleInterruptions: false, handleAudioSessionActivation: false);
  @override
  Future<void> load(String path) async {
    _generation++;
    await player.setFilePath(path);
  }

  @override
  Future<void> configure(
      {required int startMs, int? endMs, required bool loop}) async {
    await player.setClip(
        start: Duration(milliseconds: startMs),
        end: endMs == null ? null : Duration(milliseconds: endMs));
    await player.setLoopMode(loop ? LoopMode.one : LoopMode.off);
  }

  @override
  Future<void> setVolume(double gain) => player.setVolume(gain);
  @override
  Future<void> play() async {
    final generation = ++_generation;
    final active = await session.setActive(true);
    if (generation != _generation) {
      return;
    }
    if (!active) {
      throw StateError('Audio session inactive');
    }
    await player.play();
  }

  @override
  Future<void> stop() {
    _generation++;
    return player.stop();
  }

  @override
  Future<void> dispose() {
    _generation++;
    return player.dispose();
  }
}

class _NativeBackend implements AudioBackend {
  AudioSession? _session;
  final _interrupts = StreamController<bool>.broadcast();
  final List<StreamSubscription<dynamic>> _subs = [];
  @override
  bool get supported => nativeAudioSupported;
  @override
  Stream<bool> get interruptions => _interrupts.stream;
  @override
  Stream<double> get systemVolumes => _volumeEvents
      .receiveBroadcastStream()
      .where((v) => v is num)
      .map((v) => (v as num).toDouble())
      .handleError((Object _) {});
  @override
  Future<double?> readSystemVolume() async {
    try {
      return (await _volumeChannel.invokeMethod<num>('systemVolume'))
          ?.toDouble();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> prepare() async {
    if (_session != null) {
      return;
    }
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.ambient,
        avAudioSessionMode: AVAudioSessionMode.defaultMode));
    _session = session;
    _subs.add(session.interruptionEventStream
        .listen((e) => _interrupts.add(e.begin)));
    _subs.add(
        session.becomingNoisyEventStream.listen((_) => _interrupts.add(true)));
  }

  @override
  SoundPlayer createPlayer() => _NativePlayer(_session!);
  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _session?.setActive(false);
    await _interrupts.close();
  }
}

/// Explicit app-owned hash filenames; imported originals never overwritten.
Future<String> writeHashAudioFile(
    Directory dir, Uint8List bytes, String extension,
    {String prefix = ''}) async {
  if (!audioMimeExtensions.containsValue(extension) ||
      !<String>{'', '21-notify-'}.contains(prefix)) {
    throw const FormatException('Недопустимый тип аудио.');
  }
  final hash = sha256.convert(bytes).toString();
  await dir.create(recursive: true);
  final file = File('${dir.path}/$prefix$hash.$extension');
  if (await file.exists()) {
    final length = await file.length();
    if (length == bytes.length &&
        sha256.convert(await file.readAsBytes()).toString() == hash) {
      return file.path;
    }
  }
  final temp = File('${file.path}.tmp');
  await temp.writeAsBytes(bytes, flush: true);
  await temp.rename(file.path);
  return file.path;
}

Future<String> _localPath(String id) async {
  final db = await openJournal();
  final row = (await db.query('media_assets',
          columns: ['mime'],
          where: 'id=? AND kind=?',
          whereArgs: [id, 'audio'],
          limit: 1))
      .single;
  final bytes = await readMediaAssetBytes(db, id);
  final dir = Directory('${(await getTemporaryDirectory()).path}/app21-audio');
  return writeHashAudioFile(dir, bytes, audioMimeExtensions[row['mime']]!);
}

/// Remove only old hash-named cached copies whose DB assets no longer exist.
Future<void> pruneLocalAudioCache() async {
  if (!nativeAudioSupported) {
    return;
  }
  try {
    final keep = (await readMediaAssets(await openJournal(), kind: 'audio'))
        .map((a) => a.id)
        .toSet();
    final dir =
        Directory('${(await getTemporaryDirectory()).path}/app21-audio');
    if (!await dir.exists()) {
      return;
    }
    final pattern = RegExp(r'^([a-f0-9]{64})\.(wav|mp3|m4a)(\.tmp)?$');
    await for (final e in dir.list(followLinks: false)) {
      if (e is! File) {
        continue;
      }
      final m = pattern.firstMatch(e.uri.pathSegments.last);
      if (m != null && !keep.contains(m.group(1))) {
        await e.delete();
      }
    }
  } catch (_) {}
}

class AudioCoordinator {
  static AudioController? _instance;
  static AudioController get instance =>
      _instance ??= AudioController(_NativeBackend(), () async {
        await pruneLocalAudioCache();
        return readSoundConfig(await openJournal());
      }, _localPath);
  static Future<void> shutdown() async {
    final old = _instance;
    _instance = null;
    await old?.shutdown();
  }
}

/// A validated, still-unsaved local audio file. The caller can persist its
/// bytes and a note attachment in one transaction; no pack association.
class PreparedUserAudio {
  const PreparedUserAudio({
    required this.bytes,
    required this.mime,
    required this.durationMs,
    required this.label,
  });

  final Uint8List bytes;
  final String mime, label;
  final int durationMs;
}

/// User-selected local file only. WAV duration parsed independently; MP3/M4A
/// are admitted only after the actual iOS decoder confirms duration.
/// Cancellation and validation failure do not write to the journal.
Future<PreparedUserAudio?> pickLocalUserAudio() async {
  final selected = await FilePicker.pickFile(
      type: FileType.custom, allowedExtensions: ['wav', 'mp3', 'm4a']);
  if (selected == null) {
    return null;
  }
  final size = selected.lengthSync() ?? await selected.length();
  if (size != null && (size <= 0 || size > maxMediaAssetRawBytes)) {
    throw const FormatException('Файл должен быть не больше 8 МиБ.');
  }
  final mime = audioMimeForExtension(selected.name.split('.').last);
  final builder = BytesBuilder(copy: false);
  await for (final part in selected.readAsByteStream()) {
    if (builder.length + part.length > maxMediaAssetRawBytes) {
      throw const FormatException('Файл должен быть не больше 8 МиБ.');
    }
    builder.add(part);
  }
  final bytes = builder.takeBytes();
  final int duration;
  if (mime == 'audio/wav') {
    duration = inspectPcmWav(bytes).durationMs;
  } else {
    validateAudioMetadata(bytes, mime, 1);
    if (!nativeAudioSupported) {
      throw const FormatException(
          'Импорт MP3/M4A с проверкой декодером доступен на iPhone. Здесь можно импортировать WAV PCM.');
    }
    final dir =
        await (await getTemporaryDirectory()).createTemp('app21-probe-');
    AudioPlayer? probe;
    try {
      final path =
          await writeHashAudioFile(dir, bytes, audioMimeExtensions[mime]!);
      probe = AudioPlayer(
          handleInterruptions: false, handleAudioSessionActivation: false);
      final measured = await probe.setFilePath(path);
      if (measured == null || measured.inMilliseconds <= 0) {
        throw const FormatException(
            'Не удалось определить длительность файла.');
      }
      duration = measured.inMilliseconds;
    } finally {
      try {
        await probe?.dispose();
      } finally {
        await dir.delete(recursive: true);
      }
    }
  }
  validateAudioMetadata(bytes, mime, duration);
  return PreparedUserAudio(
      bytes: bytes, mime: mime, durationMs: duration, label: selected.name);
}

/// Preserve the original explicit media-library import workflow.
Future<MediaAssetInfo?> importUserAudio() async {
  final prepared = await pickLocalUserAudio();
  if (prepared == null) return null;
  final db = await openJournal();
  return db.transaction((tx) => saveUserAudio(tx, prepared.bytes,
      mime: prepared.mime,
      durationMs: prepared.durationMs,
      label: prepared.label));
}
