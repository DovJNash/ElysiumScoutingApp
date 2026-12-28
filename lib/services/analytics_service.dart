import 'dart:math';

import '../models/form_file.dart';
import '../models/old_forms.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../models/team_model.dart';
import 'form_library.dart';

/// One scouted match of a robot: the median of its forms.
class TeamMatchNumbers {
  final String level;
  final int set;
  final int number;

  /// The forms the scouts sent for this robot in this match.
  final List<ScoutingEntry> entries;
  int get forms => entries.length;

  /// The numbers of the form, by [FormNumber.id] (null: nobody saw it).
  final Map<String, double?> values;

  /// By question: whether the robot did it (climbed, played defense), as the
  /// median of 0 and 1. Not here when nobody saw it.
  final Map<String, double> done;

  /// By question: the answer most of its scouts chose ('' = did not).
  final Map<String, String> picked;

  /// null when nobody saw anything that gives points.
  final double? points;

  const TeamMatchNumbers({
    required this.level,
    required this.set,
    required this.number,
    required this.entries,
    required this.values,
    required this.done,
    required this.picked,
    required this.points,
  });

  /// Yes when at least half of its scouts saw it.
  bool did(String key) => (done[key] ?? 0) > 0;

  static const _levels = ['pm', 'qm', 'ef', 'qf', 'sf', 'f'];

  /// The order the matches are played in.
  static int inOrder(TeamMatchNumbers a, TeamMatchNumbers b) {
    final level = _levels.indexOf(a.level).compareTo(_levels.indexOf(b.level));
    if (level != 0) return level;
    final set = a.set.compareTo(b.set);
    return set != 0 ? set : a.number.compareTo(b.number);
  }
}

/// How much a robot's points change from match to match.
enum Consistency {
  unknown('Too few matches to tell'),
  steady('Steady'),
  varies('Varies'),
  changing('Changes a lot');

  final String label;
  const Consistency(this.label);
}

class TeamStandingSummary {
  final int teamNum;
  final String teamName;
  final String logoUrl;
  final int superReportsCount;
  final List<SuperScoutingEntry> superEntries;

  /// The questions the numbers are about.
  final FormFile form;

  /// Averages of the scouted matches, by [FormNumber.id]. null when the
  /// forms say nothing about it.
  final Map<String, double?> averages;

  /// By question: the share (0..1) of its matches in which it did it.
  final Map<String, double> rates;

  /// By question: the answer seen most, without "did not" ('' = never).
  final Map<String, String> common;

  /// Questions with several answers: the share of its matches by answer.
  final Map<String, Map<String, double>> shares;

  /// Estimated points per match, from the points of the form's questions.
  final double compositeRating;

  /// Every scouted match, in the order they were played.
  final List<TeamMatchNumbers> matches;
  int get matchesScouted => matches.length;

  const TeamStandingSummary({
    required this.teamNum,
    required this.teamName,
    required this.logoUrl,
    this.superReportsCount = 0,
    this.superEntries = const [],
    required this.form,
    this.averages = const {},
    this.rates = const {},
    this.common = const {},
    this.shares = const {},
    this.compositeRating = 0,
    this.matches = const [],
  });

  // What every game has, by what the question is about.

  double? _average(QuestionTopic topic, [String? period]) {
    final q = form.about(topic);
    if (q == null) return null;
    return averages[period != null && q.split ? '${q.key}.$period' : q.key];
  }

  double _rate(QuestionTopic topic) => rates[form.about(topic)?.key] ?? 0;

  double get avgAutoFuel => _average(QuestionTopic.scoring, autoPeriod) ?? 0;
  double get avgTeleopFuel =>
      _average(QuestionTopic.scoring, teleopPeriod) ?? 0;
  double get avgDelivered => _average(QuestionTopic.delivery) ?? 0;
  double get autoClimbRate => _rate(QuestionTopic.autoClimb);
  double get climbRate => _rate(QuestionTopic.climb);

  /// The climb seen most ('' when it never climbed).
  String get commonClimbLevel =>
      common[form.about(QuestionTopic.climb)?.key] ?? '';

