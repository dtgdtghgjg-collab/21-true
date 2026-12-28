import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'audio_media_validation.dart';
import 'wallpaper_image.dart';
import 'backups.dart' show assertPortableBudgetIn;

const maxMediaAssetRawBytes = 8 * 1024 * 1024;
const maxMediaTotalRawBytes = 32 * 1024 * 1024;
const mainMediaTabs = ['dailies', 'items', 'games', 'calendar', 'profile'];
const soundEventSlots = [
  'tap',
  'notification',
  'reward',
  'item_open',
  'transition',
  'error',
  'flashn'
];
const soundSlots = [
  ...soundEventSlots,
  'tab/dailies/music',
  'tab/items/music',
  'tab/games/music',
  'tab/calendar/music',
  'tab/profile/music',
  'tab/dailies/enter',
  'tab/items/enter',
  'tab/games/enter',
  'tab/calendar/enter',
  'tab/profile/enter'
];

class MediaAssetInfo {
  MediaAssetInfo.fromRow(Map<String, Object?> row)
      : id = row['id'] as String,
        kind = row['kind'] as String,
        mime = row['mime'] as String,
        byteLength = row['byte_length'] as int,
        durationMs = row['duration_ms'] as int?,
        width = row['width'] as int?,
        height = row['height'] as int?,
        frameCount = row['frame_count'] as int?,
        createdAt = row['created_at'] as int,
        label = row['label'] as String;
  final String id, kind, mime, label;
  final int byteLength, createdAt;
  final int? durationMs, width, height, frameCount;
}

String _sha(Uint8List bytes) => sha256.convert(bytes).toString();

/// Strictly validate portable bytes independently of platform playback
/// support. Compressed audio duration is captured by the native importer;
/// WAV metadata is checked directly against actual PCM frames.
Future<Uint8List> validateMediaRow(Map<String, Object?> row) async {
  final size = row['byte_length'];
  final encoded = row['data_base64'];
  if (size is! int ||
      size <= 0 ||
      size > maxMediaAssetRawBytes ||
      encoded is! String ||
      encoded.length != 4 * ((size + 2) ~/ 3)) {
    throw const FormatException('Недопустимый размер медиафайла.');
  }
  Uint8List bytes;
  try {
    bytes = base64Decode(encoded);
  } on FormatException {
    throw const FormatException('Неверное кодирование медиафайла.');
  }
  if (bytes.length != size ||
      base64Encode(bytes) != encoded ||
      _sha(bytes) != row['id']) {
    throw const FormatException('Контрольная сумма медиафайла не совпала.');
  }
  final kind = row['kind'], mime = row['mime'];
  if (kind == 'audio' &&
      audioMimeExtensions.containsKey(mime) &&
      row['duration_ms'] is int &&
      row['width'] == null &&
      row['height'] == null &&
      row['frame_count'] == null) {
    validateAudioMetadata(bytes, mime as String, row['duration_ms'] as int);
  } else if (kind == 'image' && ['image/png', 'image/gif'].contains(mime)) {
    final info = inspectWallpaperImage(bytes, mime as String);
    if (row['width'] != info.width ||
        row['height'] != info.height ||
        row['frame_count'] != info.frameCount ||
        row['duration_ms'] != info.durationMs) {
      throw const FormatException(
          'Параметры изображения не соответствуют его содержимому.');
    }
  } else {
    throw const FormatException('Неподдерживаемый формат медиафайла.');
  }
  return bytes;
}

Future<void> assertMediaQuotaIn(DatabaseExecutor db,
    {String schema = 'main', int additional = 0}) async {
  final current = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COALESCE(SUM(byte_length),0) FROM $schema.media_assets')) ??
      0;
  if (additional < 0 || current + additional > maxMediaTotalRawBytes) {
    throw const FormatException(
        'Медиатека превышает лимит 32 МиБ исходных файлов.');
  }
}

/// Caller owns the enclosing SQL transaction. Local bytes are deduplicated
/// by their digest; the full portable budget is checked only for new
/// content, never for ordinary records/removal/volume changes.
Future<MediaAssetInfo> saveMediaAssetIn(DatabaseExecutor tx, Uint8List bytes,
    {required String mime,
    required int? durationMs,
    String label = '',
    DateTime? at}) async {
  if (bytes.isEmpty || bytes.length > maxMediaAssetRawBytes) {
    throw const FormatException('Медиафайл должен быть не больше 8 МиБ.');
  }
  final Map<String, Object?> metadata;
  if (audioMimeExtensions.containsKey(mime) && durationMs != null) {
    validateAudioMetadata(bytes, mime, durationMs);
    metadata = {
      'kind': 'audio',
      'duration_ms': durationMs,
      'width': null,
      'height': null,
      'frame_count': null
    };
  } else if (['image/png', 'image/gif'].contains(mime)) {
    final info = inspectWallpaperImage(bytes, mime);
    if (durationMs != null && durationMs != info.durationMs) {
      throw const FormatException(
          'Длительность изображения не соответствует его содержимому.');
    }
    metadata = {
      'kind': 'image',
      'duration_ms': info.durationMs,
      'width': info.width,
      'height': info.height,
      'frame_count': info.frameCount
    };
  } else {
    throw const FormatException(
        'Неподдерживаемый формат или длительность медиа.');
  }
  final id = _sha(bytes);
  final existing =
      await tx.query('media_assets', where: 'id=?', whereArgs: [id], limit: 1);
  if (existing.isNotEmpty) {
    final row = existing.single;
    if (row['mime'] != mime) {
      throw const FormatException(
          'Тип файла не соответствует сохранённому содержимому.');
    }
    await validateMediaRow(row);
    return MediaAssetInfo.fromRow(row);
  }
  await assertMediaQuotaIn(tx, additional: bytes.length);
  final row = <String, Object?>{
    'id': id,
    'mime': mime,
    'byte_length': bytes.length,
    'data_base64': base64Encode(bytes),
    ...metadata,
    'created_at': (at ?? DateTime.now()).millisecondsSinceEpoch,
    'label': label.trim()
  };
  await tx.insert('media_assets', row);
  await assertPortableBudgetIn(tx);
  return MediaAssetInfo.fromRow(row);
}

