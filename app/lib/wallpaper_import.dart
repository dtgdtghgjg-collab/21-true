import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';

import 'avatar_crop.dart' show maxAvatarSourceBytes;
import 'wallpaper_image.dart';

typedef PreparedWallpaperImage = ({
  Uint8List bytes,
  String mime,
  WallpaperImageInfo info,
  String label,
});

String _cleanLabel(String value) {
  final clean = value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
  return String.fromCharCodes(clean.runes.take(120));
}

Future<Uint8List> _readPickerImage(PlatformFile picked) async {
  final length = picked.lengthSync() ?? await picked.length();
  if (length != null && (length <= 0 || length > maxAvatarSourceBytes)) {
    throw const FormatException('Исходное изображение слишком большое.');
  }
  final builder = BytesBuilder(copy: false);
  await for (final chunk in picked.readAsByteStream()) {
    if (chunk.length > maxAvatarSourceBytes - builder.length) {
      throw const FormatException('Исходное изображение слишком большое.');
    }
    builder.add(chunk);
  }
  final bytes = builder.takeBytes();
  if (bytes.isEmpty || (length != null && bytes.length != length)) {
    throw const FormatException('Файл изменился во время чтения.');
  }
  return bytes;
}

bool _isGif(Uint8List bytes) =>
    bytes.length >= 6 &&
    (String.fromCharCodes(bytes.sublist(0, 6)) == 'GIF87a' ||
        String.fromCharCodes(bytes.sublist(0, 6)) == 'GIF89a');

/// First-frame decode with the same bounded source pixel budget as avatars,
/// but a wallpaper-specific target size. Do not retain source paths or pixels.
Future<ui.Image> _decodeWallpaperPhoto(Uint8List bytes, int maxSide) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width <= 0 ||
          descriptor.height <= 0 ||
          descriptor.width * descriptor.height > 64000000) {
        throw const FormatException('Не удалось открыть изображение.');
      }
      final longest = math.max(descriptor.width, descriptor.height);
      final scale = math.min(1.0, maxSide / longest);
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * scale).round()),
        targetHeight: math.max(1, (descriptor.height * scale).round()),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<Uint8List> _normalizePng(Uint8List source, int maxSide) async {
  final image = await _decodeWallpaperPhoto(source, maxSide);
  try {
    var limit = maxSide;
    while (true) {
      final longest = image.width > image.height ? image.width : image.height;
      final scale = longest > limit ? limit / longest : 1.0;
      final width = (image.width * scale).round().clamp(1, limit).toInt();
      final height = (image.height * scale).round().clamp(1, limit).toInt();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
      final picture = recorder.endRecording();
      ui.Image? resized;
      try {
        resized = await picture.toImage(width, height);
        final data = await resized.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          throw const FormatException('Не удалось создать PNG.');
        }
        final bytes =
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        if (bytes.length <= maxWallpaperBytes) {
          inspectWallpaperImage(bytes, 'image/png');
          return bytes;
        }
      } finally {
        resized?.dispose();
        picture.dispose();
      }
      if (limit <= 128) {
        throw const FormatException('Не удалось уменьшить размер картинки.');
      }
      limit = (limit * 0.75).floor();
    }
  } finally {
    image.dispose();
  }
}

/// Explicit local file picker. An animated GIF is retained only after bounded
/// inspection. Static images are normalized; no original path or EXIF is kept.
Future<PreparedWallpaperImage?> pickLocalWallpaperImage({
  int maxSide = maxWallpaperStaticSide,
  bool allowAnimated = true,
}) async {
  if (maxSide < 1 || maxSide > maxWallpaperStaticSide) {
    throw ArgumentError.value(maxSide, 'maxSide');
  }
  final picked = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['png', 'jpg', 'jpeg', 'gif'],
  );
  if (picked == null) {
    return null;
  }
  final source = await _readPickerImage(picked);
  final label = _cleanLabel(picked.name);
  if (_isGif(source)) {
    final info = inspectWallpaperImage(source, 'image/gif');
    if (allowAnimated &&
        info.width <= maxSide &&
        info.height <= maxSide &&
        info.frameCount > 1) {
      return (bytes: source, mime: 'image/gif', info: info, label: label);
    }
    // Static use (including real items) is deliberately first-frame-only.
  }
  final bytes = await _normalizePng(source, maxSide);
  return (
    bytes: bytes,
    mime: 'image/png',
    info: inspectWallpaperImage(bytes, 'image/png'),
    label: label,
  );
}