  /// 1..5 over the matches that rated it (0 = never rated).
  double get avgDriver => _average(QuestionTopic.driving) ?? 0;
  double get defenseRate => _rate(QuestionTopic.defense);
  double get avgDefense => _average(QuestionTopic.defense) ?? 0;
  double get facedDefenseRate => _rate(QuestionTopic.handling);
  double get avgHandling => _average(QuestionTopic.handling) ?? 0;
  Map<String, double> get collectRates =>
      shares[form.about(QuestionTopic.collect)?.key] ?? const {};

  List<double> get _points => [
        for (final m in matches)
          if (m.points case final p?) p,
      ];

  /// The points of its worst and its best match (null: nothing scouted).
  (double, double)? get pointsRange {
    final p = _points;
    return p.isEmpty ? null : (p.reduce(min), p.reduce(max));
  }

  Consistency get consistency {
    final p = _points;
    if (p.length < 3) return Consistency.unknown;
    final mean = p.reduce((a, b) => a + b) / p.length;
    if (mean <= 0) return Consistency.steady;
    final spread = sqrt(
      p.fold<double>(0, (sum, v) => sum + (v - mean) * (v - mean)) / p.length,
    );
    return switch (spread / mean) {
      < 0.2 => Consistency.steady,
      < 0.45 => Consistency.varies,
      _ => Consistency.changing,
    };
  }
}

/// What one match form says, whatever version of the app sent it.
class FormFacts {
  final FormFile form;
  final FormAnswers answers;
  const FormFacts(this.form, this.answers);

  factory FormFacts.of(ScoutingEntry entry, {FormFile form = oldMatchForm}) =>
      FormFacts(form, answersOf(entry, form: form));

  Map<String, double?> get pointParts => form.pointParts(answers);

  /// The estimated points; what was not seen counts as nothing.
  double get points =>
      pointParts.values.fold(0, (sum, points) => sum + (points ?? 0));

  Set<String> get collectedFrom {
    final q = form.about(QuestionTopic.collect);
    if (q == null) return const {};
    return {
      for (final place in answers.list(q.key))
        if (!(q.option(place)?.none ?? false)) place,
    };
  }
}

class ScoutPerformanceSummary {
  final String scouterId;
  final String scouterName;
  final int sessionCount;

  /// null = nobody else scouted the same team, so accuracy cannot be judged yet.
  final double? accuracyPercent;
  final double avgDurationSeconds;
  final double performanceScore;
  final int peerVerifiedMatches;

  const ScoutPerformanceSummary({
    required this.scouterId,
    required this.scouterName,
    required this.sessionCount,
    required this.accuracyPercent,
    required this.avgDurationSeconds,
    required this.performanceScore,
    required this.peerVerifiedMatches,
  });
}

class AnalyticsService {
  /// Team averages and ratings, from the match forms only (Super Scouting
  /// reports are kept with each team to be read one by one, but do not
  /// change any number). Only teams with at least one match form are listed.
  ///
  /// V2.2.1: when several scouts scouted the same robot in the same match,
  /// that match counts once, with the median of their answers (a yes/no
  /// answer is the share of yes). The team's numbers are the average of its
  /// matches, so one careless form cannot move them much, and a robot
  /// scouted by five people counts as much as one scouted by one.
  ///
  /// V2.3: the numbers come from [form] (the match form of the season). An
  /// answer that is empty or "Didn't see" changes no number.
  static List<TeamStandingSummary> computeTeamStandings({
    required CompetitionInfo competition,
    required List<ScoutingEntry> scoutingEntries,
    required List<SuperScoutingEntry> superEntries,
    FormFile? form,
  }) {
    final asked = form ?? FormLibrary.instance.dataForm(competition.id);
    final catalog = {for (final t in competition.teams) t.number: t};
    final byTeam = <int, List<ScoutingEntry>>{};
    for (final e in scoutingEntries) {
      if (e.competition != competition.id || e.isPractice) continue;
      byTeam.putIfAbsent(e.teamNum, () => []).add(e);
    }
    final supers = <int, List<SuperScoutingEntry>>{};
    for (final e in superEntries) {
      if (e.competition != competition.id || e.isPractice) continue;
      supers.putIfAbsent(e.teamNum, () => []).add(e);
    }
    return [
      for (final MapEntry(key: team, value: entries) in byTeam.entries)
        _summary(
          catalog[team] ?? TeamInfo.unlisted(team),
          entries,
          supers[team] ?? const [], // already newest-first
          asked,
        ),
    ]..sort((a, b) => b.compositeRating.compareTo(a.compositeRating));
  }

