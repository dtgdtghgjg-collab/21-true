import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class AppIconState {
  AppIconState({
    required this.platformAvailable,
    required this.supported,
    required this.current,
    required Iterable<String> variants,
  }) : variants = List.unmodifiable(variants.toSet());

  final bool platformAvailable;
  final bool supported;
  final String? current;
  final List<String> variants;
}

abstract class AppIconGateway {
  Future<AppIconState> read();
  Future<AppIconState> select(String? name);
}

/// The OS owns the current icon. Never save an optimistic setting in SQLite or
/// change the device icon on launch, restore, or when opening this page.
class NativeAppIconGateway implements AppIconGateway {
  NativeAppIconGateway({
    bool? platformAvailable,
    MethodChannel channel = const MethodChannel('app21/icon'),
  })  : _platformAvailable = platformAvailable ?? Platform.isIOS,
        _channel = channel;

  final bool _platformAvailable;
  final MethodChannel _channel;

  AppIconState _decode(Map<String, Object?>? raw) {
    final variants = raw?['variants'];
    final current = raw?['current'];
    final supported = raw?['supported'];
    if (supported is! bool ||
        variants is! List ||
        variants.any((e) => e is! String || e.trim().isEmpty) ||
        (current != null && current is! String)) {
      throw const FormatException('Не удалось прочитать состояние иконки iOS.');
    }
    return AppIconState(
      platformAvailable: true,
      supported: supported,
      current: current as String?,
      variants: variants.cast<String>(),
    );
  }

  @override
  Future<AppIconState> read() async {
    if (!_platformAvailable) {
      return AppIconState(
          platformAvailable: false,
          supported: false,
          current: null,
          variants: const []);
    }
    return _decode(await _channel.invokeMapMethod<String, Object?>('state'));
  }

  @override
  Future<AppIconState> select(String? name) async {
    final before = await read();
    if (!before.supported ||
        (name != null && !before.variants.contains(name))) {
      throw StateError('Этот вариант иконки недоступен.');
    }
    if (before.current == name) return before;
    final after = _decode(await _channel
        .invokeMapMethod<String, Object?>('select', {'name': name}));
    if (after.current != name) {
      throw StateError('iOS не подтвердила смену иконки.');
    }
    return after;
  }
}

class AppIconSettingsPage extends StatefulWidget {
  const AppIconSettingsPage({super.key, this.gateway});
  final AppIconGateway? gateway;

  @override
  State<AppIconSettingsPage> createState() => _AppIconSettingsPageState();
}

class _AppIconSettingsPageState extends State<AppIconSettingsPage>
    with WidgetsBindingObserver {
  late final AppIconGateway _gateway;
  AppIconState? _state;
  String? _error;
  bool _busy = false;
  bool _loading = true;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _gateway = widget.gateway ?? NativeAppIconGateway();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_reload());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) {
      unawaited(_reload());
    }
  }

  Future<void> _reload() async {
    final generation = ++_loadGeneration;
    try {
      final result = await _gateway.read();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _state = result;
        _error = null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = 'Не удалось прочитать иконку приложения. Повтори попытку.';
        _loading = false;
      });
    }
  }

  Future<void> _select(String? name) async {
    final current = _state;
    if (_busy ||
        current == null ||
        !current.supported ||
        current.current == name ||
        (name != null && !current.variants.contains(name))) {
      return;
    }
    // Invalidate a stale lifecycle read rather than overwriting the result.
    _loadGeneration++;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await _gateway.select(name);
      if (!mounted) return;
      setState(() => _state = confirmed);
    } catch (_) {
      // iOS is authoritative; re-read actual state even after a failure.
      try {
        final actual = await _gateway.read();
        if (mounted) setState(() => _state = actual);
      } catch (_) {}
      if (mounted) {
        setState(() => _error =
            'Не удалось подтвердить смену иконки. Проверь текущий вариант и повтори попытку.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _choice(String? name, String label, AppIconState state) {
    final selected = state.current == name;
    return ListTile(
      key: ValueKey('app-icon-${name ?? 'primary'}'),
      title: Text(label),
      trailing: selected ? const Icon(Icons.check_circle_outline) : null,
      subtitle: selected ? const Text('Текущая иконка') : null,
      enabled: state.supported && !_busy && !selected,
      onTap: state.supported && !_busy && !selected
          ? () => unawaited(_select(name))
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      appBar: AppBar(title: const Text('Иконка приложения')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
              'Иконка меняется только вручную. Выбор сохраняет iOS на этом устройстве.'),
          const SizedBox(height: 12),
          if (_loading || _busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            TextButton(
                onPressed: _busy ? null : () => unawaited(_reload()),
                child: const Text('Обновить')),
          ],
          if (state != null) ...[
            if (!state.platformAvailable)
              const Text(
                  'Смена системной иконки доступна на поддерживаемом iPhone или iPad.')
            else ...[
              if (state.variants.isEmpty)
                const Text('В этой сборке нет дополнительных иконок.'),
              if (!state.supported && state.variants.isNotEmpty)
                const Text('На этом устройстве iOS не разрешает смену иконки.'),
              _choice(null, 'Основная иконка', state),
              for (final name in state.variants)
                _choice(
                    name, name == 'RedBlueIcon' ? 'Красно-синяя' : name, state),
              if (state.current != null &&
                  !state.variants.contains(state.current))
                Text('Текущая системная иконка: ${state.current}'),
            ],
          ],
        ],
      ),
    );
  }
}
