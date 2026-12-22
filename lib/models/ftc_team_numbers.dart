/// An FTC team's official numbers at one event (V2.2.4), as FTCScout works
/// them out from the official results. A number that is missing is null (an
/// old saved copy, or a part the season's game does not have).
class FtcTeamNumbers {
  final int team;
  final String name;
  final int rank;
  final int played;
  final String record;

  /// Average ranking points per match: what decides the rank.
  final double? rankingScore;

  /// Estimate of the points the robot adds to its alliance in a match, and
  /// the parts of it (OPR, without penalties).
  final double? adds;
  final double? addsAuto;
  final double? addsTeleop;

  /// The game's main scoring in each part: the hive in 2026/27, artifacts in
  /// 2025/26.
  final double? hiveAuto;
  final double? hiveTeleop;
  final double? artifactsAuto;
  final double? artifactsTeleop;

  /// What the robot did itself, on average, and the most it can get.
  final double? leave;
  final double? autoPark;
  final double? endPark;
  static const leaveMax = 3;
  static const autoParkMax = 5;

  /// Parking gives 5 points in 2026/27; returning to the base 10 in 2025/26.
  final int endParkMax;

  /// Its alliance's scores, without penalties.
  final double? average;
  final double? best;
  final double? worst;

  /// How far a match usually is from [average] (standard deviation).
  final double? change;

  const FtcTeamNumbers({
    required this.team,
    required this.name,
    required this.rank,
    required this.played,
    required this.record,
    this.rankingScore,
    this.adds,
    this.addsAuto,
    this.addsTeleop,
    this.hiveAuto,
    this.hiveTeleop,
    this.artifactsAuto,
    this.artifactsTeleop,
    this.leave,
    this.autoPark,
    this.endPark,
    this.endParkMax = 5,
    this.average,
    this.best,
    this.worst,
    this.change,
  });

  /// "11192 — Black Tigers", or the number alone when the name is unknown.
  String get title => name.isEmpty ? '$team' : '$team — $name';

  /// One team of `event_teams`, or null when it has no result yet.
  static FtcTeamNumbers? fromRow(
    Map<String, dynamic> row,
    Map<int, String> names,
  ) {
    final team = (row['teamNumber'] as num?)?.toInt() ?? 0;
    final stats = row['stats'];
    if (team <= 0 || stats is! Map) return null;
    int whole(String key) => (stats[key] as num?)?.toInt() ?? 0;
    if (whole('played') <= 0) return null;

    final numbers = stats['numbers'];
    double? of(String group, String key) {
      final part = numbers is Map ? numbers[group] : null;
      return part is Map ? (part[key] as num?)?.toDouble() : null;
    }

    // The estimate can come out a little below 0, which only confuses.
    double? points(double? v) => v == null || v > 0 ? v : 0;
    double? adds(String key) => points(of('opr', key));

    const total = 'totalPointsNp';
    final base = of('avg', 'dcBasePointsIndividual');
    return FtcTeamNumbers(
      team: team,
      name: names[team] ?? '',
      rank: whole('rank'),
      played: whole('played'),
      record: '${whole('wins')}-${whole('losses')}-${whole('ties')}',
      rankingScore: (stats['rp'] as num?)?.toDouble(),
      adds: points((stats['opr'] as num?)?.toDouble()),
      addsAuto: adds('autoPoints'),
      addsTeleop: adds('dcPoints'),
      hiveAuto: adds('autoHivePoints'),
      hiveTeleop: adds('dcHivePoints'),
      artifactsAuto: adds('autoArtifactPoints'),
      artifactsTeleop: adds('dcArtifactPoints'),
      leave: of('avg', 'autoLeavePointsIndividual'),
      autoPark: of('avg', 'autoParkPointsIndividual'),
      endPark: of('avg', 'dcParkPointsIndividual') ?? base,
      endParkMax: base != null ? 10 : 5,
      average: of('avg', total),
      best: of('max', total),
      worst: of('min', total),
      change: of('dev', total),
    );
  }

  static List<FtcTeamNumbers> fromRows(
    Iterable<Map<String, dynamic>> rows,
    Map<int, String> names,
  ) =>
      [for (final row in rows) fromRow(row, names)]
          .whereType<FtcTeamNumbers>()
          .toList();
}