  static TeamStandingSummary _summary(
    TeamInfo team,
    List<ScoutingEntry> entries,
    List<SuperScoutingEntry> supers,
    FormFile form,
  ) {
    // The forms of each match of this robot.
    final byMatch = <(String, int, int), List<FormFacts>>{};
    final entriesOf = <(String, int, int), List<ScoutingEntry>>{};
    for (final e in entries) {
      final key = (e.matchLevel, e.matchSet, e.matchNum);
      byMatch.putIfAbsent(key, () => []).add(FormFacts.of(e, form: form));
      entriesOf.putIfAbsent(key, () => []).add(e);
    }

    /// The median of the forms of a match that say something (null: none).
    double? middle(List<FormFacts> forms, num? Function(FormFacts) f) {
      final known = [
        for (final x in forms)
          if (f(x) case final v?) v,
      ];
      return known.isEmpty ? null : _median(known);
    }

    double? mean(Iterable<double?> values) {
      final known = values.whereType<double>().toList();
      return known.isEmpty
          ? null
          : known.reduce((a, b) => a + b) / known.length;
    }

    /// The average over the matches that say something.
    double? average(num? Function(FormFacts) f) =>
        mean([for (final forms in byMatch.values) middle(forms, f)]);

    final numbers = form.numbers;
    int? did(FormQuestion q, FormFacts f) => switch (q.did(f.answers)) {
          null => null,
          final did => did ? 1 : 0,
        };

    // Points a scout did not see count as what the robot usually gets there,
    // so "Didn't see" does not look like a worse robot.
    final usual = {
      for (final q in form.questions)
        if (q.scores) q.key: average((f) => f.pointParts[q.key]) ?? 0,
    };
    double? total(FormFacts f) {
      final parts = f.pointParts;
      if (parts.values.every((p) => p == null)) return null;
      return parts.entries
          .fold<double>(0, (sum, p) => sum + (p.value ?? usual[p.key] ?? 0));
    }

    final matches = [
      for (final MapEntry(key: (level, set, number), value: forms)
          in byMatch.entries)
        TeamMatchNumbers(
          level: level,
          set: set,
          number: number,
          entries: entriesOf[(level, set, number)]!,
          values: {
            for (final n in numbers)
              n.id: middle(forms, (f) => n.of(f.answers)),
          },
          done: {
            for (final q in form.questions)
              if (middle(forms, (f) => did(q, f)) case final share?)
                q.key: share,
          },
          picked: {
            for (final q in form.questions)
              if (q.kind == QuestionKind.choice || q.kind == QuestionKind.field)
                q.key: _mostPicked(q, [
                  for (final f in forms)
                    if (f.answers.has(q.key)) f.answers.textOf(q.key),
                ])
              else if (q.kind == QuestionKind.robot)
                q.key: [
                  for (final f in forms)
                    if (f.answers.has(q.key)) f.answers.textOf(q.key),
                ].firstOrNull ??
                    '',
          },
          points: switch (middle(forms, total)) {
            null => null,
            final p => max(0.0, p),
          },
        ),
    ];

    return TeamStandingSummary(
      teamNum: team.number,
      teamName: team.name,
      logoUrl: team.logoUrl,
      superReportsCount: supers.length,
      superEntries: supers,
      form: form,
      averages: {
        for (final n in numbers) n.id: average((f) => n.of(f.answers))
      },
      rates: {
        for (final q in form.questions)
          if (average((f) => did(q, f)) case final share?) q.key: share,
      },
      common: {
        for (final q in form.questions)
          if (q.kind == QuestionKind.choice || q.kind == QuestionKind.field)
            q.key: _mostPicked(q, [
              for (final m in matches)
                if (m.picked[q.key]!.isNotEmpty) m.picked[q.key]!,
            ]),
      },
      shares: {
        for (final q in form.questions)
          if (q.kind == QuestionKind.multi)
            q.key: {
              for (final o in q.options)
                if (!o.none)
                  o.value: average((f) => !f.answers.has(q.key)
                          ? null
                          : f.answers.list(q.key).contains(o.value)
                              ? 1
                              : 0) ??
                      0,
            },
      },
      compositeRating: max(0.0, mean([for (final m in matches) m.points]) ?? 0),
      matches: matches..sort(TeamMatchNumbers.inOrder),
    );
  }

