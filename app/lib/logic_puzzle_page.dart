import 'package:material_ui/material_ui.dart';

import 'slide_puzzle.dart';

/// Local logic exercise; it never reads or writes the character or journal.
class LogicPuzzlePage extends StatefulWidget {
  const LogicPuzzlePage({super.key, this.newPuzzle});

  final SlidePuzzle Function()? newPuzzle;

  @override
  State<LogicPuzzlePage> createState() => _LogicPuzzlePageState();
}

class _LogicPuzzlePageState extends State<LogicPuzzlePage> {
  late SlidePuzzle _puzzle;

  SlidePuzzle _createPuzzle() =>
      widget.newPuzzle?.call() ?? SlidePuzzle.shuffled();

  @override
  void initState() {
    super.initState();
    _puzzle = _createPuzzle();
  }

  void _move(int index) {
    final next = _puzzle.move(index);
    if (identical(next, _puzzle)) return;
    setState(() => _puzzle = next);
  }

  Widget _tile(BuildContext context, int index) {
    final value = _puzzle.tiles[index];
    final colors = Theme.of(context).colorScheme;
    if (value == 0) {
      return Semantics(
        key: const ValueKey('logic-empty'),
        container: true,
        label: 'Пустая клетка',
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: const Center(
            child: ExcludeSemantics(child: Icon(Icons.space_bar)),
          ),
        ),
      );
    }
    final movable = _puzzle.canMove(index);
    return Semantics(
      container: true,
      label:
          'Плитка $value. ${_puzzle.isSolved ? 'Головоломка собрана' : movable ? 'Можно переместить' : 'Недоступна'}',
      child: FilledButton.tonal(
        key: ValueKey('logic-tile-$value'),
        onPressed: movable ? () => _move(index) : null,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.all(8),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: ExcludeSemantics(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$value',
                style: Theme.of(context).textTheme.headlineMedium),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Логика: восьмёрка')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Сдвигай соседние плитки в пустую клетку. Собери числа от 1 до 8 по порядку, оставив пустую клетку внизу справа.',
                    ),
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Text('Ходы: ${_puzzle.moves}',
                          key: const ValueKey('logic-moves'),
                          style: Theme.of(context).textTheme.titleLarge),
                    ),
                    const SizedBox(height: 12),
                    AspectRatio(
                      aspectRatio: 1,
                      child: GridView.count(
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 3,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        children: [
                          for (var i = 0; i < 9; i++) _tile(context, i),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_puzzle.isSolved)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          'Готово! Головоломка собрана.',
                          key: const ValueKey('logic-won'),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      key: const ValueKey('logic-replay'),
                      onPressed: () =>
                          setState(() => _puzzle = _createPuzzle()),
                      child: const Text('Новая головоломка'),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Свободная игра. Опыт и игровая валюта не начисляются.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
