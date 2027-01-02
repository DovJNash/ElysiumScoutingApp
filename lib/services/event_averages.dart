import '../models/form_file.dart';
import '../models/old_forms.dart';
import '../widgets/team_numbers_view.dart' show TeamMetric;
import 'analytics_service.dart';

/// The averages that stand next to a number (V3.2). They are only shown and
/// never saved in a form. Practice matches are not in the numbers of a team,
/// so they are not here either.

/// The average of the teams at the event. Every team counts once; a team
/// without a value is left out.
double? eventAverage(List<TeamStandingSummary> event, TeamMetric metric) =>
    averageOf([for (final t in event) metric.valueOf(t)]);

/// [metric] in the worst and in the best match of the team (null: no match
/// says anything about it).
(double, double)? matchRange(TeamStandingSummary team, TeamMetric metric) {
  final known = [
    for (final m in team.matches)
      if (metric.inMatch(m) case final v?) v,
  ]..sort();
  return known.isEmpty ? null : (known.first, known.last);
}

/// The average of the team for a number or a rating of its form, or for one
/// [period] of it. null with fewer than two forms.
double? teamAverage(TeamStandingSummary team, FormQuestion q,
        [String? period]) =>
    TeamAverages.of(team).average(q, period);

/// The averages of one team, for the answers of a form.
class TeamAverages {
  /// The forms of each match.
  final List<List<FormAnswers>> matches;
  const TeamAverages(this.matches);

  factory TeamAverages.of(TeamStandingSummary team) => TeamAverages([
        for (final m in team.matches)
          [for (final e in m.entries) answersOf(e, form: team.form)],
      ]);

  /// null with fewer than two forms.
  double? average(FormQuestion q, [String? period]) =>
      matches.fold<int>(0, (sum, forms) => sum + forms.length) < 2
          ? null
          : averageAnswer(matches, q, period);

  /// In how many matches somebody answered it.
  int seen(FormQuestion q) =>
      matches.where((forms) => averageAnswer([forms], q) != null).length;
}

/// The average answer to a number or a rating. Several forms of one match
/// count as one, with the middle of their answers.
double? averageAnswer(Iterable<List<FormAnswers>> matches, FormQuestion q,
    [String? period]) {
  final style = switch (q.kind) {
    QuestionKind.counter || QuestionKind.number => NumberStyle.amount,
    QuestionKind.rating => NumberStyle.rating,
    _ => null,
  };
  if (style == null) return null;
  final number = FormNumber(q.key, q, style, period: period);
  return averageOf([
    for (final forms in matches)
      middleOf([for (final answers in forms) number.of(answers)]),
  ]);
}

/// The average of what is known (null: nothing is).
double? averageOf(Iterable<double?> values) {
  final known = values.whereType<double>().toList();
  return known.isEmpty ? null : known.reduce((a, b) => a + b) / known.length;
}

/// The median of what is known.
double? middleOf(Iterable<double?> values) {
  final known = values.whereType<double>().toList()..sort();
  if (known.isEmpty) return null;
  final mid = known.length ~/ 2;
  return known.length.isOdd ? known[mid] : (known[mid - 1] + known[mid]) / 2;
}