  /// The answer chosen most, '' for "did not". A tie goes to the later
  /// answer of the question (L3 over L2 over "Did not climb").
  static String _mostPicked(FormQuestion q, List<String> values) {
    final counts = <String, int>{};
    for (final v in values) {
      final none = q.option(v)?.none ?? false;
      counts.update(none ? '' : v, (n) => n + 1, ifAbsent: () => 1);
    }
    if (counts.isEmpty) return '';
    int place(String v) => q.options.indexWhere((o) => o.value == v);
    return (counts.entries.toList()
          ..sort((a, b) => b.value != a.value
              ? b.value.compareTo(a.value)
              : place(b.key).compareTo(place(a.key))))
        .first
        .key;
  }

  /// Leader ranking = Accuracy 55% + Volume 25% + Speed 20%.
  ///
  /// Accuracy: each form is compared with the MEDIAN of the OTHER scouters who
  /// scouted the same (match, team). If nobody else scouted that match, the
  /// median of the other scouters' forms for that team in the event is used.
  /// A form with no outside reference is simply not judged (it can no longer
  /// score a free 100% by being compared with itself).
  static List<ScoutPerformanceSummary> computeScoutLeaderboard({
    required String competitionId,
    required List<ScoutingEntry> scoutingEntries,
    required List<SuperScoutingEntry> superEntries,
  }) {
    final asked = FormLibrary.instance.dataForm(competitionId, own: false);
    final compScouting = scoutingEntries
        .where((e) => e.competition == competitionId && !e.isPractice)
        .toList();
    final compSuper = superEntries
        .where((e) => e.competition == competitionId && !e.isPractice)
        .toList();

    final matchGroups = <String, List<ScoutingEntry>>{};
    final teamGroups = <int, List<ScoutingEntry>>{};
    for (final e in compScouting) {
      matchGroups
          .putIfAbsent(
              '${e.matchLevel}_${e.matchSet}_${e.matchNum}_${e.teamNum}',
              () => [])
          .add(e);
      teamGroups.putIfAbsent(e.teamNum, () => []).add(e);
    }

    final names = <String, String>{};
    for (final e in compScouting) {
      names[e.scouterId] = e.scouterName;
    }
    for (final e in compSuper) {
      names[e.scouterId] = e.scouterName;
    }
    // Forms of deleted accounts belong to nobody (V3.1).
    names.removeWhere((id, _) => id.startsWith('deleted:'));

    final results = <ScoutPerformanceSummary>[];

    for (final n in names.entries) {
      final sId = n.key;
      final mine = compScouting.where((e) => e.scouterId == sId).toList();
      final mySuper = compSuper.where((e) => e.scouterId == sId).toList();
      final sessions = mine.length + mySuper.length;
      if (sessions == 0) continue;

      final durations = [
        ...mine.map((e) => e.durationSeconds),
        ...mySuper.map((e) => e.durationSeconds),
      ];
      final avgDuration = durations.reduce((a, b) => a + b) / durations.length;
      // How far from the usual time. The V2.3 match form is open during the
      // whole match, and is finished about a minute after it.
      final offBy = [
            for (final e in mine)
              e.durationSeconds -
                  (e.form.isEmpty ? 120 : asked.timing.total + 60),
            for (final e in mySuper) e.durationSeconds - 120,
          ].fold<int>(0, (sum, s) => sum + s) /
          durations.length;

      double? accuracy;
      var peerVerified = 0;

      if (mine.isEmpty) {
        // Super-scouting only: completeness of the 12 qualitative fields.
        var total = 0.0;
        for (final s in mySuper) {
          final report =
              s.form.isEmpty ? null : FormLibrary.instance.formOf(s.form);
          if (report != null) {
            final answers = s.form.read();
            final questions = report.asked(answers);
            final done = questions.where((q) => answers.isDone(q.key)).length;
            total += questions.isEmpty ? 100 : done / questions.length * 100.0;
            continue;
          }
          final filled = [
            s.auto,
            s.bps,
            s.shootingLimits,
            s.missPercent,
            s.intakeSpeed,
            s.robotCap,
            s.robotLimits,
            s.driverSkills,
            s.penalties,
            s.bumpSpeed,
            s.driverTechnique,
            s.defenceStyle,
          ].where((f) => f.trim().isNotEmpty).length;
          total += filled / 12.0 * 100.0;
        }
        accuracy = total / mySuper.length;
      } else {
        var sum = 0.0;
        var judged = 0;
        for (final sub in mine) {
          final samematch = (matchGroups[
                      '${sub.matchLevel}_${sub.matchSet}_${sub.matchNum}_${sub.teamNum}'] ??
                  [])
              .where((e) => e.scouterId != sId)
              .toList();
          List<ScoutingEntry> ref = samematch;
          if (samematch.isNotEmpty) {
            peerVerified++;
          } else {
            ref = (teamGroups[sub.teamNum] ?? [])
                .where((e) => e.scouterId != sId)
                .toList();
          }
          if (ref.isEmpty) continue;

          if (sub.form.isNotEmpty) {
            final off = difference(sub, ref, asked);
            if (off == null) continue;
            sum += 100.0 * (1.0 - off);
            judged++;
            continue;
          }

          double err(int actual, Iterable<int> vals, double floor) =>
              _normalizedError(actual.toDouble(), _median(vals), floor);
          double fuelErr(
            int actual,
            int Function(ScoutingEntry) select,
            double floor,
          ) =>
              _normalizedError(
                sub.estimatedFuelValue(actual),
                _median(
                  ref.map((entry) => entry.estimatedFuelValue(select(entry))),
                ),
                floor,
              );

          final meanErr = (fuelErr(sub.autoShoot, (e) => e.autoShoot, 10) +
                  fuelErr(sub.autoIntake, (e) => e.autoIntake, 10) +
                  fuelErr(sub.teleopShoot, (e) => e.teleopShoot, 20) +
                  fuelErr(sub.teleopIntake, (e) => e.teleopIntake, 20) +
                  err(sub.driverSkill, ref.map((e) => e.driverSkill), 10) +
                  err(sub.doingDefence, ref.map((e) => e.doingDefence), 10)) /
              6.0;
          sum += (100.0 * (1.0 - meanErr)).clamp(0.0, 100.0);
          judged++;
        }
        accuracy = judged == 0 ? null : sum / judged;
      }

      // Speed = time from opening the form to Submit. Best around one match
      // (~2 min); very rushed or very slow forms score lower.
      final speedScore = (100.0 - (offBy.abs() * 0.25)).clamp(40.0, 100.0);
      final volumeScore = min(100.0, sessions * 12.5);
      final accForScore = accuracy ?? 60.0; // neutral until verifiable

      results.add(ScoutPerformanceSummary(
        scouterId: sId,
        scouterName: n.value,
        sessionCount: sessions,
        accuracyPercent: accuracy,
        avgDurationSeconds: avgDuration,
        performanceScore:
            accForScore * 0.55 + volumeScore * 0.25 + speedScore * 0.20,
        peerVerifiedMatches: peerVerified,
      ));
    }

    results.sort((a, b) => b.performanceScore.compareTo(a.performanceScore));
    return results;
  }

