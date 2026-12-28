import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'app_audio.dart' show writeHashAudioFile;
import 'audio_media_validation.dart';
import 'audio_settings.dart';
import 'media_assets.dart';

class NotificationSound {
  const NotificationSound(this.fingerprint, this.presentSound,
      {this.basename, this.directory, this.warning});
  final String fingerprint;
  final bool presentSound;
  final String? basename, warning;
  final Directory? directory;
}

const defaultNotificationSound = NotificationSound('default', true);
const mutedNotificationSound = NotificationSound('mute', false);

Future<Directory> _soundDirectory() async {
  final lib = await getLibraryDirectory();
  return Directory('${lib.path}/Sounds');
}

/// OS delivery owns notification permissions and effective system volume.
Future<NotificationSound> resolveNotificationSound(DatabaseExecutor db) async {
  if (!Platform.isIOS) {
    return defaultNotificationSound;
  }
  Directory? directory;
  try {
    final config = await readSoundConfig(db);
    if (!config.preferences.notificationSoundEnabled) {
      return mutedNotificationSound;
    }
    final rule = config.rules['notification'];
    if (rule == null || rule.assetId == null) {
      return defaultNotificationSound;
    }
    if (!rule.enabled || rule.volume == 0) {
      return mutedNotificationSound;
    }
    final bytes = await readMediaAssetBytes(db, rule.assetId!);
    final clip = renderNotificationWav(bytes,
        trimStartMs: rule.trimStartMs,
        trimEndMs: rule.trimEndMs,
        volume: rule.volume);
    final hash = sha256.convert(clip).toString();
    directory = await _soundDirectory();
    await writeHashAudioFile(directory, clip, 'wav', prefix: '21-notify-');
    return NotificationSound('wav-$hash', true,
        basename: '21-notify-$hash.wav', directory: directory);
  } catch (_) {
    // A failed custom file must not unexpectedly fall back to a loud default.
    return NotificationSound('mute', false,
        directory: directory,
        warning:
            'Не удалось подготовить звук уведомления. Уведомления останутся без звука.');
  }
}

/// Call only after successful enumeration/reconciliation of the OS queue.
/// Keep all generated clips still referenced by pending payloads.
Future<void> cleanupNotificationSounds(
    NotificationSound current, Iterable<String?> pendingPayloads) async {
  if (!Platform.isIOS) {
    return;
  }
  final dir = current.directory ?? await _soundDirectory();
  if (!await dir.exists()) {
    return;
  }
  final keep = <String>{if (current.basename != null) current.basename!};
  final fingerprint = RegExp(r'/wav-([a-f0-9]{64})$');
  for (final payload in pendingPayloads.whereType<String>()) {
    final match = fingerprint.firstMatch(payload);
    if (match != null) {
      keep.add('21-notify-${match.group(1)}.wav');
    }
  }
  final generated = RegExp(r'^21-notify-[a-f0-9]{64}\.wav$');
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is! File) {
      continue;
    }
    final name = entity.uri.pathSegments.last;
    if (generated.hasMatch(name) && !keep.contains(name)) {
      await entity.delete();
    }
  }
}
