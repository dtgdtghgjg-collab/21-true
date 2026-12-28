// Validates user-imported, local audio. No external fetch or synthesis.
import 'dart:typed_data';

const audioMimeExtensions = <String, String>{
  'audio/wav': 'wav',
  'audio/mpeg': 'mp3',
  'audio/mp4': 'm4a',
};

String audioMimeForExtension(String extension) {
  switch (extension.toLowerCase()) {
    case 'wav':
      return 'audio/wav';
    case 'mp3':
      return 'audio/mpeg';
    case 'm4a':
      return 'audio/mp4';
    default:
      throw const FormatException('Поддерживаются WAV, MP3 и M4A.');
  }
}

class PcmWave {
  const PcmWave(this.channels, this.rate, this.dataOffset, this.dataLength);
  final int channels, rate, dataOffset, dataLength;
  int get frameBytes => channels * 2;
  int get frames => dataLength ~/ frameBytes;
  int get durationMs => (frames * 1000 / rate).ceil();
}

String _tag(Uint8List bytes, int i, int n) =>
    String.fromCharCodes(bytes.sublist(i, i + n));

PcmWave inspectPcmWav(Uint8List bytes) {
  if (bytes.length < 44 ||
      _tag(bytes, 0, 4) != 'RIFF' ||
      _tag(bytes, 8, 4) != 'WAVE') {
    throw const FormatException('Нужен корректный WAV PCM 16 бит.');
  }
  final d = ByteData.sublistView(bytes);
  if (d.getUint32(4, Endian.little) + 8 != bytes.length) {
    throw const FormatException('Неполный WAV.');
  }
  int? channels, rate, offset, length;
  var i = 12;
  while (i + 8 <= bytes.length) {
    final tag = _tag(bytes, i, 4);
    final size = d.getUint32(i + 4, Endian.little);
    final start = i + 8;
    if (start + size + (size.isOdd ? 1 : 0) > bytes.length) {
      throw const FormatException('Неполный блок WAV.');
    }
    if (tag == 'fmt ') {
      if (channels != null ||
          size < 16 ||
          d.getUint16(start, Endian.little) != 1 ||
          d.getUint16(start + 14, Endian.little) != 16) {
        throw const FormatException('Нужен WAV PCM 16 бит без сжатия.');
      }
      channels = d.getUint16(start + 2, Endian.little);
      rate = d.getUint32(start + 4, Endian.little);
      if ((channels != 1 && channels != 2) ||
          rate < 8000 ||
          rate > 48000 ||
          d.getUint16(start + 12, Endian.little) != channels * 2 ||
          d.getUint32(start + 8, Endian.little) != rate * channels * 2) {
        throw const FormatException('WAV: моно/стерео, 8–48 кГц.');
      }
    } else if (tag == 'data') {
      if (offset != null) {
        throw const FormatException('Несколько блоков данных WAV.');
      }
      offset = start;
      length = size;
    }
    i = start + size + (size.isOdd ? 1 : 0);
  }
  if (i != bytes.length ||
      channels == null ||
      rate == null ||
      offset == null ||
      length == null ||
      length == 0 ||
      length % (channels * 2) != 0) {
    throw const FormatException('Неполный WAV PCM.');
  }
  return PcmWave(channels, rate, offset, length);
}

