import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'media_assets.dart';
import 'wallpaper_store.dart';

/// App-shell-owned. There is only one foreground wallpaper decoder at once;
/// stale async asset reads cannot overwrite another selected tab.
class WallpaperCoordinator extends ChangeNotifier {
  WallpaperCoordinator({
    Future<Database> Function()? open,
    DateTime Function()? clock,
    Random? random,
  })  : _open = open ?? openJournal,
        _clock = clock ?? DateTime.now,
        _random = random ?? Random();

  final Future<Database> Function() _open;
  final DateTime Function() _clock;
  final Random _random;
  WallpaperConfig _config = const WallpaperConfig();
  WallpaperConfig get config => _config;
  VisualPreferences get preferences => _config.preferences;
  String _scope = 'calendar';
  String get scope => _scope;
  bool _alive = true;
  bool _foreground = false;
  bool _started = false;
  bool _loaded = false;
  bool get foreground => _foreground;
  int _generation = 0;
  Timer? _timer;
  WallpaperChoice? _choice;
  WallpaperChoice? get choice => _choice;
  Uint8List? _bytes;
  Uint8List? get bytes => _bytes;
  MediaAssetInfo? _asset;
  MediaAssetInfo? get asset => _asset;
  Object? _error;
  Object? get error => _error;
  Future<void>? _session;

  Future<void> start(String scope, {bool foreground = true}) async {
    if (!_alive || _started) return;
    _started = true;
    _scope = scope;
    _foreground = foreground;
    _session = _rotateOnce();
    await refreshSettings();
  }

  Future<void> _rotateOnce() async {
    try {
      final db = await _open();
      await beginWallpaperSession(db, _random);
    } catch (error) {
      // Unavailable storage (including old test fixtures) must not prevent
      // the application shell from starting or navigating.
      _error = error;
    }
  }

  Future<void> selectTab(String scope, {bool refresh = false}) async {
    if (!_alive || (!_started && !refresh)) return;
    if (_scope == scope && !refresh) return;
    if (_scope != scope) {
      _scope = scope;
      _choice = null;
      notifyListeners();
    }
    await _load(reload: refresh || !_loaded);
  }

  void setForeground(bool foreground) {
    if (!_alive || _foreground == foreground) return;
    _foreground = foreground;
    if (!_started) return;
    if (!foreground) {
      _generation++;
      _timer?.cancel();
      _choice = null;
      _bytes = null;
      _asset = null;
      notifyListeners();
    } else {
      unawaited(refreshSettings());
    }
  }

  Future<void> refreshSettings() => _load(reload: true);

  Future<void> _load({required bool reload}) async {
    if (!_alive || !_started) return;
    final generation = ++_generation;
    _timer?.cancel();
    try {
      await _session;
      final db = await _open();
      final config = reload ? await readWallpaperConfig(db) : _config;
      if (!_alive || generation != _generation) return;
      _config = config;
      _loaded = true;
      _error = null;
      if (!_foreground) {
        _choice = null;
        _bytes = null;
        _asset = null;
        notifyListeners();
        return;
      }
      final selected = resolveWallpaper(config, _scope, _clock());
      MediaAssetInfo? info;
      Uint8List? data;
      if (selected != null) {
        if (_asset?.id == selected.assetId && _bytes != null) {
          info = _asset;
          data = _bytes;
        } else {
          // List metadata only, then read the current asset with hash validation.
          final assets = await readMediaAssets(db, kind: 'image');
          for (final entry in assets) {
            if (entry.id == selected.assetId) {
              info = entry;
              break;
            }
          }
          if (info == null) throw StateError('Wallpaper asset missing');
          data = await readMediaAssetBytes(db, selected.assetId);
        }
      }
      if (!_alive || generation != _generation) return;
      _choice = selected;
      _asset = info;
      _bytes = data;
      final now = _clock();
      final boundary = nextWallpaperBoundary(config, _scope, now);
      if (boundary != null) {
        var delay = boundary.difference(now);
        // Re-evaluate long timers periodically, allowing local timezone/DST
        // changes without waiting a whole holiday interval.
        if (delay > const Duration(hours: 12)) {
          delay = const Duration(hours: 12);
        }
        if (delay < const Duration(milliseconds: 50)) {
          delay = const Duration(milliseconds: 50);
        }
        _timer = Timer(delay, () => unawaited(_load(reload: true)));
      }
      notifyListeners();
    } catch (error) {
      if (!_alive || generation != _generation) return;
      _error = error;
      _choice = null;
      _bytes = null;
      _asset = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _alive = false;
    _generation++;
    _timer?.cancel();
    _bytes = null;
    _asset = null;
    super.dispose();
  }
}
