import 'dart:math';

/// One generated qualification match: three robots per alliance.
///
/// [surrogates] are robots that play this match only to fill an empty slot
/// (FRC "surrogate" appearances). Their result does not count for them, so
/// every team still has exactly [QualsGenerator.matchesPerTeam] counted
/// matches.
class GeneratedQual {
  final int matchNumber;
  final List<int> red;
  final List<int> blue;
  final List<int> surrogates;

  const GeneratedQual({
    required this.matchNumber,
    required this.red,
    required this.blue,
    this.surrogates = const [],
  });

  List<int> get teams => [...red, ...blue];

  Map<String, dynamic> toJson() => {
        'match_number': matchNumber,
        'red': red,
        'blue': blue,
        'surrogates': surrogates,
      };
}

/// Builds a random qualification schedule for a Leader-made competition.
///
/// Rules:
/// * at least [minTeams] teams;
/// * every team plays exactly [matchesPerTeam] counted matches;
/// * 3 vs 3; when `teams * matchesPerTeam` is not a multiple of 6 the last
///   matches get surrogate robots so no alliance is short;
/// * a team never plays two matches in a row when it can be avoided, and the
///   same partners / opponents repeat as little as possible.
///
/// Several random schedules are built and the best scoring one is kept.
class QualsGenerator {
  static const int minTeams = 12;
  static const int matchesPerTeam = 10;
  static const int robotsPerAlliance = 3;
  static const int robotsPerMatch = robotsPerAlliance * 2;

  final Random _random;
  QualsGenerator({Random? random}) : _random = random ?? Random();

  /// Number of matches for [teamCount] teams.
  static int matchCount(int teamCount, {int perTeam = matchesPerTeam}) =>
      (teamCount * perTeam + robotsPerMatch - 1) ~/ robotsPerMatch;

  List<GeneratedQual> generate(
    Iterable<int> teamNumbers, {
    int perTeam = matchesPerTeam,
    int attempts = 60,
  }) {
    final teams = teamNumbers.toSet().toList()..sort();
    if (teams.length < minTeams) {
      throw ArgumentError(
        'At least $minTeams teams are needed to generate qualification '
        'matches (got ${teams.length}).',
      );
    }
    if (perTeam <= 0) throw ArgumentError('perTeam must be positive.');

    List<GeneratedQual>? best;
    var bestScore = double.infinity;
    for (var i = 0; i < attempts; i++) {
      final schedule = _buildOnce(teams, perTeam);
      final score = _score(schedule);
      if (score < bestScore) {
        best = schedule;
        bestScore = score;
        if (score == 0) break;
      }
    }
    return best!;
  }

  List<GeneratedQual> _buildOnce(List<int> teams, int perTeam) {
    final total = matchCount(teams.length, perTeam: perTeam);
    final played = {for (final t in teams) t: 0};
    final last = {for (final t in teams) t: -1000};
    final partners = <String, int>{};
    final opponents = <String, int>{};
    final schedule = <GeneratedQual>[];

    for (var m = 0; m < total; m++) {
      // Teams that still need counted matches, the most "behind" and the
      // longest-rested first; random noise breaks ties so every schedule is
      // different.
      final noise = {for (final t in teams) t: _random.nextDouble()};
      int byNeed(int a, int b) {
        final count = played[a]!.compareTo(played[b]!);
        if (count != 0) return count;
        final restA = (m - last[a]!) >= 2 ? 0 : 1;
        final restB = (m - last[b]!) >= 2 ? 0 : 1;
        if (restA != restB) return restA.compareTo(restB);
        final gap = last[a]!.compareTo(last[b]!);
        if (gap != 0 && _random.nextDouble() < 0.5) return gap;
        return noise[a]!.compareTo(noise[b]!);
      }

      final needing = teams.where((t) => played[t]! < perTeam).toList()
        ..sort(byNeed);
      final picked = needing.take(robotsPerMatch).toList();
      final surrogates = <int>[];
      if (picked.length < robotsPerMatch) {
        // Last match(es): fill the empty slots with surrogate robots.
        final extra = teams.where((t) => !picked.contains(t)).toList()
          ..sort((a, b) {
            final restA = (m - last[a]!) >= 2 ? 0 : 1;
            final restB = (m - last[b]!) >= 2 ? 0 : 1;
            if (restA != restB) return restA.compareTo(restB);
            return noise[a]!.compareTo(noise[b]!);
          });
        surrogates.addAll(extra.take(robotsPerMatch - picked.length));
        picked.addAll(surrogates);
      }

      final split = _bestSplit(picked, partners, opponents);
      for (final t in picked) {
        if (!surrogates.contains(t)) played[t] = played[t]! + 1;
        last[t] = m;
      }
      _remember(split.$1, split.$2, partners, opponents);
      schedule.add(
        GeneratedQual(
          matchNumber: m + 1,
          red: split.$1,
          blue: split.$2,
          surrogates: surrogates,
        ),
      );
    }
    return schedule;
  }

