import 'dart:math';

enum ReactionPhase {
  ready,
  waiting,
  awaitingFrame,
  signal,
  result,
  falseStart,
  interrupted,
}

/// One local round. The caller schedules the delay and reports when the
/// signal's frame has actually been presented. Time must be monotonic.
class ReactionEngine {
  ReactionEngine({
    required int Function() nowMicros,
    int Function(int upperExclusive)? nextInt,
  })  : _nowMicros = nowMicros,
        _nextInt = nextInt ?? Random().nextInt;

  static const minWaitMs = 1500;
  static const maxWaitMs = 3500;

  final int Function() _nowMicros;
  final int Function(int upperExclusive) _nextInt;
  ReactionPhase _phase = ReactionPhase.ready;
  int? _cueAtMicros;
  int? _resultMs;

  ReactionPhase get phase => _phase;
  int? get resultMs => _resultMs;
  bool get isActive =>
      _phase == ReactionPhase.waiting ||
      _phase == ReactionPhase.awaitingFrame ||
      _phase == ReactionPhase.signal;

  Duration startRound() {
    if (isActive) {
      throw StateError('A reaction round is already active.');
    }
    const span = maxWaitMs - minWaitMs + 1;
    final offset = _nextInt(span);
    if (offset < 0 || offset >= span) {
      throw RangeError.range(offset, 0, span - 1, 'random wait');
    }
    _phase = ReactionPhase.waiting;
    _cueAtMicros = null;
    _resultMs = null;
    return Duration(milliseconds: minWaitMs + offset);
  }

  /// The timer fired. The cue is not measurable until its frame is displayed.
  bool prepareCue() {
    if (_phase != ReactionPhase.waiting) return false;
    _phase = ReactionPhase.awaitingFrame;
    return true;
  }

  bool markCueVisible() {
    if (_phase != ReactionPhase.awaitingFrame) return false;
    _cueAtMicros = _nowMicros();
    _phase = ReactionPhase.signal;
    return true;
  }

  /// Returns true only if this input ends an active round.
  bool tap() {
    if (_phase == ReactionPhase.waiting ||
        _phase == ReactionPhase.awaitingFrame) {
      _phase = ReactionPhase.falseStart;
      _cueAtMicros = null;
      return true;
    }
    if (_phase != ReactionPhase.signal) return false;
    final elapsed = _nowMicros() - _cueAtMicros!;
    _cueAtMicros = null;
    if (elapsed < 0) {
      // A broken/injected clock must never produce a fabricated result.
      _phase = ReactionPhase.interrupted;
      return true;
    }
    _resultMs = elapsed ~/ 1000;
    _phase = ReactionPhase.result;
    return true;
  }

  bool interrupt() {
    if (!isActive) return false;
    _cueAtMicros = null;
    _resultMs = null;
    _phase = ReactionPhase.interrupted;
    return true;
  }
}
