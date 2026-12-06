import 'package:supabase_flutter/supabase_flutter.dart';

/// match13's prediction for one match, made before it is played.
class Match13Prediction {
  /// Chance that red wins (0..1).
  final double redWinProb;
  final double redScore;
  final double blueScore;

  const Match13Prediction({
    required this.redWinProb,
    required this.redScore,
    required this.blueScore,
  });

  static Match13Prediction? fromJson(Object? raw) {
    if (raw is! Map) return null;
    double? d(String k) => (raw[k] as num?)?.toDouble();
    final win = d('winProb'), red = d('redScore'), blue = d('blueScore');
    if (win == null || red == null || blue == null) return null;
    return Match13Prediction(redWinProb: win, redScore: red, blueScore: blue);
  }

  /// "Red 68% · 158–117" (the favourite first).
  String get summary {
    final redFavourite = redWinProb >= 0.5;
    final percent = ((redFavourite ? redWinProb : 1 - redWinProb) * 100).round();
    return '${redFavourite ? 'Red' : 'Blue'} $percent% · '
        '${redScore.round()}–${blueScore.round()}';
  }
}

/// A team's match13 rating at one event (xP = expected points it adds to
/// its alliance), plus the simulation of the event when there is one.
class Match13Team {
  final int team;

  /// The rating now (after its latest match at the event).
  final double xp;
  final double xAuto;
  final double xTele;
  final double xEnd;

  /// The rating when the event started.
  final double? xpStart;

  /// Expected final qualification rank (from the event simulation).
  final double? simRank;
  final int? simRankBest;
  final int? simRankWorst;

  const Match13Team({
    required this.team,
    required this.xp,
    required this.xAuto,
    required this.xTele,
    required this.xEnd,
    this.xpStart,
    this.simRank,
    this.simRankBest,
    this.simRankWorst,
  });
}

/// Ratings and predictions from match13 through the `match13-proxy` server
/// function (which keeps one shared copy a minute old at most). Each device
/// also keeps its answers for a minute.
class Match13Service {
  Match13Service._();
  static final instance = Match13Service._();

  static const functionName = 'match13-proxy';
  static const fresh = Duration(minutes: 1);

  final Map<String, ({DateTime at, Object? data})> _cache = {};

  static bool supports(String eventKey) =>
      RegExp(r'^\d{4}is[a-z0-9]+$').hasMatch(eventKey);

  Future<Object?> _get(String eventKey, String what) async {
    if (!supports(eventKey)) return null;
    final key = '$eventKey/$what';
    final cached = _cache[key];
    // After a failure, wait longer before asking again.
    final wait = cached?.data == null ? const Duration(minutes: 3) : fresh;
    if (cached != null && DateTime.now().difference(cached.at) < wait) {
      return cached.data;
    }
    Object? data;
    try {
      final response = await Supabase.instance.client.functions
          .invoke(functionName, body: {'eventKey': eventKey, 'what': what})
          .timeout(const Duration(seconds: 15));
      if (response.status == 200) data = response.data;
    } catch (_) {
      data = null;
    }
    _cache[key] = (at: DateTime.now(), data: data);
    return data;
  }

  /// Predictions by TBA match key ("2026isde1_qm12"); empty without match13.
  Future<Map<String, Match13Prediction>> predictions(String eventKey) async =>
      parsePredictions(await _get(eventKey, 'matches'));

  /// Team ratings at the event, best first; empty without match13.
  Future<List<Match13Team>> teams(String eventKey) async {
    final teams = await _get(eventKey, 'teams');
    final sim = await _get(eventKey, 'sim');
    return parseTeams(teams, sim);
  }

  static Map<String, Match13Prediction> parsePredictions(Object? data) {
    final out = <String, Match13Prediction>{};
    if (data is! Map || data['matches'] is! List) return out;
    for (final raw in data['matches'] as List) {
      if (raw is! Map) continue;
      final key = raw['key']?.toString() ?? '';
      final pred = Match13Prediction.fromJson(raw['pred']);
      if (key.isNotEmpty && pred != null) out[key] = pred;
    }
    return out;
  }

  static List<Match13Team> parseTeams(Object? teams, Object? sim) {
    final simRows = <int, Map>{};
    if (sim is Map && sim['teams'] is List) {
      for (final raw in sim['teams'] as List) {
        if (raw is Map && raw['teamNumber'] is num) {
          simRows[(raw['teamNumber'] as num).toInt()] = raw;
        }
      }
    }
    final out = <Match13Team>[];
    if (teams is! Map || teams['teams'] is! List) return out;
    for (final raw in teams['teams'] as List) {
      if (raw is! Map || raw['teamNumber'] is! num) continue;
      double d(String k) => (raw[k] as num?)?.toDouble() ?? 0;
      final number = (raw['teamNumber'] as num).toInt();
      final s = simRows[number];
      out.add(Match13Team(
        team: number,
        xp: (raw['xpEnd'] as num?)?.toDouble() ?? d('xp'),
        xAuto: d('xAuto'),
        xTele: d('xTele'),
        xEnd: d('xEnd'),
        xpStart: (raw['xpStart'] as num?)?.toDouble(),
        simRank: (s?['meanRank'] as num?)?.toDouble(),
        simRankBest: (s?['p5'] as num?)?.toInt(),
        simRankWorst: (s?['p95'] as num?)?.toInt(),
      ));
    }
    // The rows are not in rank order: best rating first.
    out.sort((a, b) => b.xp.compareTo(a.xp));
    return out;
  }
}