  /// How far a V2.3 form is from the forms of the others, number by number,
  /// whatever the game: from 0 (the same) to 1. Null: nothing to compare.
  static double? difference(
    ScoutingEntry entry,
    List<ScoutingEntry> others,
    FormFile asked,
  ) {
    final mine = answersOf(entry, form: asked);
    final theirs = [for (final e in others) answersOf(e, form: asked)];
    final errors = <double>[];
    for (final number in asked.numbers) {
      final value = number.of(mine);
      final known = [
        for (final other in theirs)
          if (number.of(other) case final v?) v,
      ];
      if (value == null || known.isEmpty) continue;
      errors.add(_normalizedError(
          value,
          _median(known),
          switch (number.style) {
            NumberStyle.amount when number.period == autoPeriod => 10,
            NumberStyle.amount => 20,
            NumberStyle.rating => 5,
            NumberStyle.share => 1,
          }));
    }
    return errors.isEmpty
        ? null
        : errors.reduce((a, b) => a + b) / errors.length;
  }

  static double _median(Iterable<num> values) {
    final sorted = values.map((value) => value.toDouble()).toList()..sort();
    if (sorted.isEmpty) return 0.0;
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid].toDouble();
    return (sorted[mid - 1] + sorted[mid]) / 2.0;
  }

  static double _normalizedError(double actual, double target, double floor) {
    final denom = max(target.abs(), floor);
    return ((actual - target).abs() / denom).clamp(0.0, 1.0);
  }
}
