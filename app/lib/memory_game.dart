import 'dart:math';

enum MemorySymbol {
  circle('●', 'Круг'),
  triangle('▲', 'Треугольник'),
  square('■', 'Квадрат'),
  diamond('◆', 'Ромб'),
  star('★', 'Звезда'),
  sun('☀', 'Солнце'),
  moon('☾', 'Луна'),
  flower('✿', 'Цветок');

  const MemorySymbol(this.glyph, this.label);
  final String glyph;
  final String label;
}

enum MemoryFlip { ignored, first, pair, mismatch }

List<MemorySymbol> shuffledMemoryDeck([Random? random]) => [
      ...MemorySymbol.values,
      ...MemorySymbol.values
    ]..shuffle(random ?? Random());

/// The entire round is intentionally local and independent of character XP.
class MemoryRound {
  MemoryRound(Iterable<MemorySymbol> cards)
      : deck = List<MemorySymbol>.unmodifiable(cards) {
    if (deck.length != MemorySymbol.values.length * 2 ||
        MemorySymbol.values.any(
            (symbol) => deck.where((card) => card == symbol).length != 2)) {
      throw ArgumentError('The board must have eight distinct pairs.');
    }
  }

  final List<MemorySymbol> deck;
  final Set<int> _matched = {};
  int? _first;
  int? _second;
  int _moves = 0;

  int get moves => _moves;
  int get pairs => _matched.length ~/ 2;
  int get totalPairs => deck.length ~/ 2;
  bool get complete => pairs == totalPairs;
  bool get waitingOnMismatch => _second != null;

  bool isMatched(int index) => _matched.contains(index);
  bool faceUp(int index) =>
      isMatched(index) || _first == index || _second == index;

  bool canFlip(int index) =>
      index >= 0 &&
      index < deck.length &&
      !complete &&
      !waitingOnMismatch &&
      !faceUp(index);

  MemoryFlip flip(int index) {
    if (!canFlip(index)) return MemoryFlip.ignored;
    final first = _first;
    if (first == null) {
      _first = index;
      return MemoryFlip.first;
    }
    _moves++;
    if (deck[first] == deck[index]) {
      _matched.addAll([first, index]);
      _first = null;
      return MemoryFlip.pair;
    }
    _second = index;
    return MemoryFlip.mismatch;
  }

  /// Only a pending mismatch is concealed, never an already found pair.
  void concealMismatch() {
    if (!waitingOnMismatch) return;
    _first = null;
    _second = null;
  }
}
