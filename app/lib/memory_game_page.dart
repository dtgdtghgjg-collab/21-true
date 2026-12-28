import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'memory_game.dart';

const memoryMismatchDelay = Duration(milliseconds: 700);

class MemoryGamePage extends StatefulWidget {
  const MemoryGamePage({super.key, this.random});

  /// Optional deterministic deck for local widget tests.
  final Random? random;

  @override
  State<MemoryGamePage> createState() => _MemoryGamePageState();
}

class _MemoryGamePageState extends State<MemoryGamePage>
    with WidgetsBindingObserver {
  late final Random _random;
  late MemoryRound _round;
  Timer? _mismatch;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _random = widget.random ?? Random();
    _round = MemoryRound(shuffledMemoryDeck(_random));
    WidgetsBinding.instance.addObserver(this);
  }

  void _cancelMismatch() {
    _generation++;
    _mismatch?.cancel();
    _mismatch = null;
  }

  void _restart() {
    _cancelMismatch();
    setState(() {
      _round = MemoryRound(shuffledMemoryDeck(_random));
    });
  }

  void _flip(int index) {
    if (!_round.canFlip(index)) return;
    late final MemoryFlip result;
    setState(() {
      result = _round.flip(index);
    });
    if (result != MemoryFlip.mismatch) return;
    final generation = _generation;
    _mismatch = Timer(memoryMismatchDelay, () {
      if (!mounted || generation != _generation) return;
      _mismatch = null;
      setState(_round.concealMismatch);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    _cancelMismatch();
    if (mounted && _round.waitingOnMismatch) {
      setState(_round.concealMismatch);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelMismatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Пары')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Найди восемь пар', style: theme.textTheme.titleLarge),
                    const Text('Открывай по две карточки и запоминай символы.'),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          Text(
                              'Найдено пар: ${_round.pairs}/${_round.totalPairs}'),
                          Text('Ходы: ${_round.moves}'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _round.deck.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        childAspectRatio: 0.88,
                      ),
                      itemBuilder: (_, index) => _MemoryCard(
                        key: ValueKey('memory-card-$index'),
                        position: index + 1,
                        symbol:
                            _round.faceUp(index) ? _round.deck[index] : null,
                        matched: _round.isMatched(index),
                        onTap:
                            _round.canFlip(index) ? () => _flip(index) : null,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_round.complete)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              'Все пары найдены! Ходов: ${_round.moves}.',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ),
                      )
                    else if (_round.waitingOnMismatch)
                      const Text('Запомни карточки: символы различаются.')
                    else
                      const Text('Выбери следующую карточку.'),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _restart,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Новая игра'),
                    ),
                    const Text('Результат не влияет на XP и валюту персонажа.'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({
    super.key,
    required this.position,
    required this.symbol,
    required this.matched,
    required this.onTap,
  });

  final int position;
  final MemorySymbol? symbol;
  final bool matched;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visible = symbol;
    final label = visible == null
        ? 'Карточка $position, закрыта'
        : 'Карточка $position, ${visible.label}, '
            '${matched ? 'пара найдена' : 'открыта'}';
    final background = matched
        ? colors.secondaryContainer
        : visible == null
            ? colors.surfaceContainerHighest
            : colors.primaryContainer;
    final foreground = matched
        ? colors.onSecondaryContainer
        : visible == null
            ? colors.onSurface
            : colors.onPrimaryContainer;
    final border = BorderRadius.circular(12);
    return Semantics(
      container: true,
      label: label,
      button: true,
      enabled: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
            borderRadius: border, side: BorderSide(color: colors.outline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(visible?.glyph ?? '?',
                        style: TextStyle(
                          color: foreground,
                          fontSize: 32,
                          fontWeight: FontWeight.w600,
                        )),
                  ),
                ),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                        visible == null
                            ? '$position'
                            : '${visible.label}${matched ? ' ✓' : ''}',
                        style: TextStyle(color: foreground, fontSize: 14)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
