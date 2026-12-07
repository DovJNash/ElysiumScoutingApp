/// The 2:40 match clock: Autonomous 20 s, Teleop 1:50 (the Transition and
/// the four shifts) and the Endgame 30 s. Used by the match form to move to
/// the next step when a game period ends (V1.4.7: Teleop is one step).
class MatchClock {
  /// Length of each period in seconds, in the order of the form steps
  /// Autonomous (step 1), Teleop (step 2) and Endgame (step 3).
  static const List<int> periodSeconds = [20, 110, 30];

  /// Form step of the first period (step 0 is Pre-match).
  static const int firstStep = 1;

  static final int totalSeconds = periodSeconds.reduce((a, b) => a + b);

  /// Index into [periodSeconds] of the period running [elapsed] after the
  /// start (the last period once the match is over).
  static int periodAt(Duration elapsed) {
    var end = Duration.zero;
    for (var i = 0; i < periodSeconds.length; i++) {
      end += Duration(seconds: periodSeconds[i]);
      if (elapsed < end) return i;
    }
    return periodSeconds.length - 1;
  }

  /// The form step that matches [elapsed].
  static int stepAt(Duration elapsed) => firstStep + periodAt(elapsed);

  /// Time left in the whole match (never negative).
  static Duration remaining(Duration elapsed) {
    final left = Duration(seconds: totalSeconds) - elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  /// Time left in the current period (never negative).
  static Duration periodRemaining(Duration elapsed) {
    var end = Duration.zero;
    for (final seconds in periodSeconds) {
      end += Duration(seconds: seconds);
      if (elapsed < end) return end - elapsed;
    }
    return Duration.zero;
  }

  static bool isOver(Duration elapsed) =>
      elapsed >= Duration(seconds: totalSeconds);

  /// "2:40", "0:05".
  static String format(Duration d) {
    final seconds = (d.inMilliseconds / 1000).ceil();
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}
