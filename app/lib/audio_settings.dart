import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'audio_media_validation.dart';
import 'backups.dart' show assertPortableBudgetIn;
import 'media_assets.dart';

enum SoundEvent {
  tap,
  notification,
  reward,
  itemOpen,
  transition,
  error,
  flashn
}

extension SoundEventSlot on SoundEvent {
  String get slot => this == SoundEvent.itemOpen ? 'item_open' : name;
}

const soundTabLabels = {
  'dailies': 'Дейлики',
  'items': 'Предметы',
  'games': 'Мини-игры',
  'calendar': 'Календарь',
  'profile': 'Профиль',
};
const soundSlotLabels = {
  'tap': 'Нажатие',
  'notification': 'Уведомление',
  'reward': 'Награда',
  'item_open': 'Открытие предмета',
  'transition': 'Переход',
  'error': 'Ошибка',
  'flashn': 'Флешн',
  'tab/dailies/music': 'Дейлики · музыка',
  'tab/items/music': 'Предметы · музыка',
  'tab/games/music': 'Мини-игры · музыка',
  'tab/calendar/music': 'Календарь · музыка',
  'tab/profile/music': 'Профиль · музыка',
  'tab/dailies/enter': 'Дейлики · вход',
  'tab/items/enter': 'Предметы · вход',
  'tab/games/enter': 'Мини-игры · вход',
  'tab/calendar/enter': 'Календарь · вход',
  'tab/profile/enter': 'Профиль · вход',
};

class SoundRule {
  const SoundRule(
      {required this.packId,
      required this.slot,
      this.assetId,
      this.enabled = false,
      this.volume = 100,
      this.loop = false,
      this.trimStartMs = 0,
      this.trimEndMs});
  factory SoundRule.row(Map<String, Object?> r) => SoundRule(
      packId: r['pack_id'] as int,
      slot: r['slot'] as String,
      assetId: r['asset_id'] as String?,
      enabled: r['enabled'] == 1,
      volume: r['volume'] as int,
      loop: r['loop'] == 1,
      trimStartMs: r['trim_start_ms'] as int,
      trimEndMs: r['trim_end_ms'] as int?);
  final int packId, volume, trimStartMs;
  final int? trimEndMs;
  final String slot;
  final String? assetId;
  final bool enabled, loop;
  bool get music => slot.endsWith('/music');
  Map<String, Object?> toRow() => {
        'pack_id': packId,
        'slot': slot,
        'asset_id': assetId,
        'enabled': enabled ? 1 : 0,
        'volume': volume,
        'loop': loop ? 1 : 0,
        'trim_start_ms': trimStartMs,
        'trim_end_ms': trimEndMs
      };
}

class SoundPreferences {
  const SoundPreferences(
      {this.activePackId,
      this.musicEnabled = false,
      this.effectsEnabled = false,
      this.notificationSoundEnabled = true,
      this.musicVolume = 100,
      this.effectsVolume = 100,
      this.adaptiveCap});
  factory SoundPreferences.row(Map<String, Object?> r) => SoundPreferences(
      activePackId: r['active_pack_id'] as int?,
      musicEnabled: r['music_enabled'] == 1,
      effectsEnabled: r['effects_enabled'] == 1,
      notificationSoundEnabled: r['notification_sound_enabled'] == 1,
      musicVolume: r['music_volume'] as int,
      effectsVolume: r['effects_volume'] as int,
      adaptiveCap: r['adaptive_cap'] as int?);
  final int? activePackId, adaptiveCap;
  final bool musicEnabled, effectsEnabled, notificationSoundEnabled;
  final int musicVolume, effectsVolume;
  Map<String, Object?> toRow() => {
        'id': 1,
        'active_pack_id': activePackId,
        'music_enabled': musicEnabled ? 1 : 0,
        'effects_enabled': effectsEnabled ? 1 : 0,
        'notification_sound_enabled': notificationSoundEnabled ? 1 : 0,
        'music_volume': musicVolume,
        'effects_volume': effectsVolume,
        'adaptive_cap': adaptiveCap
      };
}

class SoundPack {
  const SoundPack(this.id, this.name);
  final int id;
  final String name;
}

