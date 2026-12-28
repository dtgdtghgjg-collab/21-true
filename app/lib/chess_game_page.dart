import 'package:material_ui/material_ui.dart';

import 'chess_game.dart';

const _names = <String, String>{
  'k': 'Король',
  'q': 'Ферзь',
  'r': 'Ладья',
  'b': 'Слон',
  'n': 'Конь',
  'p': 'Пешка',
};
const _whiteSymbols = <String, String>{
  'k': '♔',
  'q': '♕',
  'r': '♖',
  'b': '♗',
  'n': '♘',
  'p': '♙',
};
const _blackSymbols = <String, String>{
  'k': '♚',
  'q': '♛',
  'r': '♜',
  'b': '♝',
  'n': '♞',
  'p': '♟',
};

class ChessGamePage extends StatefulWidget {
  const ChessGamePage({super.key, this.initialFen});
  final String? initialFen;

  @override
  State<ChessGamePage> createState() => _ChessGamePageState();
}

class _ChessGamePageState extends State<ChessGamePage> {
  late LocalChessGame _game;
  String? _selected;
  bool _flipped = false;
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    final fen = widget.initialFen;
    _game = fen == null ? LocalChessGame() : LocalChessGame.fromFen(fen);
  }

  String get _status => switch (_game.result) {
        ChessResult.playing =>
          '${_game.whiteTurn ? 'Ход белых' : 'Ход чёрных'}${_game.checked ? ' · Шах!' : ''}',
        ChessResult.checkmate =>
          'Мат! ${_game.whiteWinner == true ? 'Белые' : 'Чёрные'} победили',
        ChessResult.stalemate => 'Ничья · Пат',
        ChessResult.material => 'Ничья · Недостаточно фигур для мата',
        ChessResult.repetition => 'Ничья · Троекратное повторение позиции',
        ChessResult.fiftyMoves => 'Ничья · Правило 50 ходов',
      };

  Future<void> _tap(String square) async {
    if (_game.finished || _dialogOpen) {
      return;
    }
    final selected = _selected;
    if (square == selected) {
      setState(() => _selected = null);
      return;
    }
    if (selected != null) {
      final moves =
          _game.movesFrom(selected).where((m) => m.to == square).toList();
      if (moves.isNotEmpty) {
        String? promotion;
        if (moves.any((move) => move.promotion != null)) {
          _dialogOpen = true;
          try {
            promotion = await showDialog<String>(
              context: context,
              builder: (context) => SimpleDialog(
                title: const Text('Превращение пешки'),
                children: [
                  for (final type in ['q', 'r', 'b', 'n'])
                    if (moves.any((move) => move.promotion == type))
                      SimpleDialogOption(
                        key: ValueKey('chess-promote-$type'),
                        onPressed: () => Navigator.pop(context, type),
                        child: Text(_names[type]!),
                      ),
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Отмена'),
                  ),
                ],
              ),
            );
          } finally {
            _dialogOpen = false;
          }
          if (!mounted || promotion == null) {
            return;
          }
        }
        setState(() {
          if (_game.move(selected, square, promotion: promotion)) {
            _selected = null;
          }
        });
        return;
      }
    }
    final piece = _game.pieceAt(square);
    setState(() {
      _selected =
          piece != null && piece.white == _game.whiteTurn ? square : null;
    });
  }

  Future<void> _restart() async {
    if (_dialogOpen) {
      return;
    }
    if (_game.ply > 0 && !_game.finished) {
      _dialogOpen = true;
      bool? confirmed;
      try {
        confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Начать новую партию?'),
            content:
                const Text('Текущая партия будет завершена без сохранения.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Продолжить игру'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Начать заново'),
              ),
            ],
          ),
        );
      } finally {
        _dialogOpen = false;
      }
      if (!mounted || confirmed != true) {
        return;
      }
    }
    setState(() {
      _game = LocalChessGame();
      _selected = null;
      _flipped = false;
    });
  }

  Widget _square(String square, int row, int column, Set<String> targets) {
    final piece = _game.pieceAt(square);
    final dark = (row + column).isOdd;
    final selected = square == _selected;
    final target = targets.contains(square);
    final checkedKing =
        _game.checked && piece?.name == 'k' && piece?.white == _game.whiteTurn;
    final last = _game.lastMove;
    final lastSquare = square == last?.from || square == last?.to;
    final bg = checkedKing
        ? const Color(0xFFE59999)
        : selected
            ? const Color(0xFFF7D778)
            : lastSquare
                ? const Color(0xFFDCE09A)
                : dark
                    ? const Color(0xFF899D84)
                    : const Color(0xFFF1EDDC);
    final label = piece == null
        ? '$square: пустая клетка'
        : '$square: ${_names[piece.name]}, ${piece.white ? 'белые' : 'чёрные'}';
    return Semantics(
      key: ValueKey('chess-$square'),
      button: true,
      selected: selected,
      enabled: !_game.finished,
      label: '$label${target ? ', допустимый ход' : ''}',
      onTap: _game.finished ? null : () => _tap(square),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _game.finished ? null : () => _tap(square),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            border: Border.all(
              color: selected || target ? const Color(0xFF275E39) : bg,
              width: selected || target ? 2 : 0,
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.maxWidth;
              return Stack(
                alignment: Alignment.center,
                children: [
                  if (target && piece == null)
                    Container(
                      width: size * .23,
                      height: size * .23,
                      decoration: const BoxDecoration(
                        color: Color(0xFF275E39),
                        shape: BoxShape.circle,
                      ),
                    ),
                  if (piece != null)
                    Center(
                      child: Text(
                        '${(piece.white ? _whiteSymbols : _blackSymbols)[piece.name]}\uFE0E',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: size * .72,
                          height: 1,
                          color: const Color(0xFF142020),
                        ),
                      ),
                    ),
                  if (column == 0)
                    Positioned(
                      top: 2,
                      left: 2,
                      child: Text(square[1],
                          style: const TextStyle(
                            color: Color(0xFF263F2D),
                            fontSize: 9,
                          ),
                          textScaler: TextScaler.noScaling),
                    ),
                  if (row == 7)
                    Positioned(
                      right: 2,
                      bottom: 1,
                      child: Text(square[0],
                          style: const TextStyle(
                            color: Color(0xFF263F2D),
                            fontSize: 9,
                          ),
                          textScaler: TextScaler.noScaling),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _board() {
    final targets = _selected == null
        ? <String>{}
        : _game.movesFrom(_selected!).map((m) => m.to).toSet();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: AspectRatio(
          aspectRatio: 1,
          child: Column(
            children: [
              for (var row = 0; row < 8; row++)
                Expanded(
                  child: Row(
                    children: [
                      for (var col = 0; col < 8; col++)
                        Expanded(
                          child: _square(
                            '${'abcdefgh'[_flipped ? 7 - col : col]}${_flipped ? row + 1 : 8 - row}',
                            row,
                            col,
                            targets,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final last = _game.lastMove;
    return Scaffold(
      appBar: AppBar(title: const Text('Шахматы')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(_status,
              key: const ValueKey('chess-status'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          _board(),
          const SizedBox(height: 8),
          if (last != null)
            Text(
              'Последний ход: ${last.from} → ${last.to}${last.promotion == null ? '' : ' · ${_names[last.promotion]}'}',
              textAlign: TextAlign.center,
            ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              OutlinedButton(
                key: const ValueKey('chess-flip'),
                onPressed: () => setState(() => _flipped = !_flipped),
                child: const Text('Повернуть доску'),
              ),
              FilledButton(
                key: const ValueKey('chess-new'),
                onPressed: _restart,
                child: const Text('Новая партия'),
              ),
            ],
          ),
          const Text(
            'Два игрока на одном устройстве. Нажмите фигуру, затем подсвеченную клетку. '
            'Ничья при пате, недостатке материала, повторении позиции или 50 ходах без '
            'взятия и хода пешкой объявляется автоматически. Без наград и XP. '
            'Партия сохраняется только пока этот экран открыт.',
          ),
        ],
      ),
    );
  }
}
