import 'dart:io';
import 'dart:typed_data';

typedef WallpaperImageInfo = ({
  int width,
  int height,
  int frameCount,
  int? durationMs,
});

const maxWallpaperBytes = 8 * 1024 * 1024;
const maxWallpaperStaticSide = 2048;
const maxWallpaperAnimatedSide = 960;
const maxWallpaperFrames = 120;
const maxWallpaperFramePixels = 64 * 1024 * 1024;
const maxWallpaperDurationMs = 30000;

Never _invalid(String reason) => throw FormatException(reason);

/// Inspect canonical normalized PNG or an original bounded GIF without allocating
/// decoded full-size frames. This is safe to invoke for a backup before restore.
WallpaperImageInfo inspectWallpaperImage(Uint8List bytes, String mime) {
  if (bytes.isEmpty || bytes.length > maxWallpaperBytes) {
    _invalid('Размер изображения вне допустимого диапазона.');
  }
  switch (mime) {
    case 'image/png':
      return _inspectPng(bytes);
    case 'image/gif':
      return _inspectGif(bytes);
    default:
      _invalid('Формат обоев не поддерживается.');
  }
}

final _crcTable = List<int>.generate(256, (index) {
  var crc = index;
  for (var bit = 0; bit < 8; bit++) {
    crc = (crc & 1) != 0 ? 0xedb88320 ^ (crc >> 1) : crc >> 1;
  }
  return crc;
}, growable: false);

int _crc32(Uint8List bytes, int start, int end) {
  var crc = 0xffffffff;
  for (var index = start; index < end; index++) {
    crc = _crcTable[(crc ^ bytes[index]) & 255] ^ (crc >> 8);
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

class _ScanlineSink implements Sink<List<int>> {
  _ScanlineSink(this.stride, int rows) : expected = stride * rows;

  final int stride;
  final int expected;
  int written = 0;

  @override
  void add(List<int> data) {
    if (data.length > expected - written) {
      _invalid('Распакованный PNG слишком большой.');
    }
    for (var index = 0; index < data.length; index++) {
      if ((written + index) % stride == 0 && data[index] > 4) {
        _invalid('Некорректный фильтр строки PNG.');
      }
    }
    written += data.length;
  }

  @override
  void close() {
    if (written != expected) {
      _invalid('Неполные пиксельные данные PNG.');
    }
  }
}

class _BoundedProfileSink implements Sink<List<int>> {
  int written = 0;
  @override
  void add(List<int> data) {
    written += data.length;
    if (written > 256 * 1024) _invalid('Слишком большой цветовой профиль PNG.');
  }

  @override
  void close() {
    if (written == 0) _invalid('Пустой цветовой профиль PNG.');
  }
}

void _validateIccProfile(Uint8List bytes, int start, int end) {
  // Flutter/Skia may emit an ICC profile even for a normalized image.
  // Limit its decompressed bytes independently of the image scanline budget.
  var separator = start;
  while (separator < end && separator - start <= 79 && bytes[separator] != 0) {
    separator++;
  }
  if (separator <= start ||
      separator - start > 79 ||
      separator + 2 >= end ||
      bytes[separator] != 0 ||
      bytes[separator + 1] != 0) {
    _invalid('Некорректный цветовой профиль PNG.');
  }
  final inflater = ZLibDecoder().startChunkedConversion(_BoundedProfileSink());
  inflater.add(Uint8List.sublistView(bytes, separator + 2, end));
  inflater.close();
}

WallpaperImageInfo _inspectPng(Uint8List bytes) {
  const magic = <int>[137, 80, 78, 71, 13, 10, 26, 10];
  if (bytes.length < 45) _invalid('Неполный PNG.');
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic[i]) _invalid('Некорректная сигнатура PNG.');
  }
  final view = ByteData.sublistView(bytes);
  var offset = 8;
  var width = 0;
  var height = 0;
  var channels = 0;
  var foundHeader = false;
  var foundData = false;
  var dataEnded = false;
  var foundEnd = false;
  Sink<List<int>>? inflater;
  while (offset + 12 <= bytes.length) {
    final length = view.getUint32(offset);
    final typeStart = offset + 4;
    final dataStart = offset + 8;
    if (length > bytes.length - dataStart - 4) {
      _invalid('Неполный блок PNG.');
    }
    final dataEnd = dataStart + length;
    final type = String.fromCharCodes(bytes.sublist(typeStart, dataStart));
    if (_crc32(bytes, typeStart, dataEnd) != view.getUint32(dataEnd)) {
      _invalid('Нарушена контрольная сумма PNG.');
    }
    if (!foundHeader && type != 'IHDR') _invalid('Нет заголовка PNG.');
    if (foundData && type != 'IDAT') dataEnded = true;
    switch (type) {
      case 'IHDR':
        if (foundHeader || length != 13) _invalid('Повторный заголовок PNG.');
        foundHeader = true;
        width = view.getUint32(dataStart);
        height = view.getUint32(dataStart + 4);
        final bitDepth = bytes[dataStart + 8];
        final color = bytes[dataStart + 9];
        channels = color == 2 ? 3 : (color == 6 ? 4 : 0);
        if (width < 1 ||
            width > maxWallpaperStaticSide ||
            height < 1 ||
            height > maxWallpaperStaticSide ||
            bitDepth != 8 ||
            channels == 0 ||
            bytes[dataStart + 10] != 0 ||
            bytes[dataStart + 11] != 0 ||
            bytes[dataStart + 12] != 0) {
          _invalid('Требуется нормализованный PNG RGB/RGBA.');
        }
        break;
      case 'IDAT':
        if (dataEnded) _invalid('Некорректный порядок PNG.');
        foundData = true;
        inflater ??= ZLibDecoder().startChunkedConversion(
          _ScanlineSink(width * channels + 1, height),
        );
        inflater.add(Uint8List.sublistView(bytes, dataStart, dataEnd));
        break;
      case 'IEND':
        if (length != 0 || !foundData || dataEnd + 4 != bytes.length) {
          _invalid('Некорректное завершение PNG.');
        }
        inflater!.close();
        foundEnd = true;
        break;
      case 'iCCP':
        if (foundData) _invalid('Некорректный порядок цветового профиля PNG.');
        _validateIccProfile(bytes, dataStart, dataEnd);
        break;
      case 'acTL':
      case 'fcTL':
      case 'fdAT':
        _invalid('Анимированный PNG не поддерживается; выберите GIF.');
      default:
        // Only known-safe ancillary chunks from canonical encoders. Unknown
        // critical chunks cannot be decoded reliably.
        if (type.length != 4 ||
            type.codeUnits
                .any((c) => (c < 65 || c > 90) && (c < 97 || c > 122)) ||
            type.codeUnitAt(0) < 97) {
          _invalid('Неподдерживаемый блок PNG.');
        }
        // Reject ancillary compressed/text/profile data to avoid unbounded
        // secondary decoding; canonical Flutter PNG does not need them.
        if (!const {
          'sRGB',
          'gAMA',
          'cHRM',
          'pHYs',
          'sBIT',
          'bKGD',
          'tIME',
          'cICP'
        }.contains(type)) {
          _invalid('PNG необходимо нормализовать перед сохранением.');
        }
        break;
    }
    offset = dataEnd + 4;
    if (foundEnd) break;
  }
  if (!foundHeader || !foundEnd || offset != bytes.length) {
    _invalid('Неполный PNG.');
  }
  return (width: width, height: height, frameCount: 1, durationMs: null);
}

