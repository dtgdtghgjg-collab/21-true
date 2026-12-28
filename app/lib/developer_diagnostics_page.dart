import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'developer_diagnostics.dart';
import 'journal.dart' show openJournal;

/// Explicit temporary developer mode: read-only diagnostics and nothing else.
class DeveloperDiagnosticsPage extends StatefulWidget {
  const DeveloperDiagnosticsPage({
    required this.session,
    this.openDb = openJournal,
    super.key,
  });

  final DeveloperModeSession session;
  final Future<Database> Function() openDb;

  @override
  State<DeveloperDiagnosticsPage> createState() =>
      _DeveloperDiagnosticsPageState();
}

class _DeveloperDiagnosticsPageState extends State<DeveloperDiagnosticsPage> {
  DeveloperDiagnosticsSnapshot? _snapshot;
  int? _foreignKeyCount;
  String? _error;
  bool _busy = false;
  int _request = 0;

  void _toggle(bool enabled) {
    _request++;
    setState(() {
      widget.session.setEnabled(enabled);
      _snapshot = null;
      _foreignKeyCount = null;
      _error = null;
      _busy = false;
    });
  }

  bool _current(int request) =>
      mounted && widget.session.enabled && request == _request;

  Future<void> _read<T>(Future<T> Function(Database) read,
      void Function(T) save, VoidCallback clear, String failureMessage) async {
    if (!widget.session.enabled || _busy) return;
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = null;
      clear();
    });
    try {
      final result = await read(await widget.openDb());
      if (!_current(request)) return;
      setState(() {
        save(result);
      });
    } catch (_) {
      if (_current(request)) {
        setState(() {
          _error = failureMessage;
        });
      }
    } finally {
      if (_current(request)) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _refresh() => _read(
        readDeveloperDiagnostics,
        (snapshot) => _snapshot = snapshot,
        () => _snapshot = null,
        'Не удалось прочитать диагностику. Повтори загрузку.',
      );

  Future<void> _checkForeignKeys() => _read(
        readForeignKeyViolationCount,
        (count) => _foreignKeyCount = count,
        () => _foreignKeyCount = null,
        'Не удалось выполнить проверку внешних ключей.',
      );

  @override
  Widget build(BuildContext context) {
    final enabled = widget.session.enabled;
    final snapshot = _snapshot;
    return Scaffold(
      appBar: AppBar(title: const Text('Диагностика разработчика')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SwitchListTile(
              title: const Text('Режим разработчика'),
              subtitle: const Text(
                  'Только диагностика · до следующего запуска приложения'),
              value: enabled,
              onChanged: _toggle,
            ),
            if (!enabled)
              const ListTile(
                title: Text('Диагностика выключена'),
                subtitle: Text('Никакие проверки не выполняются.'),
              ),
            if (enabled) ...[
              const Text('Только чтение версии схемы и количества записей. '
                  'Содержимое записей и их идентификаторы не показываются.'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton(
                      onPressed: _busy ? null : _refresh,
                      child: const Text('Обновить диагностику')),
                  OutlinedButton(
                      onPressed: _busy ? null : _checkForeignKeys,
                      child: const Text('Проверить внешние ключи')),
                ],
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null) Text(_error!),
              if (_foreignKeyCount != null)
                ListTile(
                  title: Text('Нарушений внешних ключей: $_foreignKeyCount'),
                  subtitle: const Text(
                      'Ручная проверка ссылок SQLite, не запуск тестов.'),
                ),
              if (snapshot != null) ...[
                const Divider(),
                ListTile(
                  title: const Text('Версия схемы SQLite (user_version)'),
                  trailing: Text('${snapshot.schemaVersion}'),
                ),
                for (final metric in DiagnosticMetric.values)
                  ListTile(
                    dense: true,
                    title: Text(metric.label),
                    trailing: Text('${snapshot.counts[metric]!}'),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