Future<List<MediaAssetInfo>> readMediaAssets(DatabaseExecutor db,
        {String? kind}) async =>
    (await db.query('media_assets',
            columns: [
              'id',
              'kind',
              'mime',
              'byte_length',
              'duration_ms',
              'width',
              'height',
              'frame_count',
              'created_at',
              'label'
            ],
            where: kind == null ? null : 'kind=?',
            whereArgs: kind == null ? null : [kind],
            orderBy: 'created_at DESC,id'))
        .map(MediaAssetInfo.fromRow)
        .toList(growable: false);

Future<Uint8List> readMediaAssetBytes(DatabaseExecutor db, String id) async {
  final rows =
      await db.query('media_assets', where: 'id=?', whereArgs: [id], limit: 1);
  if (rows.isEmpty) throw const FormatException('Медиафайл не найден.');
  return validateMediaRow(rows.single);
}

/// Check cross-row constraints after all portable/snapshot rows have been
/// loaded, and before actual replacement. A null notification asset means
/// system sound; undefined in-app slots stay silent.
Future<void> checkMediaSettingsIn(DatabaseExecutor db,
    {String schema = 'main'}) async {
  await assertMediaQuotaIn(db, schema: schema);
  final packs = await db.rawQuery('SELECT name FROM $schema.sound_packs');
  if (packs.any((r) => (r['name'] as String).trim().isEmpty)) {
    throw const FormatException('Укажите название набора звуков.');
  }
  final rules = await db.rawQuery('''
    SELECT r.*,a.kind AS asset_kind,a.mime AS asset_mime,a.duration_ms AS asset_duration
    FROM $schema.sound_pack_rules r LEFT JOIN $schema.media_assets a ON a.id=r.asset_id
  ''');
  for (final rule in rules) {
    final slot = rule['slot'] as String;
    final start = rule['trim_start_ms'] as int,
        end = rule['trim_end_ms'] as int?;
    if (!soundSlots.contains(slot) ||
        (rule['loop'] == 1 && !slot.endsWith('/music'))) {
      throw const FormatException('Неверное событие звука.');
    }
    if (rule['asset_id'] == null) {
      if (start != 0 || end != null) {
        throw const FormatException('Обрезка звука без медиафайла.');
      }
      continue;
    }
    final duration = rule['asset_duration'] as int?;
    if (rule['asset_kind'] != 'audio' ||
        duration == null ||
        start >= duration ||
        (end != null && (end <= start || end > duration))) {
      throw const FormatException('Неверная длительность звукового фрагмента.');
    }
    if (slot == 'notification' &&
        rule['enabled'] == 1 &&
        (rule['asset_mime'] != 'audio/wav' ||
            (end ?? duration) - start >= 30000)) {
      throw const FormatException(
          'Для уведомления выберите PCM WAV короче 30 секунд.');
    }
  }
}

Future<bool> deleteMediaAssetIn(DatabaseExecutor tx, String id) async {
  if ((await tx.query('sound_pack_rules',
          columns: ['slot'], where: 'asset_id=?', whereArgs: [id], limit: 1))
      .isNotEmpty) {
    throw const FormatException(
        'Файл используется в наборе звуков. Сначала уберите назначение.');
  }

  if ((await tx.query('wallpaper_choices',
          columns: ['id'], where: 'asset_id=?', whereArgs: [id], limit: 1))
      .isNotEmpty) {
    throw const FormatException(
        'Изображение используется в обоях. Сначала уберите назначение.');
  }

  if ((await tx.query('real_items',
          columns: ['id'],
          where: 'image_asset_id=?',
          whereArgs: [id],
          limit: 1))
      .isNotEmpty) {
    throw const FormatException(
        'Изображение используется в записи реальной вещи. Сначала уберите связь.');
  }

  if ((await tx.query('note_attachments',
          columns: ['note_day'],
          where: 'asset_id=?',
          whereArgs: [id],
          limit: 1))
      .isNotEmpty) {
    throw const FormatException(
        'Медиафайл используется во вложении заметки. Сначала уберите связь.');
  }
  // Foreign keys also protect other image uses; never cascade-delete
  // assignments merely to free storage.
  return await tx.delete('media_assets', where: 'id=?', whereArgs: [id]) > 0;
}