class _GifReader {
  _GifReader(this.bytes);
  final Uint8List bytes;
  int offset = 0;
  int byte() {
    if (offset >= bytes.length) _invalid('Неполный GIF.');
    return bytes[offset++];
  }

  int word() => byte() | (byte() << 8);
  void skip(int count) {
    if (count < 0 || count > bytes.length - offset) {
      _invalid('Неполный блок GIF.');
    }
    offset += count;
  }

  Uint8List blocks() {
    final builder = BytesBuilder(copy: false);
    while (true) {
      final count = byte();
      if (count == 0) return builder.takeBytes();
      if (count > bytes.length - offset) _invalid('Неполный блок GIF.');
      builder.add(Uint8List.sublistView(bytes, offset, offset + count));
      offset += count;
    }
  }
}

// GIF LZW validation using bounded prefix lengths, first palette indices, and
// code widths. We need exact decoded pixel count, not a decoded image buffer.
void _checkLzw(Uint8List data, int minBits, int pixels, int paletteSize) {
  if (minBits < 2 || minBits > 8 || data.isEmpty) {
    _invalid('Некорректный LZW GIF.');
  }
  final clear = 1 << minBits;
  final end = clear + 1;
  final lengths = Int32List(4096);
  final first = Int16List(4096);
  final valid = Uint8List(4096);
  for (var i = 0; i < clear; i++) {
    lengths[i] = 1;
    first[i] = i;
    valid[i] = i < paletteSize ? 1 : 0;
  }
  var next = end + 1;
  var codeWidth = minBits + 1;
  var bit = 0;
  var previous = -1;
  var decoded = 0;
  var sawClear = false;
  while (bit + codeWidth <= data.length * 8) {
    var code = 0;
    for (var b = 0; b < codeWidth; b++, bit++) {
      code |= ((data[bit >> 3] >> (bit & 7)) & 1) << b;
    }
    if (code == clear) {
      next = end + 1;
      codeWidth = minBits + 1;
      previous = -1;
      sawClear = true;
      continue;
    }
    if (!sawClear) _invalid('Нет начального сброса LZW GIF.');
    if (code == end) {
      if (decoded != pixels) _invalid('Неверное число пикселей GIF.');
      return;
    }
    final special = code == next && previous >= 0 && next < 4096;
    if (code > next || (!special && (code >= next || valid[code] == 0))) {
      _invalid('Некорректный код LZW GIF.');
    }
    final count = special ? lengths[previous] + 1 : lengths[code];
    final head = special ? first[previous] : first[code];
    if (count < 1 || count > pixels - decoded || head >= paletteSize) {
      _invalid('Распакованный GIF слишком большой или некорректный.');
    }
    decoded += count;
    if (previous >= 0 && next < 4096) {
      lengths[next] = lengths[previous] + 1;
      first[next] = first[previous];
      valid[next] = valid[previous];
      // The next code read expands at a dictionary-size boundary.
      next++;
      if (next == (1 << codeWidth) && codeWidth < 12) codeWidth++;
    }
    previous = code;
  }
  _invalid('Нет завершающего кода LZW GIF.');
}

