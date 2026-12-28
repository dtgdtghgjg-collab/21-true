import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'daily_event_service.dart';
import 'journal.dart' show openJournal;

/// An optional, non-blocking card for the Games hub. No modal or automatic
/// completion. The root app also calls ensureDailyEvent on foreground opening;
/// this idempotent fallback covers a hub opened later or after local midnight.
class DailyEventCard extends StatefulWidget {
  const DailyEventCard({super.key, this.clock = DateTime.now, this.nextInt});

  final DateTime Function() clock;
  final int Function(int upperExclusive)? nextInt;

  @override
  State<DailyEventCard> createState() => _DailyEventCardState();
}

class _DailyEventCardState extends State<DailyEventCard>
    with WidgetsBindingObserver {
  DailyEventState? _state;
  bool _busy = false, _failed = false, _refreshQueued = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(_refresh());
    } else {
      _refreshQueued = false;
    }
  }

  Future<void> _refresh() async {
    if (!mounted || !_foreground) return;
    if (_busy) {
      _refreshQueued = true;
      return;
    }
    await _perform();
  }

  Future<void> _perform(
      [Future<void> Function(Database, DateTime)? action]) async {
    if (_busy || !mounted || !_foreground) return;
    final time = widget.clock();
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final db = await openJournal();
      if (action != null) await action(db, time);
      // An actual current local day only; never the selected diary date.
      final current =
          await ensureDailyEvent(db, at: time, nextInt: widget.nextInt);
      if (!mounted) return;
      setState(() {
        _state = current;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
        if (_refreshQueued) {
          _refreshQueued = false;
          unawaited(_refresh());
        }
      }
    }
  }

  void _toggle(bool enabled) {
    unawaited(
        _perform((db, time) => setDailyEventsEnabled(db, enabled, at: time)));
  }

  void _decide(DailyEventRoll roll, DailyEventDecision decision) {
    final key = roll.eventKey;
    if (key == null) return;
    unawaited(_perform((db, time) async {
      await decideDailyEvent(db, roll.day, key, decision, at: time);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null && !_failed) {
      return const SizedBox.shrink();
    }
    final roll = state?.enabled == true ? state?.roll : null;
    final definition = roll?.definition;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (state != null)
          SwitchListTile(
            title: const Text('Случайные события'),
            subtitle: const Text('10% в день · без наград и наказаний'),
            value: state.enabled,
            onChanged: _busy ? null : _toggle,
          ),
        if (_failed)
          ListTile(
            title: const Text('Не удалось проверить событие дня.'),
            trailing: TextButton(
                onPressed: _busy ? null : _refresh,
                child: const Text('Повторить')),
          ),
        if (roll != null &&
            definition != null &&
            roll.status != DailyEventStatus.skipped)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Событие дня · ${roll.day}',
                      style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 4),
                  Text(definition.title,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(definition.description),
                  const SizedBox(height: 8),
                  if (roll.status == DailyEventStatus.offered)
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      FilledButton(
                          onPressed: _busy || _failed
                              ? null
                              : () => _decide(roll, DailyEventDecision.accept),
                          child: const Text('Принять')),
                      TextButton(
                          onPressed: _busy || _failed
                              ? null
                              : () => _decide(roll, DailyEventDecision.skip),
                          child: const Text('Пропустить')),
                    ]),
                  if (roll.status == DailyEventStatus.accepted)
                    const Text('Принято. Сделай это, когда удобно.'),
                  const Text('Без XP и песет, без наказаний.'),
                ],
              ),
            ),
          ),
        if (roll?.status == DailyEventStatus.skipped)
          const ListTile(title: Text('Событие пропущено. Ничего не теряется.')),
      ],
    );
  }
}
