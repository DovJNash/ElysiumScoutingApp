import '../models/form_file.dart';
import 'match_clock.dart';

/// Where a match is now.
enum MatchPeriod {
  before('Before the match'),
  auto('Autonomous'),
  teleop('Teleop'),
  endgame('Endgame'),
  over('Match over');

  final String title;
  const MatchPeriod(this.title);
}

/// The clock of one match (V2.3). The scout presses Start when the match
/// begins; from then on the time decides whether a tap belongs to Autonomous
/// or to Teleop. One tap corrects it when Start was pressed too late or too
/// early.
class MatchTimer {
  final FormTiming timing;

  /// When the match began; a correction moves it (null: not started).
  DateTime? startedAt;

  /// The scout said that Autonomous is still going.
  bool stillAuto;

  MatchTimer(this.timing, {this.startedAt, this.stillAuto = false});

  bool get started => startedAt != null;

  /// Autonomous and the short pause after it: what was shot in its last
  /// second is tapped a moment later.
  Duration get _autoEnd => Duration(seconds: timing.auto + timing.pause);
  Duration get _length => _autoEnd + Duration(seconds: timing.teleop);

  Duration elapsed(DateTime now) =>
      started ? now.difference(startedAt!) : Duration.zero;

  MatchPeriod periodAt(DateTime now) {
    if (!started) return MatchPeriod.before;
    final time = elapsed(now);
    if (stillAuto || time < _autoEnd) return MatchPeriod.auto;
    if (time >= _length) return MatchPeriod.over;
    return time >= _length - Duration(seconds: timing.endgame)
        ? MatchPeriod.endgame
        : MatchPeriod.teleop;
  }

  /// Autonomous is over and Teleop did not start yet.
  bool inPause(DateTime now) =>
      started &&
      !stillAuto &&
      elapsed(now) >= Duration(seconds: timing.auto) &&
      elapsed(now) < _autoEnd;

  /// The number on the field's timer. FTC's counts the [wholeMatch].
  Duration shown(DateTime now, {required bool wholeMatch}) => fieldClock(
        elapsed(now),
        auto: timing.auto,
        pause: timing.pause,
        teleop: timing.teleop,
        wholeMatch: wholeMatch,
      );

  /// Whether "Teleop starts now" can still correct the clock.
  bool canSetTeleop(DateTime now) =>
      started && elapsed(now) < _autoEnd + const Duration(seconds: 15);

  /// The part of a counter that a tap now belongs to.
  String partAt(DateTime now) => switch (periodAt(now)) {
        MatchPeriod.before || MatchPeriod.auto => autoPeriod,
        _ => teleopPeriod,
      };

  /// The time left in Autonomous, and after it in the match.
  Duration left(DateTime now) {
    final end = switch (periodAt(now)) {
      MatchPeriod.before || MatchPeriod.auto => Duration(seconds: timing.auto),
      _ => _length,
    };
    final left = end - elapsed(now);
    return left.isNegative ? Duration.zero : left;
  }

  void start(DateTime now) {
    startedAt = now;
    stillAuto = false;
  }

  /// Start was pressed late: Teleop begins now.
  void teleopStarted(DateTime now) {
    startedAt = now.subtract(_autoEnd);
    stillAuto = false;
  }

  /// Start was pressed early: Autonomous goes on until [teleopStarted].
  void backToAuto() => stillAuto = true;

  /// "Still Autonomous" is offered only at the beginning of Teleop.
  bool canGoBack(DateTime now) =>
      periodAt(now) == MatchPeriod.teleop &&
      elapsed(now) < _autoEnd + const Duration(seconds: 20);

  Map<String, dynamic> toJson() => {
        if (started) 'startedAt': startedAt!.toIso8601String(),
        if (stillAuto) 'stillAuto': true,
      };

  factory MatchTimer.fromJson(FormTiming timing, Map<String, dynamic> json) =>
      MatchTimer(
        timing,
        startedAt: DateTime.tryParse('${json['startedAt']}'),
        stillAuto: json['stillAuto'] == true,
      );

  /// "2:20", "0:05".
  static String format(Duration d) {
    final seconds = (d.inMilliseconds / 1000).ceil();
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}
