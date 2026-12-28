import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

const maxAvatarSourceBytes = 20 * 1024 * 1024;
const avatarPixels = 384;
const maxAvatarBase64Chars = 1024 * 1024;

// Portable image files contain a bounded static PNG, not a device path.
// Avatar bounds remain exact; other local art can retain its aspect ratio.
Uint8List? boundedStaticPngBytes(String value,
    {required int maxBase64Chars, required int maxSide, int? exactSide}) {
  if (value.isEmpty || value.length > maxBase64Chars) {
    return null;
  }
  try {
    final bytes = base64Decode(value);
    const pngHeader = [
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
      0,
      0,
      0,
      13,
      73,
      72,
      68,
      82
    ];
    if (bytes.length < 33) return null;
    for (var i = 0; i < pngHeader.length; i++) {
      if (bytes[i] != pngHeader[i]) return null;
    }
    final data = ByteData.sublistView(bytes);
    final width = data.getUint32(16), height = data.getUint32(20);
    if (width < 1 ||
        height < 1 ||
        width > maxSide ||
        height > maxSide ||
        (exactSide != null && (width != exactSide || height != exactSide))) {
      return null;
    }
    return _completePng(bytes) ? bytes : null;
  } on FormatException {
    return null;
  }
}

Uint8List? avatarBytes(String value) => boundedStaticPngBytes(value,
    maxBase64Chars: maxAvatarBase64Chars,
    maxSide: avatarPixels,
    exactSide: avatarPixels);

Future<bool> isValidAvatar(String value) async =>
    value.isEmpty ||
    await isValidBoundedStaticPng(value,
        maxBase64Chars: maxAvatarBase64Chars,
        maxSide: avatarPixels,
        exactSide: avatarPixels);

Future<bool> isValidBoundedStaticPng(String value,
    {required int maxBase64Chars, required int maxSide, int? exactSide}) async {
  final bytes = boundedStaticPngBytes(value,
      maxBase64Chars: maxBase64Chars, maxSide: maxSide, exactSide: exactSide);
  if (bytes == null || !_completePng(bytes, verifyCrc: true)) {
    return false;
  }
  final header = ByteData.sublistView(bytes);
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      if (codec.frameCount != 1) return false;
      final image = (await codec.getNextFrame()).image;
      try {
        return image.width == header.getUint32(16) &&
            image.height == header.getUint32(20);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return false;
  }
}

bool _completePng(Uint8List bytes, {bool verifyCrc = false}) {
  final view = ByteData.sublistView(bytes);
  var offset = 8, hasPixels = false;
  while (offset + 12 <= bytes.length) {
    final length = view.getUint32(offset);
    final kind = view.getUint32(offset + 4);
    if (length > bytes.length - offset - 12) return false;
    final end = offset + 8 + length;
    if (offset != 8 && kind == 0x49484452) return false; // Duplicate IHDR.
    // The stored avatar must be a single static PNG, not an animation.
    if (kind == 0x6163544c || kind == 0x6663544c || kind == 0x66644154) {
      return false;
    }
    if (verifyCrc && _pngCrc(bytes, offset + 4, end) != view.getUint32(end)) {
      return false;
    }
    if (kind == 0x49444154 && length > 0) hasPixels = true; // IDAT
    if (kind == 0x49454e44) {
      // IEND
      return hasPixels && length == 0 && end + 4 == bytes.length;
    }
    offset = end + 4;
  }
  return false;
}

int _pngCrc(Uint8List bytes, int start, int end) {
  var crc = 0xffffffff;
  for (var i = start; i < end; i++) {
    crc ^= bytes[i];
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc >>> 1) ^ ((crc & 1) == 0 ? 0 : 0xedb88320);
    }
  }
  return crc ^ 0xffffffff;
}

