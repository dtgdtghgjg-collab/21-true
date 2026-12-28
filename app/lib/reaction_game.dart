import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'reaction_engine.dart';

/// Local practice only: no character rewards, ledger, or persistent score.
class ReactionGamePage extends StatefulWidget {
  const ReactionGamePage({this.nowMicros, this.nextInt, super.key});

  /// Optional deterministic hooks for widget tests.
  final int Function()? nowMicros;
  final int Function(int upperExclusive)? nextInt;

  @override
  State<ReactionGamePage> createState() => _ReactionGamePageState();
}

class _ReactionGamePageState extends State<ReactionGamePage>
    with WidgetsBindingObserver {
  final _clock = Stopwatch()..start();
  late final _game = ReactionEngine(
    nowMicros: widget.nowMicros ?? () => _clock.elapsedMicroseconds,
    nextInt: widget.nextInt,
  );
  Timer? _timer;
  int _generation = 0;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
    _generation++;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelTimer();
    _clock.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground || !mounted) return;
    if (!foreground) _cancelTimer();
    setState(() {
      _foreground = foreground;
      if (!foreground) {
        _game.interrupt();
      }
    });
  }

  void _startRound() {
    _cancelTimer();
    late Duration wait;
    setState(() {
      wait = _game.startRound();
    });
    final generation = _generation;
    _timer = Timer(wait, () {
      if (!mounted || !_foreground || generation != _generation) return;
      _timer = null;
      if (_game.phase != ReactionPhase.waiting) return;
      setState(() {
        _game.prepareCue();
      });
      // Do not count scheduler/build latency as the player's reaction.
      // The first cue frame has been rendered before this callback.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_foreground || generation != _generation) return;
        if (_game.phase != ReactionPhase.awaitingFrame) return;
        setState(() {
          _game.markCueVisible();
        });
      });
    });
  }

  void _press() {
    if (!_foreground) return;
    if (!_game.isActive) {
      _startRound();
      return;
    }
    _cancelTimer();
    setState(() {
      _game.tap();
    });
  }

  @override
  Widget build(BuildContext context) {
    final phase = _game.phase;
    final (message, label, color) = switch (phase) {
      ReactionPhase.ready => ('Начни раунд и дождись сигнала.', 'Начать', null),
      ReactionPhase.waiting => (
          'Жди сигнала. Пока не нажимай!',
          'Жди сигнала',
          Colors.red.shade700
        ),
      ReactionPhase.awaitingFrame || ReactionPhase.signal => (
          'Сигнал! Нажми как можно быстрее.',
          'ЖМИ!',
          Colors.green.shade800
        ),
      ReactionPhase.result => (
          'Реакция: ${_game.resultMs} мс',
          'Ещё раз',
          null
        ),
      ReactionPhase.falseStart => (
          'Слишком рано! Это ложный старт.',
          'Ещё раз',
          null
        ),
      ReactionPhase.interrupted => (
          'Раунд прерван. Начни заново.',
          'Начать заново',
          null
        ),
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Реакция')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(
              'Проверь, как быстро ты реагируешь на зрительный сигнал. '
              'Пауза каждый раз случайная. Преждевременное нажатие '
              'считается ложным стартом.',
            ),
            const SizedBox(height: 32),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 160,
              child: FilledButton(
                key: const ValueKey('reaction-pad'),
                style: FilledButton.styleFrom(
                  backgroundColor: color,
                  foregroundColor: color != null ? Colors.white : null,
                  textStyle: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: _foreground ? _press : null,
                child: Text(label),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Время измеряется от появления сигнала до нажатия кнопки. '
              'Тренировка без начисления XP.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