// MP3 structural check before trusting the native decoder probe.
void _validateMp3(Uint8List b) {
  var i = 0;
  if (b.length >= 10 && _tag(b, 0, 3) == 'ID3') {
    if (b.sublist(6, 10).any((x) => x > 127)) {
      throw const FormatException('Повреждён заголовок MP3.');
    }
    i = 10 + (b[6] << 21) + (b[7] << 14) + (b[8] << 7) + b[9];
    if ((b[5] & 16) != 0) {
      i += 10;
    }
  }
  if (i + 4 > b.length ||
      b[i] != 255 ||
      (b[i + 1] & 0xe0) != 0xe0 ||
      (b[i + 1] & 0x18) == 8 ||
      (b[i + 1] & 6) != 2 ||
      (b[i + 2] & 0xf0) == 0 ||
      (b[i + 2] & 0xf0) == 0xf0 ||
      (b[i + 2] & 0x0c) == 0x0c) {
    throw const FormatException('Не распознан MP3 Layer III.');
  }
  final version = (b[i + 1] >> 3) & 3;
  final rateIndex = (b[i + 2] >> 2) & 3;
  final bitIndex = (b[i + 2] >> 4) & 15;
  final rate = [44100, 48000, 32000][rateIndex] ~/
      (version == 3
          ? 1
          : version == 2
              ? 2
              : 4);
  final kbps = (version == 3
      ? [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
      : [
          0,
          8,
          16,
          24,
          32,
          40,
          48,
          56,
          64,
          80,
          96,
          112,
          128,
          144,
          160
        ])[bitIndex];
  final frameLength =
      (version == 3 ? 144000 : 72000) * kbps ~/ rate + ((b[i + 2] >> 1) & 1);
  if (frameLength < 4 || i + frameLength > b.length) {
    throw const FormatException('Неполный аудиокадр MP3.');
  }
}

// Bounded MP4 tree; reject external media references and video tracks.
void _validateM4a(Uint8List b) {
  final d = ByteData.sublistView(b);
  var hasFtyp = false, hasMoov = false, hasMdat = false, audio = false;
  int boxes = 0;
  void parse(int start, int end, int depth) {
    if (depth > 10) {
      throw const FormatException('Слишком сложный M4A.');
    }
    var i = start;
    while (i + 8 <= end) {
      if (++boxes > 20000) {
        throw const FormatException('Слишком сложный M4A.');
      }
      var size = d.getUint32(i);
      final tag = _tag(b, i + 4, 4);
      var header = 8;
      if (size == 1) {
        if (i + 16 > end || d.getUint32(i + 8) != 0) {
          throw const FormatException('Недопустимый размер M4A.');
        }
        size = d.getUint32(i + 12);
        header = 16;
      } else if (size == 0) {
        size = end - i;
      }
      if (size < header || i + size > end) {
        throw const FormatException('Повреждён контейнер M4A.');
      }
      final s = i + header, e = i + size;
      if (<String>{'rmra', 'rmda', 'rdrf'}.contains(tag)) {
        throw const FormatException('Ссылочные фильмы M4A не поддерживаются.');
      }
      if (depth == 0 && tag == 'ftyp' && e - s >= 8) {
        hasFtyp = true;
      }
      if (depth == 0 && tag == 'moov') {
        hasMoov = true;
      }
      if (depth == 0 && tag == 'mdat' && e > s) {
        hasMdat = true;
      }
      if (tag == 'hdlr') {
        if (e - s < 12) {
          throw const FormatException('Повреждён M4A.');
        }
        final t = _tag(b, s + 8, 4);
        if (t == 'vide') {
          throw const FormatException('Выберите аудио, а не видео.');
        }
        if (t == 'soun') {
          audio = true;
        }
      }
      if (tag == 'dref') {
        if (e - s < 8) {
          throw const FormatException('Повреждён M4A.');
        }
        final n = d.getUint32(s + 4);
        var p = s + 8;
        if (n == 0 || n > 64) {
          throw const FormatException('Недопустимые ссылки M4A.');
        }
        for (var j = 0; j < n; j++) {
          if (p + 12 > e) {
            throw const FormatException('Повреждён M4A.');
          }
          final len = d.getUint32(p);
          if (len < 12 ||
              p + len > e ||
              _tag(b, p + 4, 4) != 'url ' ||
              d.getUint32(p + 8) != 1) {
            throw const FormatException(
                'Внешние ссылки в M4A не поддерживаются.');
          }
          p += len;
        }
        if (p != e) {
          throw const FormatException('Повреждён M4A.');
        }
      }
      if (<String>{'moov', 'trak', 'mdia', 'minf', 'dinf', 'stbl'}
          .contains(tag)) {
        parse(s, e, depth + 1);
      }
      i = e;
    }
    if (i != end) {
      throw const FormatException('Неполный контейнер M4A.');
    }
  }

  parse(0, b.length, 0);
  if (!hasFtyp || !hasMoov || !hasMdat || !audio) {
    throw const FormatException('Не распознан локальный аудиофайл M4A.');
  }
}

void validateAudioMetadata(Uint8List bytes, String mime, int durationMs) {
  if (bytes.isEmpty ||
      bytes.length > 8 * 1024 * 1024 ||
      durationMs <= 0 ||
      durationMs > 24 * 60 * 60 * 1000) {
    throw const FormatException('Недопустимый размер или длительность аудио.');
  }
  switch (mime) {
    case 'audio/wav':
      if (inspectPcmWav(bytes).durationMs != durationMs) {
        throw const FormatException('Длительность WAV не совпадает.');
      }
      break;
    case 'audio/mpeg':
      _validateMp3(bytes);
      break;
    case 'audio/mp4':
      _validateM4a(bytes);
      break;
    default:
      throw const FormatException('Неподдерживаемый тип аудио.');
  }
}

// A notification clip is a trimmed, attenuated copy of user-provided PCM.
// This does not synthesize sounds or change the device volume.
Uint8List renderNotificationWav(
  Uint8List source, {
  required int trimStartMs,
  int? trimEndMs,
  required int volume,
}) {
  final p = inspectPcmWav(source);
  final end = trimEndMs ?? p.durationMs;
  if (trimStartMs < 0 ||
      end <= trimStartMs ||
      end > p.durationMs ||
      end - trimStartMs >= 30000 ||
      volume < 0 ||
      volume > 100) {
    throw const FormatException(
        'Звук уведомления должен быть короче 30 секунд.');
  }
  final startFrame = trimStartMs * p.rate ~/ 1000;
  final endFrame = (end * p.rate ~/ 1000).clamp(0, p.frames).toInt();
  final n = (endFrame - startFrame) * p.frameBytes;
  if (n <= 0 || endFrame - startFrame >= p.rate * 30) {
    throw const FormatException('Пустой или слишком длинный фрагмент.');
  }
  final out = Uint8List(44 + n);
  final d = ByteData.sublistView(out), s = ByteData.sublistView(source);
  void tag(int i, String v) {
    out.setRange(i, i + v.length, v.codeUnits);
  }

  tag(0, 'RIFF');
  d.setUint32(4, 36 + n, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  d.setUint32(16, 16, Endian.little);
  d.setUint16(20, 1, Endian.little);
  d.setUint16(22, p.channels, Endian.little);
  d.setUint32(24, p.rate, Endian.little);
  d.setUint32(28, p.rate * p.frameBytes, Endian.little);
  d.setUint16(32, p.frameBytes, Endian.little);
  d.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  d.setUint32(40, n, Endian.little);
  for (var i = 0; i < n; i += 2) {
    final sample =
        s.getInt16(p.dataOffset + startFrame * p.frameBytes + i, Endian.little);
    d.setInt16(44 + i, (sample * volume / 100).round(), Endian.little);
  }
  return out;
}