Future<Uint8List?> pickAvatarPhoto() async {
  final file = await FilePicker.pickFile(type: FileType.image);
  if (file == null) return null;
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (bytes.length + chunk.length > maxAvatarSourceBytes) {
      throw const FormatException('Выбери изображение размером до 20 МиБ.');
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

// Decode only the first frame, bounded for the crop preview. Never retain the
// original file/path: exports and backups carry just the saved square crop.
Future<ui.Image> decodeAvatarPhoto(Uint8List bytes) async {
  if (bytes.length > maxAvatarSourceBytes) {
    throw const FormatException('Выбери изображение размером до 20 МиБ.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width <= 0 ||
          descriptor.height <= 0 ||
          descriptor.width * descriptor.height > 64000000) {
        throw const FormatException('Не удалось прочитать изображение.');
      }
      final longest = math.max(descriptor.width, descriptor.height);
      final scale = math.min(1.0, 1600 / longest);
      final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (descriptor.width * scale).round()),
          targetHeight: math.max(1, (descriptor.height * scale).round()));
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

Rect avatarCropRect(ui.Image image, Offset center, double zoom) {
  final width = image.width.toDouble(), height = image.height.toDouble();
  final side = math.min(width, height) / zoom.clamp(1.0, 3.0);
  final x = center.dx.clamp(side / 2, width - side / 2).toDouble();
  final y = center.dy.clamp(side / 2, height - side / 2).toDouble();
  return Rect.fromCenter(center: Offset(x, y), width: side, height: side);
}

Future<Uint8List> renderAvatarCrop(ui.Image image, Rect source) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
      image,
      source,
      Rect.fromLTWH(0, 0, avatarPixels.toDouble(), avatarPixels.toDouble()),
      Paint()..filterQuality = FilterQuality.high);
  final picture = recorder.endRecording();
  try {
    final cropped = await picture.toImage(avatarPixels, avatarPixels);
    try {
      final bytes = (await cropped.toByteData(format: ui.ImageByteFormat.png))!;
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      cropped.dispose();
    }
  } finally {
    picture.dispose();
  }
}

class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({super.key, required this.image});
  final ui.Image image;
  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  late Offset center = Offset(widget.image.width / 2, widget.image.height / 2);
  double zoom = 1;
  bool saving = false;
  String? error;

  Rect get source => avatarCropRect(widget.image, center, zoom);
  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final bytes = await renderAvatarCrop(widget.image, source);
      if (mounted) Navigator.pop(context, bytes);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'Не удалось сохранить кадр.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !saving,
      child: Scaffold(
          appBar: AppBar(title: const Text('Кадрировать аватар')),
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text(
                'Перемещай фотографию пальцем или мышью. Ползунок меняет масштаб.'),
            const SizedBox(height: 16),
            Center(child: LayoutBuilder(builder: (context, constraints) {
              final size = math.min(280.0, constraints.maxWidth);
              return GestureDetector(
                onPanUpdate: saving
                    ? null
                    : (event) => setState(() {
                          center = avatarCropRect(
                                  widget.image,
                                  source.center -
                                      event.delta * (source.width / size),
                                  zoom)
                              .center;
                        }),
                child: ClipOval(
                    child: CustomPaint(
                        size: Size.square(size),
                        painter: _AvatarPainter(widget.image, source))),
              );
            })),
            const SizedBox(height: 16),
            const Text('Масштаб'),
            Slider(
                value: zoom,
                min: 1,
                max: 3,
                label: '${zoom.toStringAsFixed(1)}×',
                onChanged: saving
                    ? null
                    : (v) => setState(() {
                          zoom = v;
                          center =
                              avatarCropRect(widget.image, center, zoom).center;
                        })),
            TextButton(
                onPressed: saving
                    ? null
                    : () => setState(() {
                          zoom = 1;
                          center = Offset(
                              widget.image.width / 2, widget.image.height / 2);
                        }),
                child: const Text('Сбросить кадрирование')),
            if (error != null) Text(error!),
            FilledButton(
                onPressed: saving ? null : save,
                child: const Text('Применить кадрирование')),
            if (saving) const LinearProgressIndicator()
          ]))));
}

class _AvatarPainter extends CustomPainter {
  const _AvatarPainter(this.image, this.source);
  final ui.Image image;
  final Rect source;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(image, source,
      Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
  @override
  bool shouldRepaint(_AvatarPainter oldDelegate) =>
      oldDelegate.source != source || oldDelegate.image != image;
}
