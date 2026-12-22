import 'dart:math';
import '../models/scouting_entry.dart';
import '../models/scouting_form_config.dart';
import '../models/super_scouting_entry.dart';
import '../models/team_model.dart';

/// One scouted match of a robot: the median of its forms.
class TeamMatchNumbers {
  final String level;
  final int set;
  final int number;

  /// The forms the scouts sent for this robot in this match.
  final List<ScoutingEntry> entries;
  int get forms => entries.length;
  final double autoFuel;
  final double teleopFuel;
  final double delivered;
  final bool autoClimbed;
  final String climbLevel; // '' = did not climb
  final bool playedDefense;
  final bool facedDefense;
  final double points;

  const TeamMatchNumbers({
    required this.level,
    required this.set,
    required this.number,
    required this.entries,
    required this.autoFuel,
    required this.teleopFuel,
    required this.delivered,
    required this.autoClimbed,
    required this.climbLevel,
    required this.playedDefense,
    required this.facedDefense,
    required this.points,
  });

  static const _levels = ['pm', 'qm', 'ef', 'qf', 'sf', 'f'];

  /// The order the matches are played in.
  static int inOrder(TeamMatchNumbers a, TeamMatchNumbers b) {
    final level = _levels.indexOf(a.level).compareTo(_levels.indexOf(b.level));
    if (level != 0) return level;
    final set = a.set.compareTo(b.set);
    return set != 0 ? set : a.number.compareTo(b.number);
  }
}

class TeamStandingSummary {
  final int teamNum;
  final String teamName;
  final String logoUrl;
  final int matchesScouted;
  final int superReportsCount;

  /// Averages per match form (V1.4.7, from the form with one Teleop step).
  final double avgAutoFuel;
  final double avgTeleopFuel;
  final double avgDelivered;

  /// Share of the forms (0..1).
  final double autoClimbRate;
  final double climbRate;

  /// The Endgame climb level seen most ('' when it never climbed).
  final String commonClimbLevel;

  /// 1..5 averages over the forms that rated it (0 = never rated).
  final double avgDriver;
  final double defenseRate;
  final double avgDefense;
  final double facedDefenseRate;
  final double avgHandling;

  /// Share of the forms in which it collected from each place
  /// ([ScoutingFormConfig.collectSources]).
  final Map<String, double> collectRates;

  final double estimatedBps;
  final double estimatedMissPercent;

  /// Estimated points per match: fuel scored, an Autonomous climb (15) and
  /// the Endgame climb (L1 10, L2 20, L3 30).
  final double compositeRating;
  final List<SuperScoutingEntry> superEntries;

  /// Every scouted match, in the order they were played.
  final List<TeamMatchNumbers> matches;

  const TeamStandingSummary({
    required this.teamNum,
    required this.teamName,
    required this.logoUrl,
    required this.matchesScouted,
    required this.superReportsCount,
    required this.avgAutoFuel,
    required this.avgTeleopFuel,
    required this.avgDelivered,
    required this.autoClimbRate,
    required this.climbRate,
    required this.commonClimbLevel,
    required this.avgDriver,
    required this.defenseRate,
    required this.avgDefense,
    required this.facedDefenseRate,
    required this.avgHandling,
    required this.collectRates,
    required this.estimatedBps,
    required this.estimatedMissPercent,
    required this.compositeRating,
    required this.superEntries,
    this.matches = const [],
  });
}

/// What one match form says, in the terms of the current form (V1.4.7).
/// Forms from before the V4 form use their older number columns.
class FormFacts {
  final double autoFuel;
  final double teleopFuel;
  final double delivered;
  final bool autoClimbed;
  final String climbLevel; // '' = did not climb in the Endgame
  final int driver; // 1..5, 0 = not rated
  final bool playedDefense;
  final int defense; // 1..5, 0 = no defense
  final bool facedDefense;
  final int handling; // 1..5, 0 = did not face defense
  final Set<String> collectedFrom;