WallpaperImageInfo _inspectGif(Uint8List bytes) {
  if (bytes.length < 14) _invalid('Неполный GIF.');
  final reader = _GifReader(bytes);
  final signature = String.fromCharCodes(bytes.sublist(0, 6));
  if (signature != 'GIF87a' && signature != 'GIF89a') {
    _invalid('Некорректная сигнатура GIF.');
  }
  reader.skip(6);
  final width = reader.word();
  final height = reader.word();
  if (width < 1 ||
      height < 1 ||
      width > maxWallpaperAnimatedSide ||
      height > maxWallpaperAnimatedSide) {
    _invalid('Размер GIF не должен превышать 960×960.');
  }
  final packed = reader.byte();
  final backgroundIndex = reader.byte();
  reader.byte(); // Pixel aspect ratio.
  final globalPalette = (packed & 0x80) != 0 ? 1 << ((packed & 7) + 1) : 0;
  if (globalPalette > 0) {
    if (backgroundIndex >= globalPalette) _invalid('Некорректная палитра GIF.');
    reader.skip(globalPalette * 3);
  }
  var frames = 0;
  var duration = 0;
  int? pendingDelay;
  int? transparentIndex;
  var tooFast = false;
  while (reader.offset < bytes.length) {
    switch (reader.byte()) {
      case 0x3b:
        if (reader.offset != bytes.length ||
            frames == 0 ||
            pendingDelay != null) {
          _invalid('Некорректное завершение GIF.');
        }
        if (frames > 1 && (tooFast || duration > maxWallpaperDurationMs)) {
          _invalid(
              'Анимация должна иметь задержку от 20 мс и длиться до 30 с.');
        }
        return (
          width: width,
          height: height,
          frameCount: frames,
          durationMs: frames > 1 ? duration : null,
        );
      case 0x21:
        final extension = reader.byte();
        if (extension == 0xf9) {
          if (reader.byte() != 4 || pendingDelay != null) {
            _invalid('Некорректное управление кадром GIF.');
          }
          final control = reader.byte();
          if ((control & 0xe0) != 0 || ((control >> 2) & 7) > 3) {
            _invalid('Неподдерживаемое управление кадром GIF.');
          }
          pendingDelay = reader.word() * 10;
          final index = reader.byte();
          transparentIndex = (control & 1) != 0 ? index : null;
          if (reader.byte() != 0) _invalid('Неполный GCE GIF.');
        } else if (extension == 0xff) {
          // Only the standard looping extension, not arbitrary codec payloads.
          if (reader.byte() != 11) {
            _invalid('Некорректный GIF application block.');
          }
          final app = String.fromCharCodes(
            List<int>.generate(11, (_) => reader.byte()),
          );
          if (app != 'NETSCAPE2.0' && app != 'ANIMEXTS1.0') {
            _invalid('Неподдерживаемое расширение GIF.');
          }
          final loop = reader.blocks();
          if (loop.length != 3 || loop[0] != 1) {
            _invalid('Некорректный цикл GIF.');
          }
        } else if (extension == 0xfe) {
          reader.blocks();
        } else {
          _invalid('Неподдерживаемое расширение GIF.');
        }
        break;
      case 0x2c:
        final left = reader.word();
        final top = reader.word();
        final frameWidth = reader.word();
        final frameHeight = reader.word();
        final flags = reader.byte();
        if (frameWidth < 1 ||
            frameHeight < 1 ||
            left + frameWidth > width ||
            top + frameHeight > height ||
            (flags & 0x18) != 0) {
          _invalid('Кадр GIF выходит за пределы холста.');
        }
        final palette =
            (flags & 0x80) != 0 ? 1 << ((flags & 7) + 1) : globalPalette;
        if ((flags & 0x80) != 0) reader.skip(palette * 3);
        if (palette == 0 ||
            (transparentIndex != null && transparentIndex >= palette)) {
          _invalid('Некорректная палитра кадра GIF.');
        }
        frames++;
        if (frames > maxWallpaperFrames ||
            width * height * frames > maxWallpaperFramePixels) {
          _invalid('GIF содержит слишком много кадров или пикселей.');
        }
        final minBits = reader.byte();
        _checkLzw(reader.blocks(), minBits, frameWidth * frameHeight, palette);
        final delay = pendingDelay ?? 0;
        if (delay < 20) tooFast = true;
        duration += delay;
        if (frames > 1 && duration > maxWallpaperDurationMs) {
          _invalid('Анимация GIF длиннее 30 с.');
        }
        pendingDelay = null;
        transparentIndex = null;
        break;
      default:
        _invalid('Некорректный блок GIF.');
    }
  }
  _invalid('Нет завершения GIF.');
}
