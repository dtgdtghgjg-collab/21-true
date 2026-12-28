import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'avatar_crop.dart';

const bossArtMaxSide = 512;
const bossArtMaxBase64Chars = 2 * 1024 * 1024;

Uint8List? bossImageBytes(String value) => boundedStaticPngBytes(value,
    maxBase64Chars: bossArtMaxBase64Chars, maxSide: bossArtMaxSide);

Future<bool> isValidBossImage(String value) => isValidBoundedStaticPng(value,
    maxBase64Chars: bossArtMaxBase64Chars, maxSide: bossArtMaxSide);

/// Preserve the user's original aspect ratio and never upscale a small image.
/// The original local file is neither moved nor overwritten.
Future<Uint8List> renderBossImage(ui.Image image) async {
  final scale =
      math.min(1.0, bossArtMaxSide / math.max(image.width, image.height));
  final width = math.max(1, (image.width * scale).round());
  final height = math.max(1, (image.height * scale).round());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..filterQuality = FilterQuality.high);
  final picture = recorder.endRecording();
  try {
    final rendered = await picture.toImage(width, height);
    try {
      final bytes =
          (await rendered.toByteData(format: ui.ImageByteFormat.png))!;
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      rendered.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Returns null only when the person cancels the picker. The raw source and
/// its path are discarded; the resulting static PNG is stored in SQLite.
Future<String?> pickBossImage() async {
  final bytes =
      await pickAvatarPhoto(); // existing bounded local original picker
  if (bytes == null) return null;
  final image = await decodeAvatarPhoto(bytes); // first frame, bounded decode
  try {
    final value = base64Encode(await renderBossImage(image));
    if (bossImageBytes(value) == null) {
      throw const FormatException('Не удалось подготовить изображение босса.');
    }
    return value;
  } finally {
    image.dispose();
  }
}

class BossArt extends StatelessWidget {
  const BossArt(
      {super.key,
      required this.value,
      required this.fallback,
      this.width,
      this.height});
  final String? value;
  final Widget fallback;
  final double? width, height;
  @override
  Widget build(BuildContext context) {
    final bytes = bossImageBytes(value ?? '');
    if (bytes == null) return fallback;
    return Semantics(
        label: 'Изображение босса',
        image: true,
        child: Image.memory(bytes,
            width: width,
            height: height,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) => fallback));
  }
}
