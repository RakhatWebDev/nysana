// The end timer (T25): its phases and signals as plain arithmetic over the
// time since it started, so tests need no screen and no clock.
//
// Phases after Arcus's full-screen timer and the World Archery lights:
// «приготовиться» (10 s) → «стрельба» → «осталось 30 секунд» → «время».

/// Seconds per arrow (wave 1 spec: 5 arrows → 100 s, 7 → 140 s, 9 → 180 s).
const kSecondsPerArrow = 20;

/// The «приготовиться» countdown before shooting. Chosen by us: the
/// regulations name none.
const kPrepareSeconds = 10;

/// The last seconds of shooting, shown as a warning.
const kWarningSeconds = 30;

/// The shooting time an archer may set, in [kEndSecondsStep] steps.
const kMinEndSeconds = 10;
const kMaxEndSeconds = 600;
const kEndSecondsStep = 10;

/// The shooting time of an end of [arrows] arrows, by the target's rule.
int endSeconds(int arrows) =>
    (arrows * kSecondsPerArrow).clamp(kMinEndSeconds, kMaxEndSeconds);

enum EndTimerPhase {
  /// Getting to the line; shooting has not started.
  prepare,

  /// Shooting, more than [EndTimer.warningSeconds] left.
  shoot,

  /// Shooting, [EndTimer.warningSeconds] or less left.
  warning,

  /// Time is up.
  over,
}

/// A sound (and vibration) at a phase boundary.
enum EndTimerSignal {
  /// Two short beeps: to the line, the countdown runs.
  toLine,

  /// One long beep: shoot.
  start,

  /// One short beep: [EndTimer.warningSeconds] left.
  warning,

  /// Three beeps: stop.
  stop,
}

/// What the screen shows at one moment.
final class EndTimerReading {
  const EndTimerReading(this.phase, this.secondsLeft, this.shootFraction);

  final EndTimerPhase phase;

  /// Whole seconds left in the countdown shown: of the preparation in
  /// [EndTimerPhase.prepare], of the shooting time after it; rounded up, so
  /// the screen shows 1 until the very end and 0 only when time is up.
  final int secondsLeft;

  /// The share of shooting time left, 1 → 0.
  final double shootFraction;

  @override
  bool operator ==(Object other) =>
      other is EndTimerReading &&
      other.phase == phase &&
      other.secondsLeft == secondsLeft;

  @override
  int get hashCode => Object.hash(phase, secondsLeft);

  @override
  String toString() => 'EndTimerReading($phase, $secondsLeft)';
}

/// An end timer of [shootSeconds] after [prepareSeconds] of preparation.
final class EndTimer {
  const EndTimer({
    required this.shootSeconds,
    this.prepareSeconds = kPrepareSeconds,
    this.warningSeconds = kWarningSeconds,
  }) : assert(shootSeconds > 0),
       assert(prepareSeconds >= 0),
       assert(warningSeconds >= 0);

  final int shootSeconds;
  final int prepareSeconds;
  final int warningSeconds;

  Duration get _prepare => Duration(seconds: prepareSeconds);
  Duration get _end => Duration(seconds: prepareSeconds + shootSeconds);

  /// Whether the warning has its own moment: a shooting time of
  /// [warningSeconds] or less is a warning from its first second.
  bool get _hasWarningBoundary => shootSeconds > warningSeconds;
  Duration get _warning =>
      Duration(seconds: prepareSeconds + shootSeconds - warningSeconds);

  /// The whole run, preparation included.
  Duration get total => _end;

  /// The timer [elapsed] after it started.
  EndTimerReading at(Duration elapsed) {
    if (elapsed < _prepare) {
      return EndTimerReading(
        EndTimerPhase.prepare,
        _ceilSeconds(_prepare - elapsed),
        1,
      );
    }
    final left = _end - elapsed;
    if (left <= Duration.zero) {
      return const EndTimerReading(EndTimerPhase.over, 0, 0);
    }
    final fraction =
        left.inMicroseconds / Duration(seconds: shootSeconds).inMicroseconds;
    return EndTimerReading(
      left <= Duration(seconds: warningSeconds)
          ? EndTimerPhase.warning
          : EndTimerPhase.shoot,
      _ceilSeconds(left),
      fraction,
    );
  }

  /// The signals due when the timer moves from [from] to [to] (both since
  /// the start); a [from] of null is before the start, so the opening
  /// signal is due too. Each boundary sounds once: a moment exactly on it
  /// belongs to the move that reaches it.
  List<EndTimerSignal> signalsBetween(Duration? from, Duration to) {
    bool crossed(Duration at) => (from == null || from < at) && at <= to;
    return [
      if (prepareSeconds > 0 && crossed(Duration.zero)) EndTimerSignal.toLine,
      if (crossed(_prepare)) EndTimerSignal.start,
      if (_hasWarningBoundary && crossed(_warning)) EndTimerSignal.warning,
      if (crossed(_end)) EndTimerSignal.stop,
    ];
  }
}

int _ceilSeconds(Duration d) =>
    (d.inMicroseconds + Duration.microsecondsPerSecond - 1) ~/
    Duration.microsecondsPerSecond;