class SoundConfig {
  const SoundConfig(this.preferences, this.packs, this.rules);
  final SoundPreferences preferences;
  final List<SoundPack> packs;
  final Map<String, SoundRule> rules;
}

Future<SoundConfig> readSoundConfig(DatabaseExecutor db,
    {int? editPackId}) async {
  final raw = await db.query('sound_preferences', where: 'id=1', limit: 1);
  final prefs =
      raw.isEmpty ? const SoundPreferences() : SoundPreferences.row(raw.single);
  final packs = (await db.query('sound_packs', orderBy: 'name,id'))
      .map((r) => SoundPack(r['id'] as int, r['name'] as String))
      .toList();
  final id = editPackId ?? prefs.activePackId;
  return SoundConfig(prefs, packs, {
    if (id != null)
      for (final r in await db
          .query('sound_pack_rules', where: 'pack_id=?', whereArgs: [id]))
        r['slot'] as String: SoundRule.row(r)
  });
}

Future<void> saveSoundPreferences(
    DatabaseExecutor tx, SoundPreferences p) async {
  await tx.insert('sound_preferences', p.toRow(),
      conflictAlgorithm: ConflictAlgorithm.replace);
  await checkMediaSettingsIn(tx);
}

Future<int> createSoundPack(DatabaseExecutor tx, String name,
    {int? copyFrom}) async {
  final title = name.trim();
  if (title.isEmpty || title.length > 100) {
    throw const FormatException('Введите имя набора (до 100 символов).');
  }
  final now = DateTime.now().millisecondsSinceEpoch;
  final id = await tx.insert(
      'sound_packs', {'name': title, 'created_at': now, 'updated_at': now});
  if (copyFrom != null) {
    await tx.rawInsert('''INSERT INTO sound_pack_rules
      (pack_id,slot,asset_id,enabled,volume,loop,trim_start_ms,trim_end_ms)
      SELECT ?,slot,asset_id,enabled,volume,loop,trim_start_ms,trim_end_ms
      FROM sound_pack_rules WHERE pack_id=?''', [id, copyFrom]);
  }
  await checkMediaSettingsIn(tx);
  await assertPortableBudgetIn(tx);
  return id;
}

Future<void> renameSoundPack(DatabaseExecutor tx, int id, String name) async {
  final title = name.trim();
  if (title.isEmpty || title.length > 100) {
    throw const FormatException('Введите имя набора (до 100 символов).');
  }
  await tx.update('sound_packs',
      {'name': title, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id=?', whereArgs: [id]);
}

Future<void> deleteSoundPack(DatabaseExecutor tx, int id) async {
  await tx.delete('sound_packs', where: 'id=?', whereArgs: [id]);
}

Future<void> saveSoundRule(DatabaseExecutor tx, SoundRule rule) async {
  if (!soundSlots.contains(rule.slot)) {
    throw const FormatException('Неизвестный тип звука.');
  }
  final before = await tx.query('sound_pack_rules',
      where: 'pack_id=? AND slot=?',
      whereArgs: [rule.packId, rule.slot],
      limit: 1);
  await tx.insert('sound_pack_rules', rule.toRow(),
      conflictAlgorithm: ConflictAlgorithm.replace);
  await tx.update(
      'sound_packs', {'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id=?', whereArgs: [rule.packId]);
  await checkMediaSettingsIn(tx);
  if (before.isEmpty || before.single['asset_id'] != rule.assetId) {
    if (rule.assetId != null) {
      await assertPortableBudgetIn(tx);
    }
  }
}

Future<MediaAssetInfo> saveUserAudio(DatabaseExecutor tx, Uint8List bytes,
    {required String mime,
    required int durationMs,
    required String label}) async {
  validateAudioMetadata(bytes, mime, durationMs);
  return saveMediaAssetIn(tx, bytes,
      mime: mime, durationMs: durationMs, label: label);
}

double effectiveSoundGain(
    int slotVolume, int masterVolume, int? cap, double? systemVolume) {
  final gain = (slotVolume.clamp(0, 100) * masterVolume.clamp(0, 100)) / 10000;
  if (cap == null) {
    return gain;
  }
  final current = (systemVolume ?? 1.0).clamp(0.0, 1.0);
  if (current == 0) {
    return gain;
  }
  return gain.clamp(0.0, cap.clamp(0, 100) / 100 / current).toDouble();
}
