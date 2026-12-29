/// What the timer on the field shows (V3.1.2), so the app shows the same.
///
/// FRC counts each period: 0:20 to 0:00, a short pause, 2:20 to 0:00.
/// FTC counts the [wholeMatch]: 2:30 to 2:00, the pause from 0:08, and then
/// 2:00 to 0:00 (Table 9-1 of the FTC manual, section 6.4 of FRC's).
Duration fieldClock(
  Duration elapsed, {
  required int auto,
  required int pause,
  required int teleop,
  required bool wholeMatch,
}) {
  final Duration left;
  if (elapsed < Duration(seconds: auto)) {
    left = Duration(seconds: auto + (wholeMatch ? teleop : 0)) - elapsed;
  } else if (elapsed < Duration(seconds: auto + pause)) {
    left = Duration(seconds: auto + pause) - elapsed;
  } else {
    left = Duration(seconds: auto + pause + teleop) - elapsed;
  }
  return left.isNegative ? Duration.zero : left;
}

/// The FRC match clock: Autonomous 20 s, 3 s in which nothing moves, Teleop
/// 1:50 (the Transition and the four shifts) and the Endgame 30 s.
class MatchClock {
  /// Length of each period in seconds, in the order of the form steps
  /// Autonomous (step 1), Teleop (step 2) and Endgame (step 3).
  static const List<int> periodSeconds = [20, 110, 30];

  /// Between Autonomous and Teleop, for scoring.
  static const int pauseSeconds = 3;

  /// Form step of the first period (step 0 is Pre-match).
  static const int firstStep = 1;

  static final int totalSeconds =
      periodSeconds.reduce((a, b) => a + b) + pauseSeconds;

  /// When Teleop starts, from the start of the match.
  static final Duration teleopStart =
      Duration(seconds: periodSeconds.first + pauseSeconds);

  /// The number on the field's timer.
  static Duration shown(Duration elapsed) => fieldClock(
        elapsed,
        auto: periodSeconds[0],
        pause: pauseSeconds,
        teleop: periodSeconds[1] + periodSeconds[2],
        wholeMatch: false,
      );

  /// Autonomous is over and Teleop did not start yet.
  static bool inPause(Duration elapsed) =>
      elapsed >= Duration(seconds: periodSeconds.first) &&
      elapsed < teleopStart;

  /// Index into [periodSeconds] of the period running [elapsed] after the
  /// start (the last period once the match is over). The pause still counts as
  /// Autonomous.
  static int periodAt(Duration elapsed) {
    var end = const Duration(seconds: pauseSeconds);
    for (var i = 0; i < periodSeconds.length; i++) {
      end += Duration(seconds: periodSeconds[i]);
      if (elapsed < end) return i;
    }
    return periodSeconds.length - 1;
  }

  /// The form step that matches [elapsed].
  static int stepAt(Duration elapsed) => firstStep + periodAt(elapsed);

  static bool isOver(Duration elapsed) =>
      elapsed >= Duration(seconds: totalSeconds);

  /// "2:40", "0:05".
  static String format(Duration d) {
    final seconds = (d.inMilliseconds / 1000).ceil();
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}
