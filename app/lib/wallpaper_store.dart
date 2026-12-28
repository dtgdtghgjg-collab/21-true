import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'backups.dart';
import 'media_assets.dart';
import 'wallpaper_import.dart';
import 'wallpaper_validation.dart';

const wallpaperScopes = <String, String>{
  'dailies': 'Дейлики',
  'items': 'Предметы',
  'games': 'Игры',
  'calendar': 'Календарь',
  'profile': 'Профиль',
};
const wallpaperModes = <String, String>{
  'manual': 'Вручную',
  'open': 'При открытии приложения',
  'time': 'По времени суток',
  'holiday': 'По указанным праздничным датам',
  'season': 'По указанным сезонным датам',
};
typedef WallpaperTransform = ({
  String fit,
  double x,
  double y,
  double zoom,
  bool animate,
});
const defaultWallpaperTransform =
    (fit: 'cover', x: 0.0, y: 0.0, zoom: 1.0, animate: true);

class WallpaperChoice {
  const WallpaperChoice({
    required this.id,
    required this.scope,
    required this.assetId,
    required this.transform,
    required this.order,
  });
  final int id;
  final String scope;
  final String assetId;
  final WallpaperTransform transform;
  final int order;

  factory WallpaperChoice.fromRow(Map<String, Object?> row) => WallpaperChoice(
        id: row['id'] as int,
        scope: row['scope_key'] as String,
        assetId: row['asset_id'] as String,
        transform: (
          fit: row['fit'] as String,
          x: (row['alignment_x'] as num).toDouble(),
          y: (row['alignment_y'] as num).toDouble(),
          zoom: (row['zoom'] as num).toDouble(),
          animate: row['animate'] == 1,
        ),
        order: row['order_index'] as int,
      );
}

class WallpaperSetting {
  const WallpaperSetting({
    required this.scope,
    this.enabled = false,
    this.mode = 'manual',
    this.baseChoice,
    this.overrideChoice,
    this.lastOpenChoice,
    this.openOrder = 'cycle',
  });
  final String scope;
  final bool enabled;
  final String mode;
  final int? baseChoice;
  final int? overrideChoice;
  final int? lastOpenChoice;
  final String openOrder;

  factory WallpaperSetting.fromRow(Map<String, Object?> row) =>
      WallpaperSetting(
        scope: row['scope_key'] as String,
        enabled: row['enabled'] == 1,
        mode: row['mode'] as String,
        baseChoice: row['base_choice_id'] as int?,
        overrideChoice: row['override_choice_id'] as int?,
        lastOpenChoice: row['last_open_choice_id'] as int?,
        openOrder: row['open_order'] as String,
      );
}

class WallpaperRule {
  const WallpaperRule({
    this.id,
    required this.scope,
    required this.choice,
    required this.kind,
    this.startMinute,
    this.endMinute,
    this.firstDay,
    this.lastDay,
  });
  final int? id;
  final String scope;
  final int choice;
  final String kind;
  final int? startMinute;
  final int? endMinute;
  final String? firstDay;
  final String? lastDay;
  factory WallpaperRule.fromRow(Map<String, Object?> row) => WallpaperRule(
        id: row['id'] as int,
        scope: row['scope_key'] as String,
        choice: row['choice_id'] as int,
        kind: row['kind'] as String,
        startMinute: row['start_minute'] as int?,
        endMinute: row['end_minute'] as int?,
        firstDay: row['first_day'] as String?,
        lastDay: row['last_day'] as String?,
      );
  Map<String, Object?> toRow() => {
        'scope_key': scope,
        'choice_id': choice,
        'kind': kind,
        'start_minute': startMinute,
        'end_minute': endMinute,
        'first_day': firstDay,
        'last_day': lastDay,
      };
}

class VisualPreferences {
  const VisualPreferences({
    this.animateWallpapers = true,
    this.animateTransitions = false,
    this.swipeTabs = false,
    this.motionSaving = false,
  });
  final bool animateWallpapers;
  final bool animateTransitions;
  final bool swipeTabs;
  final bool motionSaving;
  factory VisualPreferences.fromRow(Map<String, Object?> row) =>
      VisualPreferences(
        animateWallpapers: row['animate_wallpapers'] == 1,
        animateTransitions: row['animate_transitions'] == 1,
        swipeTabs: row['swipe_tabs'] == 1,
        motionSaving: row['motion_saving'] == 1,
      );
}