  const FormFacts({
    required this.autoFuel,
    required this.teleopFuel,
    required this.delivered,
    required this.autoClimbed,
    required this.climbLevel,
    required this.driver,
    required this.playedDefense,
    required this.defense,
    required this.facedDefense,
    required this.handling,
    required this.collectedFrom,
  });

  static const Map<String, int> climbPoints = {'L1': 10, 'L2': 20, 'L3': 30};
  static const int autoClimbPoints = 15;

  double get points =>
      autoFuel +
      teleopFuel +
      (autoClimbed ? autoClimbPoints : 0) +
      (climbPoints[climbLevel] ?? 0);

  factory FormFacts.of(ScoutingEntry e) {
    final v = e.v4?.asCombined();
    if (v == null) {
      final driver = (e.driverSkill / 2).round().clamp(0, 5);
      return FormFacts(
        autoFuel: e.estimatedFuelValue(e.autoShoot),
        teleopFuel: e.estimatedFuelValue(e.teleopShoot),
        delivered: 0,
        autoClimbed: false,
        climbLevel: '',
        driver: driver,
        playedDefense: e.doingDefence > 0,
        defense:
            e.doingDefence > 0 ? (e.doingDefence / 2).round().clamp(1, 5) : 0,
        facedDefense: false,
        handling: 0,
        collectedFrom: const {},
      );
    }
    final active = v.teleopActive;
    return FormFacts(
      autoFuel: v.autoBallsShot.toDouble(),
      teleopFuel: v.teleopBallsShot.toDouble(),
      delivered: v.teleopBallsDelivered.toDouble(),
      autoClimbed: v.auto.moved && v.auto.climbed,
      climbLevel: v.endgameClimbLevel,
      driver: v.driverSkill,
      playedDefense: v.playedDefense,
      defense: v.defenseRating,
      facedDefense: v.facedDefense,
      handling: v.defenseResilience,
      collectedFrom: {
        if (v.auto.moved && v.auto.collected) ...v.auto.collectSources,
        ...active.collectSources,
      },
    );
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
  static List<TeamStandingSummary> computeTeamStandings({
    required CompetitionInfo competition,
    required List<ScoutingEntry> scoutingEntries,
    required List<SuperScoutingEntry> superEntries,
  }) {
    final compScouting = scoutingEntries
        .where((e) => e.competition == competition.id && !e.isPractice)
        .toList();
    final compSuper = superEntries
        .where((e) => e.competition == competition.id && !e.isPractice)
        .toList();

    final Map<int, TeamInfo> catalog = {
      for (final t in competition.teams) t.number: t
    };
    final allTeams = <int>{...compScouting.map((e) => e.teamNum)};

    final summaries = <TeamStandingSummary>[];

    for (final teamNum in allTeams) {
      final info = catalog[teamNum] ?? TeamInfo.unlisted(teamNum);
      final rows = compScouting.where((e) => e.teamNum == teamNum).toList();
      final supers = compSuper.where((e) => e.teamNum == teamNum).toList();

      // The forms of each match of this robot.
      final byMatch = <(String, int, int), List<(ScoutingEntry, FormFacts)>>{};
      for (final e in rows) {
        byMatch.putIfAbsent((e.matchLevel, e.matchSet, e.matchNum),
            () => []).add((e, FormFacts.of(e)));
      }
      final matches = [
        for (final m in byMatch.values) [for (final (_, facts) in m) facts],
      ];
      double meanOf(List<double> v) =>
          v.isEmpty ? 0.0 : v.reduce((a, b) => a + b) / v.length;
      double avg(num Function(FormFacts) f) =>
          meanOf([for (final m in matches) _median(m.map(f))]);
      double rate(bool Function(FormFacts) f) => avg((x) => f(x) ? 1 : 0);
      // A 1..5 rating: the median of the forms that gave one in each match,
      // averaged over the matches that have one.
      double rated(int Function(FormFacts) f) => meanOf([
            for (final m in matches)
              if (m.any((x) => f(x) > 0)) _median(m.map(f).where((v) => v > 0)),
          ]);

      final levels = <String, int>{};
      for (final m in matches) {
        final level = _mostCommon(m.map((f) => f.climbLevel));
        if (level.isNotEmpty) levels[level] = (levels[level] ?? 0) + 1;
      }
      final commonLevel = _mostCommon(
        levels.entries.expand((e) => List.filled(e.value, e.key)),
      );

      // Shown next to the Super Scouting reports only (not in the rating).
      final estBps = meanOf(
          supers.map((s) => _firstNumber(s.bps)).whereType<double>().toList());
      final estMiss = meanOf(supers
          .map((s) => _firstNumber(s.missPercent))
          .whereType<double>()
          .toList());

      summaries.add(TeamStandingSummary(
        teamNum: teamNum,
        teamName: info.name,
        logoUrl: info.logoUrl,
        matchesScouted: matches.length,
        superReportsCount: supers.length,
        avgAutoFuel: avg((f) => f.autoFuel),
        avgTeleopFuel: avg((f) => f.teleopFuel),
        avgDelivered: avg((f) => f.delivered),
        autoClimbRate: rate((f) => f.autoClimbed),
        climbRate: rate((f) => f.climbLevel.isNotEmpty),
        commonClimbLevel: commonLevel,
        avgDriver: rated((f) => f.driver),
        defenseRate: rate((f) => f.playedDefense),
        avgDefense: rated((f) => f.defense),
        facedDefenseRate: rate((f) => f.facedDefense),
        avgHandling: rated((f) => f.handling),
        collectRates: {
          for (final source in ScoutingFormConfig.collectSources)
            source: rate((f) => f.collectedFrom.contains(source)),
        },
        estimatedBps: estBps,
        estimatedMissPercent: estMiss,
        compositeRating: max(0.0, avg((f) => f.points)),
        superEntries: supers, // already newest-first
        matches: [
          for (final (i, MapEntry(key: (level, set, number), :value))
              in byMatch.entries.indexed)
            if (matches[i] case final forms)
              TeamMatchNumbers(
                level: level,
                set: set,
                number: number,
                entries: [for (final (entry, _) in value) entry],
                autoFuel: _median(forms.map((f) => f.autoFuel)),
                teleopFuel: _median(forms.map((f) => f.teleopFuel)),
                delivered: _median(forms.map((f) => f.delivered)),
                // Yes when at least half of the scouts saw it.
                autoClimbed:
                    _median(forms.map((f) => f.autoClimbed ? 1 : 0)) > 0,
                climbLevel: _mostCommon(forms.map((f) => f.climbLevel)),
                playedDefense:
                    _median(forms.map((f) => f.playedDefense ? 1 : 0)) > 0,
                facedDefense:
                    _median(forms.map((f) => f.facedDefense ? 1 : 0)) > 0,
                points: max(0.0, _median(forms.map((f) => f.points))),
              ),
        ]..sort(TeamMatchNumbers.inOrder),
      ));
    }

    summaries.sort((a, b) => b.compositeRating.compareTo(a.compositeRating));
    return summaries;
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

      double? accuracy;
      var peerVerified = 0;

      if (mine.isEmpty) {
        // Super-scouting only: completeness of the 12 qualitative fields.
        var total = 0.0;
        for (final s in mySuper) {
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
      final speedScore =
          (100.0 - ((avgDuration - 120.0).abs() * 0.25)).clamp(40.0, 100.0);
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

  /// The most common value; a tie goes to the highest (L3 over L2 over '').
  static String _mostCommon(Iterable<String> values) {
    final counts = <String, int>{};
    for (final v in values) {
      counts[v] = (counts[v] ?? 0) + 1;
    }
    if (counts.isEmpty) return '';
    return (counts.entries.toList()
          ..sort((a, b) => b.value != a.value
              ? b.value.compareTo(a.value)
              : b.key.compareTo(a.key)))
        .first
        .key;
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

  static double? _firstNumber(String text) {
    final m = RegExp(r'(\d+(\.\d+)?)').firstMatch(text);
    return m == null ? null : double.tryParse(m.group(1)!);
  }
}