  static String _pair(int a, int b) => a < b ? '$a-$b' : '$b-$a';

  /// Of the 10 ways to split six robots 3 vs 3, the one that repeats the
  /// fewest earlier partners and opponents (random among equals).
  (List<int>, List<int>) _bestSplit(
    List<int> six,
    Map<String, int> partners,
    Map<String, int> opponents,
  ) {
    final candidates = <(List<int>, List<int>)>[];
    var bestCost = 1 << 30;
    // six[0] is always red so each split is only counted once.
    for (var i = 1; i < six.length; i++) {
      for (var j = i + 1; j < six.length; j++) {
        final red = [six[0], six[i], six[j]];
        final blue = six.where((t) => !red.contains(t)).toList();
        var cost = 0;
        for (final side in [red, blue]) {
          for (var a = 0; a < side.length; a++) {
            for (var b = a + 1; b < side.length; b++) {
              final n = partners[_pair(side[a], side[b])] ?? 0;
              cost += n * n * 3;
            }
          }
        }
        for (final r in red) {
          for (final b in blue) {
            final n = opponents[_pair(r, b)] ?? 0;
            cost += n * n;
          }
        }
        if (cost < bestCost) {
          bestCost = cost;
          candidates
            ..clear()
            ..add((red, blue));
        } else if (cost == bestCost) {
          candidates.add((red, blue));
        }
      }
    }
    final chosen = candidates[_random.nextInt(candidates.length)];
    final red = [...chosen.$1]..shuffle(_random);
    final blue = [...chosen.$2]..shuffle(_random);
    return _random.nextBool() ? (red, blue) : (blue, red);
  }

  static void _remember(
    List<int> red,
    List<int> blue,
    Map<String, int> partners,
    Map<String, int> opponents,
  ) {
    for (final side in [red, blue]) {
      for (var a = 0; a < side.length; a++) {
        for (var b = a + 1; b < side.length; b++) {
          final key = _pair(side[a], side[b]);
          partners[key] = (partners[key] ?? 0) + 1;
        }
      }
    }
    for (final r in red) {
      for (final b in blue) {
        final key = _pair(r, b);
        opponents[key] = (opponents[key] ?? 0) + 1;
      }
    }
  }

  /// Lower is better: back-to-back matches weigh most, then repeated
  /// partners, then repeated opponents.
  static double _score(List<GeneratedQual> schedule) {
    final last = <int, int>{};
    var backToBack = 0;
    final partners = <String, int>{};
    final opponents = <String, int>{};
    for (var m = 0; m < schedule.length; m++) {
      final match = schedule[m];
      for (final t in match.teams) {
        final previous = last[t];
        if (previous != null && m - previous < 2) backToBack++;
        last[t] = m;
      }
      _remember(match.red, match.blue, partners, opponents);
    }
    var partnerRepeats = 0;
    for (final n in partners.values) {
      if (n > 1) partnerRepeats += (n - 1) * (n - 1);
    }
    var opponentRepeats = 0;
    for (final n in opponents.values) {
      if (n > 2) opponentRepeats += (n - 2) * (n - 2);
    }
    return backToBack * 100.0 + partnerRepeats * 3.0 + opponentRepeats;
  }
}