class WallpaperConfig {
  const WallpaperConfig({
    this.choices = const [],
    this.settings = const {},
    this.rules = const [],
    this.preferences = const VisualPreferences(),
  });
  final List<WallpaperChoice> choices;
  final Map<String, WallpaperSetting> settings;
  final List<WallpaperRule> rules;
  final VisualPreferences preferences;
  WallpaperSetting setting(String scope) =>
      settings[scope] ?? WallpaperSetting(scope: scope);
  List<WallpaperChoice> forScope(String scope) =>
      choices.where((c) => c.scope == scope).toList(growable: false);
  WallpaperChoice? byId(String scope, int? id) {
    for (final choice in choices) {
      if (choice.scope == scope && choice.id == id) return choice;
    }
    return null;
  }
}

Future<WallpaperConfig> readWallpaperConfig(DatabaseExecutor db) async {
  final choices =
      (await db.query('wallpaper_choices', orderBy: 'order_index,id'))
          .map(WallpaperChoice.fromRow)
          .toList(growable: false);
  final settings = <String, WallpaperSetting>{};
  for (final row in await db.query('wallpaper_settings')) {
    final setting = WallpaperSetting.fromRow(row);
    settings[setting.scope] = setting;
  }
  final rules = (await db.query('wallpaper_rules', orderBy: 'id'))
      .map(WallpaperRule.fromRow)
      .toList(growable: false);
  final prefs = await db.query('visual_preferences', where: 'id=1', limit: 1);
  return WallpaperConfig(
    choices: choices,
    settings: settings,
    rules: rules,
    preferences: prefs.isEmpty
        ? const VisualPreferences()
        : VisualPreferences.fromRow(prefs.single),
  );
}

