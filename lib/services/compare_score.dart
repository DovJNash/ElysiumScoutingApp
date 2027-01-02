import 'dart:math';

import '../widgets/team_numbers_view.dart' show TeamMetric;
import 'analytics_service.dart';

/// A team in Compare, by the criteria a person chose.
typedef CompareResult = ({
  TeamStandingSummary team,

  /// From 0 to 100 (null: no criterion has a number for it).
  double? score,

  /// 1 is the best. Equal teams share a place; null without a score.
  int? place,

  /// The criteria nobody saw for this team. They are not in its score.
  List<TeamMetric> missing,
});

/// The score of [teams], best first (V3.2). Every criterion is placed between
/// the lowest and the highest team at the [event]. The first of n criteria
/// counts n times and the last one once.
List<CompareResult> compareTeams({
  required List<TeamStandingSummary> teams,
  required List<TeamStandingSummary> event,
  required List<TeamMetric> criteria,
}) {
  final ranges = {
    for (final c in criteria)
      c: [
        for (final t in event)
          if (c.valueOf(t) case final v?) v,
      ],
  };

  double part(TeamMetric c, double value) {
    final all = ranges[c]!;
    if (all.isEmpty) return 1;
    final low = all.reduce(min), high = all.reduce(max);
    return high <= low ? 1 : ((value - low) / (high - low)).clamp(0.0, 1.0);
  }

  final scored = [
    for (final t in teams)
      () {
        var sum = 0.0, weights = 0;
        final missing = <TeamMetric>[];
        for (final (i, c) in criteria.indexed) {
          final value = c.valueOf(t);
          if (value == null) {
            missing.add(c);
            continue;
          }
          final weight = criteria.length - i;
          sum += part(c, value) * weight;
          weights += weight;
        }
        return (
          team: t,
          score: weights == 0 ? null : sum / weights * 100,
          missing: missing,
        );
      }(),
  ];

  // Counted in a different order, the same score can differ by a hair.
  bool better(double? a, double? b) => a != null && b != null && a > b + 1e-6;
  return [
    for (final r in scored)
      (
        team: r.team,
        score: r.score,
        place: r.score == null
            ? null
            : 1 + scored.where((o) => better(o.score, r.score)).length,
        missing: r.missing,
      ),
  ]..sort((a, b) {
      final place = (a.place ?? 1 << 30).compareTo(b.place ?? 1 << 30);
      return place != 0 ? place : a.team.teamNum.compareTo(b.team.teamNum);
    });
}
