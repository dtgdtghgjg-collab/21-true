import 'dart:math';

/// The classic eight-tile sliding puzzle. Zero denotes the empty cell.
/// A session lives only in memory and has no gameplay reward.
class SlidePuzzle {
  SlidePuzzle._(List<int> values, this.moves)
      : tiles = List<int>.unmodifiable(values);

  factory SlidePuzzle.fromTiles(List<int> values, {int moves = 0}) {
    if (values.length != 9 ||
        values.toSet().length != 9 ||
        values.any((v) => v < 0 || v > 8) ||
        moves < 0 ||
        !_evenParity(values)) {
      throw ArgumentError('The board must be a solvable 3×3 permutation.');
    }
    return SlidePuzzle._(values, moves);
  }

  factory SlidePuzzle.shuffled({Random? random, int steps = 50}) {
    if (steps < 1) throw ArgumentError.value(steps, 'steps');
    final rng = random ?? Random();
    final values = <int>[1, 2, 3, 4, 5, 6, 7, 8, 0];
    var empty = 8;
    var previous = -1;
    // Every intermediate position is reachable from the solution.
    for (var i = 0; i < steps; i++) {
      final choices = _neighbors(empty)..remove(previous);
      final next = choices[rng.nextInt(choices.length)];
      values[empty] = values[next];
      values[next] = 0;
      previous = empty;
      empty = next;
    }
    if (_solved(values)) {
      final choices = _neighbors(empty);
      final next = choices[rng.nextInt(choices.length)];
      values[empty] = values[next];
      values[next] = 0;
    }
    return SlidePuzzle._(values, 0);
  }

  final List<int> tiles;
  final int moves;

  int get emptyIndex => tiles.indexOf(0);
  bool get isSolved => _solved(tiles);

  bool canMove(int index) =>
      !isSolved &&
      index >= 0 &&
      index < 9 &&
      _neighbors(emptyIndex).contains(index);

  /// Invalid or post-win input does not change board or move count.
  SlidePuzzle move(int index) {
    if (!canMove(index)) return this;
    final next = List<int>.of(tiles);
    next[emptyIndex] = next[index];
    next[index] = 0;
    return SlidePuzzle._(next, moves + 1);
  }

  static List<int> _neighbors(int index) => [
        if (index >= 3) index - 3,
        if (index < 6) index + 3,
        if (index % 3 > 0) index - 1,
        if (index % 3 < 2) index + 1,
      ];

  static bool _solved(List<int> values) {
    for (var i = 0; i < 8; i++) {
      if (values[i] != i + 1) return false;
    }
    return values[8] == 0;
  }

  static bool _evenParity(List<int> values) {
    var inversions = 0;
    for (var i = 0; i < values.length; i++) {
      if (values[i] == 0) continue;
      for (var j = i + 1; j < values.length; j++) {
        if (values[j] != 0 && values[i] > values[j]) inversions++;
      }
    }
    return inversions.isEven;
  }
}
