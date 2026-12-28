import 'package:chess/chess.dart' as rules;

enum ChessResult {
  playing,
  checkmate,
  stalemate,
  material,
  repetition,
  fiftyMoves
}

typedef LocalChessPiece = ({String name, bool white});
typedef LocalChessMove = ({String from, String to, String? promotion});

/// In-memory, local game. The dependency owns move legality, including check,
/// castling, promotion and en passant; no journal, network or reward access.
class LocalChessGame {
  LocalChessGame() : _engine = rules.Chess() {
    _refresh();
  }

  /// A test/analysis fixture, not an exposed import UI.
  LocalChessGame.fromFen(String fen) : _engine = rules.Chess() {
    if (!_engine.load(fen)) {
      throw const FormatException('Некорректная шахматная позиция');
    }
    _refresh();
  }

  final rules.Chess _engine;
  final _positions = <String, int>{};
  List<LocalChessMove> _legal = const [];
  ChessResult _result = ChessResult.playing;
  LocalChessMove? _lastMove;
  int _ply = 0;
  bool _checked = false;

  String get fen => _engine.fen;
  bool get whiteTurn => _engine.turn == rules.Color.WHITE;
  bool get checked => _checked;
  ChessResult get result => _result;
  bool get finished => _result != ChessResult.playing;
  bool? get whiteWinner => _result == ChessResult.checkmate ? !whiteTurn : null;
  int get ply => _ply;
  LocalChessMove? get lastMove => _lastMove;
  List<LocalChessMove> get legal => finished ? const [] : _legal;

  LocalChessPiece? pieceAt(String square) {
    if (!RegExp(r'^[a-h][1-8]$').hasMatch(square)) {
      return null;
    }
    final piece = _engine.get(square);
    if (piece == null) {
      return null;
    }
    return (name: piece.type.name, white: piece.color == rules.Color.WHITE);
  }

  Iterable<LocalChessMove> movesFrom(String square) =>
      legal.where((move) => move.from == square);

  bool move(String from, String to, {String? promotion}) {
    if (!legal.contains((from: from, to: to, promotion: promotion))) {
      return false;
    }
    // Passing a map revalidates the move through the public package API.
    // Passing arbitrary Move objects would bypass this validation.
    if (!_engine.move({
      'from': from,
      'to': to,
      if (promotion != null) 'promotion': promotion,
    })) {
      return false;
    }
    _lastMove = (from: from, to: to, promotion: promotion);
    _ply++;
    _refresh();
    return true;
  }

  void _refresh() {
    final generated = _engine.generate_moves();
    _legal = List.unmodifiable(generated.map((move) => (
          from: move.fromAlgebraic,
          to: move.toAlgebraic,
          promotion: move.promotion?.name,
        )));
    _checked = _engine.in_check;

    // Use board, turn, castling rights and only a *legally usable* en passant
    // target. A pawn's double step with no legal capture must not distinguish
    // otherwise identical positions. Counting only reached positions also
    // avoids repeatedly replaying the game history to check repetition.
    final position = fen.split(' ').take(4).toList();
    final ep = position[3];
    if (ep != '-' &&
        !generated.any((move) =>
            move.toAlgebraic == ep &&
            move.piece.name == 'p' &&
            move.fromAlgebraic[0] != ep[0])) {
      position[3] = '-';
    }
    final key = position.join(' ');
    final occurrences = _positions.update(key, (n) => n + 1, ifAbsent: () => 1);
    // Casual automatic draws, rather than a tournament claim procedure.
    if (_legal.isEmpty) {
      _result = _checked ? ChessResult.checkmate : ChessResult.stalemate;
    } else if (_engine.insufficient_material) {
      _result = ChessResult.material;
    } else if (_engine.half_moves >= 100) {
      _result = ChessResult.fiftyMoves;
    } else if (occurrences >= 3) {
      _result = ChessResult.repetition;
    } else {
      _result = ChessResult.playing;
    }
  }
}
