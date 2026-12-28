import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:app21/audio_controller.dart';
import 'package:app21/audio_media_validation.dart';
import 'package:app21/audio_settings.dart';

Uint8List pcmFixture({int frames = 8000, int sample = 1000}) {
  final b = Uint8List(44 + frames * 2), d = ByteData.sublistView(b);
  void tag(int i, String v) {
    b.setRange(i, i + v.length, v.codeUnits);
  }

  tag(0, 'RIFF');
  d.setUint32(4, b.length - 8, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  d.setUint32(16, 16, Endian.little);
  d.setUint16(20, 1, Endian.little);
  d.setUint16(22, 1, Endian.little);
  d.setUint32(24, 8000, Endian.little);
  d.setUint32(28, 16000, Endian.little);
  d.setUint16(32, 2, Endian.little);
  d.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  d.setUint32(40, b.length - 44, Endian.little);
  d.setInt16(44, sample, Endian.little);
  return b;
}

class FakePlayer implements SoundPlayer {
  String? path;
  bool running = false, loop = false;
  int startMs = 0, stops = 0, plays = 0;
  int? endMs;
  double? gain;
  Completer<void>? active;
  @override
  Future<void> load(String path) async {
    this.path = path;
  }

  @override
  Future<void> configure(
      {required int startMs, int? endMs, required bool loop}) async {
    this.startMs = startMs;
    this.endMs = endMs;
    this.loop = loop;
  }

  @override
  Future<void> setVolume(double gain) async {
    this.gain = gain;
  }

  @override
  Future<void> play() {
    running = true;
    plays++;
    active = Completer<void>();
    return active!.future;
  }

  @override
  Future<void> stop() async {
    stops++;
    running = false;
    if (active?.isCompleted == false) {
      active!.complete();
    }
  }

  @override
  Future<void> dispose() => stop();
}

class FakeBackend implements AudioBackend {
  FakeBackend({this.supported = true});
  @override
  final bool supported;
  final interruptionsController = StreamController<bool>.broadcast();
  final volumeController = StreamController<double>.broadcast();
  final players = <FakePlayer>[];
  @override
  Stream<bool> get interruptions => interruptionsController.stream;
  @override
  Stream<double> get systemVolumes => volumeController.stream;
  @override
  Future<double?> readSystemVolume() async => .8;
  @override
  Future<void> prepare() async {}
  @override
  SoundPlayer createPlayer() {
    final p = FakePlayer();
    players.add(p);
    return p;
  }

  @override
  Future<void> dispose() async {
    await interruptionsController.close();
    await volumeController.close();
  }
}

const calMusic = SoundRule(
    packId: 1,
    slot: 'tab/calendar/music',
    assetId: 'cal',
    enabled: true,
    loop: true,
    volume: 50,
    trimStartMs: 100,
    trimEndMs: 900);
const dailyMusic = SoundRule(
    packId: 1,
    slot: 'tab/dailies/music',
    assetId: 'daily',
    enabled: true,
    loop: true);
const tap = SoundRule(packId: 1, slot: 'tap', assetId: 'tap', enabled: true);
const enter = SoundRule(
    packId: 1, slot: 'tab/dailies/enter', assetId: 'enter', enabled: true);
const enabled = SoundConfig(
    SoundPreferences(
        activePackId: 1,
        musicEnabled: true,
        effectsEnabled: true,
        musicVolume: 50,
        effectsVolume: 20),
    [],
    {
      'tab/calendar/music': calMusic,
      'tab/dailies/music': dailyMusic,
      'tap': tap,
      'tab/dailies/enter': enter,
    });

void main() {
  test('PCM metadata and notification copy preserve bounded user bytes', () {
    final fixture = pcmFixture();
    expect(inspectPcmWav(fixture).durationMs, 1000);
    validateAudioMetadata(fixture, 'audio/wav', 1000);
    final clip = renderNotificationWav(fixture,
        trimStartMs: 0, trimEndMs: 500, volume: 25);
    expect(inspectPcmWav(clip).durationMs, 500);
    expect(ByteData.sublistView(clip).getInt16(44, Endian.little), 250);
    expect(ByteData.sublistView(fixture).getInt16(44, Endian.little), 1000);
    expect(() => validateAudioMetadata(fixture, 'audio/wav', 999),
        throwsFormatException);
    expect(
        () => renderNotificationWav(pcmFixture(frames: 240000),
            trimStartMs: 0, volume: 100),
        throwsFormatException);
    expect(() => inspectPcmWav(fixture.sublist(0, 40)), throwsFormatException);
    expect(() => validateAudioMetadata(Uint8List(20), 'audio/mpeg', 1000),
        throwsFormatException);
    expect(() => validateAudioMetadata(Uint8List(20), 'audio/mp4', 1000),
        throwsFormatException);
  });

  test('volume combines per-type and master, cap only attenuates', () {
    expect(effectiveSoundGain(50, 50, null, .8), .25);
    expect(effectiveSoundGain(50, 50, 10, .8), closeTo(.125, 1e-8));
    expect(effectiveSoundGain(10, 50, 50, .8), .05);
    expect(effectiveSoundGain(50, 50, 10, null), .1);
  });

  test('silent default does not initialize players', () async {
    final b = FakeBackend(),
        c = AudioController(
            b,
            () async => const SoundConfig(SoundPreferences(), [], {}),
            (id) async => id);
    await c.setForeground(true);
    await c.selectTab('calendar', playEnter: false);
    await c.playEvent(SoundEvent.tap);
    expect(b.players, isEmpty);
    await c.shutdown();
  });

  test('unsupported desktop never queues DB reads', () async {
    final b = FakeBackend(supported: false);
    var reads = 0;
    final c = AudioController(b, () async {
      reads++;
      return enabled;
    }, (id) async => id);
    await c.setForeground(true);
    await c.selectTab('calendar');
    await c.refreshSettings();
    await c.playEvent(SoundEvent.tap);
    await c.previewAsset('attachment');
    await c.stopPreview();
    expect(reads, 0);
    expect(b.players, isEmpty);
    await b.dispose();
  });

  test('one looping track and one effect; real switch, preview, lifecycle',
      () async {
    final b = FakeBackend(),
        c = AudioController(b, () async => enabled, (id) async => id);
    await c.setForeground(true);
    await c.selectTab('calendar', playEnter: false);
    expect(b.players.length, 2);
    final music = b.players[0], effect = b.players[1];
    expect(music.path, 'cal');
    expect(music.loop, true);
    expect(music.running, true);
    expect(music.gain, .25);
    expect(music.startMs, 100);
    expect(music.endMs, 900);
    expect(effect.plays, 0);
    await c.playEvent(SoundEvent.tap);
    expect(effect.path, 'tap');
    expect(effect.gain, .2);
    expect(music.running, true);
    await c.selectTab('dailies');
    expect(music.path, 'daily');
    expect(effect.path, 'enter');
    final entered = effect.plays;
    await c.selectTab('dailies');
    expect(effect.plays, entered);
    await c.preview(calMusic);
    expect(music.running, false);
    expect(effect.path, 'cal');
    expect(effect.loop, false);
    await c.stopPreview();
    expect(music.path, 'daily');
    expect(music.running, true);
    await c.setForeground(false);
    expect(music.running, false);
    expect(effect.running, false);
    await c.setForeground(true);
    b.interruptionsController.add(true);
    await Future<void>.delayed(Duration.zero);
    await c.playEvent(SoundEvent.tap);
    expect(c.needsUserResume, true);
    expect(music.running, false);
    await c.resumeByUser();
    expect(music.running, true);
    await c.shutdown();
  });

  test(
      'Explicit attachment preview uses media gain and restores tab without pack changes',
      () async {
    const config = SoundConfig(
      SoundPreferences(
        activePackId: 1,
        musicEnabled: true,
        effectsEnabled: false,
        musicVolume: 50,
        effectsVolume: 0,
        adaptiveCap: 30,
      ),
      [],
      {'tab/calendar/music': calMusic},
    );
    final b = FakeBackend();
    final c = AudioController(b, () async => config, (id) async {
      if (id == 'missing') throw StateError('missing asset');
      return id;
    });
    await c.setForeground(true);
    await c.selectTab('calendar', playEnter: false);
    final music = b.players[0], attachment = b.players[1];
    await c.previewAsset('attachment', volume: 80);
    expect(music.running, false);
    expect(attachment.path, 'attachment');
    expect(attachment.loop, false);
    expect(attachment.gain, closeTo(.375, 1e-8));
    expect(config.rules.keys, ['tab/calendar/music']);
    expect(c.lastStatus, isNull);
    await c.stopPreview();
    expect(attachment.running, false);
    expect(music.path, 'cal');
    expect(music.running, true);
    await c.previewAsset('missing');
    expect(c.lastStatus, isNotNull);
    expect(music.running, true);
    await c.previewAsset('attachment');
    await c.setForeground(false);
    expect(attachment.running, false);
    expect(music.running, false);
    await c.setForeground(true);
    expect(attachment.running, false);
    expect(music.running, true);
    await c.shutdown();
  });
}