String wallpaperDay(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';

bool _containsTime(int minute, int first, int last) => first < last
    ? minute >= first && minute < last
    : minute >= first || minute < last;

bool _containsDay(String day, String first, String last) =>
    first.compareTo(day) <= 0 && last.compareTo(day) >= 0;

WallpaperChoice? resolveWallpaper(
  WallpaperConfig config,
  String scope,
  DateTime now,
) {
  final setting = config.setting(scope);
  if (!setting.enabled) return null;
  final overridden = config.byId(scope, setting.overrideChoice);
  if (overridden != null) return overridden;
  if (setting.mode == 'open') {
    final open = config.byId(scope, setting.lastOpenChoice);
    if (open != null &&
        config.rules.any((r) =>
            r.scope == scope && r.kind == 'open' && r.choice == open.id)) {
      return open;
    }
  } else if (setting.mode != 'manual') {
    final local = now.toLocal();
    final minute = local.hour * 60 + local.minute;
    final day = wallpaperDay(local);
    for (final rule in config.rules) {
      if (rule.scope != scope || rule.kind != setting.mode) continue;
      final matches = rule.kind == 'time'
          ? _containsTime(minute, rule.startMinute!, rule.endMinute!)
          : _containsDay(day, rule.firstDay!, rule.lastDay!);
      if (matches) {
        final choice = config.byId(scope, rule.choice);
        if (choice != null) return choice;
      }
    }
  }
  return config.byId(scope, setting.baseChoice);
}

int? nextOpenChoice(WallpaperConfig config, String scope, Random random) {
  final setting = config.setting(scope);
  final allowed = config.rules
      .where((r) => r.scope == scope && r.kind == 'open')
      .map((r) => r.choice)
      .toSet();
  final choices =
      config.forScope(scope).where((c) => allowed.contains(c.id)).toList();
  if (choices.isEmpty) return null;
  if (setting.openOrder == 'random') {
    final alternatives =
        choices.where((c) => c.id != setting.lastOpenChoice).toList();
    final pool = alternatives.isEmpty ? choices : alternatives;
    return pool[random.nextInt(pool.length)].id;
  }
  final previous = choices.indexWhere((c) => c.id == setting.lastOpenChoice);
  return choices[(previous + 1) % choices.length].id;
}

/// A process/session launch only. Route switches and resumes do not advance
/// ordered or random selections. Manual override remains until explicitly cleared.
Future<void> beginWallpaperSession(Database db, Random random) async {
  await db.transaction((tx) async {
    final config = await readWallpaperConfig(tx);
    for (final setting in config.settings.values) {
      if (!setting.enabled || setting.mode != 'open') continue;
      final id = nextOpenChoice(config, setting.scope, random);
      await tx.update(
        'wallpaper_settings',
        {'last_open_choice_id': id},
        where: 'scope_key=?',
        whereArgs: [setting.scope],
      );
    }
    await checkWallpaperSettingsIn(tx);
  });
}

/// Next local boundary for the active scope. Calendar constructors rather than
/// plus 24 hours preserve expected local wall-clock dates around DST changes.
DateTime? nextWallpaperBoundary(
  WallpaperConfig config,
  String scope,
  DateTime now,
) {
  final setting = config.setting(scope);
  if (!setting.enabled || setting.overrideChoice != null) return null;
  final local = now.toLocal();
  DateTime? next;
  void consider(DateTime candidate) {
    if (candidate.isAfter(local) &&
        (next == null || candidate.isBefore(next!))) {
      next = candidate;
    }
  }

  for (final rule in config.rules) {
    if (rule.scope != scope || rule.kind != setting.mode) continue;
    if (rule.kind == 'time') {
      for (final minute in [rule.startMinute!, rule.endMinute!]) {
        for (final delta in [0, 1]) {
          consider(DateTime(local.year, local.month, local.day + delta,
              minute ~/ 60, minute % 60));
        }
      }
    } else if (rule.kind == 'holiday' || rule.kind == 'season') {
      final first = DateTime.parse(rule.firstDay!);
      final last = DateTime.parse(rule.lastDay!);
      consider(first);
      consider(DateTime(last.year, last.month, last.day + 1));
    }
  }
  return next;
}

void _checkScope(String scope) {
  if (!wallpaperScopes.containsKey(scope)) throw ArgumentError.value(scope);
}

Map<String, Object?> _transformRow(WallpaperTransform transform) => {
      'fit': transform.fit,
      'alignment_x': transform.x,
      'alignment_y': transform.y,
      'zoom': transform.zoom,
      'animate': transform.animate ? 1 : 0,
    };

Future<void> _ensureSetting(DatabaseExecutor db, String scope) async {
  _checkScope(scope);
  await db.insert('wallpaper_settings', {'scope_key': scope},
      conflictAlgorithm: ConflictAlgorithm.ignore);
}

Future<int> _addChoiceIn(
  DatabaseExecutor tx,
  String scope,
  String assetId,
  WallpaperTransform transform,
) async {
  await _ensureSetting(tx, scope);
  final asset = await tx.query('media_assets',
      columns: ['kind'], where: 'id=?', whereArgs: [assetId], limit: 1);
  if (asset.isEmpty || asset.single['kind'] != 'image') {
    throw const FormatException('Изображение отсутствует.');
  }
  final count = await tx.rawQuery(
    'SELECT COALESCE(MAX(order_index),-1)+1 AS next_index FROM wallpaper_choices WHERE scope_key=?',
    [scope],
  );
  return tx.insert('wallpaper_choices', {
    'scope_key': scope,
    'asset_id': assetId,
    ..._transformRow(transform),
    'order_index': count.single['next_index'],
  });
}

Future<int> addImportedWallpaper(
  Database db,
  String scope,
  PreparedWallpaperImage image, {
  WallpaperTransform transform = defaultWallpaperTransform,
}) =>
    db.transaction((tx) async {
      final asset = await saveMediaAssetIn(tx, image.bytes,
          mime: image.mime,
          durationMs: image.info.durationMs,
          label: image.label);
      final id = await _addChoiceIn(tx, scope, asset.id, transform);
      await checkWallpaperSettingsIn(tx);
      await assertPortableBudgetIn(tx);
      return id;
    });

Future<int> addExistingWallpaper(
  Database db,
  String scope,
  String assetId, {
  WallpaperTransform transform = defaultWallpaperTransform,
}) =>
    db.transaction((tx) async {
      final id = await _addChoiceIn(tx, scope, assetId, transform);
      await checkWallpaperSettingsIn(tx);
      await assertPortableBudgetIn(tx);
      return id;
    });

Future<void> editWallpaperChoice(
  Database db,
  WallpaperChoice choice,
  WallpaperTransform transform,
) =>
    db.transaction((tx) async {
      await tx.update('wallpaper_choices', _transformRow(transform),
          where: 'id=? AND scope_key=?', whereArgs: [choice.id, choice.scope]);
      await checkWallpaperSettingsIn(tx);
    });

Future<void> reorderWallpapers(
  Database db,
  String scope,
  List<int> orderedIds,
) =>
    db.transaction((tx) async {
      final rows = await tx.query('wallpaper_choices',
          columns: ['id'], where: 'scope_key=?', whereArgs: [scope]);
      final actual = rows.map((r) => r['id']).toSet();
      if (orderedIds.length != actual.length ||
          !actual.containsAll(orderedIds) ||
          orderedIds.toSet().length != orderedIds.length) {
        throw const FormatException('Список обоев изменился.');
      }
      for (var index = 0; index < orderedIds.length; index++) {
        await tx.update('wallpaper_choices', {'order_index': index},
            where: 'id=? AND scope_key=?',
            whereArgs: [orderedIds[index], scope]);
      }
      await checkWallpaperSettingsIn(tx);
    });

Future<void> removeWallpaperChoice(Database db, WallpaperChoice choice) =>
    db.transaction((tx) async {
      for (final key in [
        'base_choice_id',
        'override_choice_id',
        'last_open_choice_id'
      ]) {
        await tx.update('wallpaper_settings', {key: null},
            where: 'scope_key=? AND $key=?',
            whereArgs: [choice.scope, choice.id]);
      }
      await tx.delete('wallpaper_rules',
          where: 'scope_key=? AND choice_id=?',
          whereArgs: [choice.scope, choice.id]);
      await tx.delete('wallpaper_choices',
          where: 'scope_key=? AND id=?', whereArgs: [choice.scope, choice.id]);
      // The media asset may be shared by other choices or real items. Do not remove it.
      await checkWallpaperSettingsIn(tx);
    });

Future<void> updateWallpaperSetting(
  Database db,
  String scope,
  Map<String, Object?> changes,
) =>
    db.transaction((tx) async {
      const allowed = {
        'enabled',
        'mode',
        'base_choice_id',
        'override_choice_id',
        'last_open_choice_id',
        'open_order',
      };
      if (!allowed.containsAll(changes.keys)) {
        throw ArgumentError('Invalid setting field');
      }
      await _ensureSetting(tx, scope);
      await tx.update('wallpaper_settings', changes,
          where: 'scope_key=?', whereArgs: [scope]);
      await checkWallpaperSettingsIn(tx);
      await assertPortableBudgetIn(tx);
    });

Future<void> saveWallpaperRule(Database db, WallpaperRule rule) =>
    db.transaction((tx) async {
      await _ensureSetting(tx, rule.scope);
      if (rule.id == null) {
        await tx.insert('wallpaper_rules', rule.toRow());
      } else {
        await tx.update('wallpaper_rules', rule.toRow(),
            where: 'id=? AND scope_key=?', whereArgs: [rule.id, rule.scope]);
      }
      await checkWallpaperSettingsIn(tx);
      await assertPortableBudgetIn(tx);
    });

Future<void> deleteWallpaperRule(Database db, WallpaperRule rule) =>
    db.transaction((tx) async {
      await tx.delete('wallpaper_rules',
          where: 'id=? AND scope_key=?', whereArgs: [rule.id, rule.scope]);
      // last_open remains until next cold launch; resolver checks membership.
      await checkWallpaperSettingsIn(tx);
    });

Future<void> updateVisualPreferences(
  Database db,
  Map<String, int> changes,
) =>
    db.transaction((tx) async {
      const allowed = {
        'animate_wallpapers',
        'animate_transitions',
        'swipe_tabs',
        'motion_saving'
      };
      if (!allowed.containsAll(changes.keys) ||
          changes.values.any((v) => v != 0 && v != 1)) {
        throw ArgumentError('Invalid visual preference');
      }
      await tx.insert('visual_preferences', {'id': 1},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      await tx.update('visual_preferences', changes, where: 'id=1');
      await checkWallpaperSettingsIn(tx);
    });
