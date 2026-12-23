import '../services/tba_service.dart' show TbaMatch;

/// A playoff alliance: its number (0 when not known) and its robots, the
/// captain first when [captainKnown].
class PlayoffAlliance {
  final int number;
  final List<int> teams;

  /// How each team got in: 0 the captain, 1 the first choice, 2 the second.
  /// Teams it is not known for, such as a backup robot, are left out.
  final Map<int, int> places;
  bool get captainKnown => teams.isNotEmpty && places[teams.first] == 0;

  const PlayoffAlliance({
    required this.number,
    required this.teams,
    this.places = const {},
  });

  Map<String, dynamic> toJson() => {
        'number': number,
        'teams': teams,
        'places': {for (final p in places.entries) '${p.key}': p.value},
      };

  factory PlayoffAlliance.fromJson(Map<String, dynamic> json) =>
      PlayoffAlliance(
        number: (json['number'] as num?)?.toInt() ?? 0,
        teams: [
          for (final t in (json['teams'] as List?) ?? const [])
            (t as num).toInt(),
        ],
        places: {
          for (final p in ((json['places'] as Map?) ?? const {}).entries)
            int.parse('${p.key}'): (p.value as num).toInt(),
        },
      );

  /// The Blue Alliance's `/event/{key}/alliances`: in order, each with its
  /// picks (the captain first) and sometimes a backup robot.
  static List<PlayoffAlliance> fromTba(List rows) {
    int team(Object? key) =>
        int.tryParse('${key ?? ''}'.replaceFirst('frc', '')) ?? 0;
    final result = <PlayoffAlliance>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row is! Map) continue;
      final backup = row['backup'];
      final picks = [
        for (final key in (row['picks'] as List?) ?? const []) team(key),
      ];
      final teams = {
        ...picks.where((t) => t > 0),
        if (backup is Map && team(backup['in']) > 0) team(backup['in']),
      }.toList();
      if (teams.isEmpty) continue;
      result.add(
        PlayoffAlliance(
          number: i + 1,
          teams: teams,
          places: {
            for (final (n, t) in picks.indexed)
              if (t > 0) t: n,
          },
        ),
      );
    }
    return result;
  }
}

/// Where one side of a bracket match comes from: an alliance number, or the
/// winner or loser of an earlier match.
enum BracketFrom { alliance, winner, loser }

/// A match of a double-elimination bracket and its place in the drawing.
class BracketSlot {
  /// The match's number in the bracket (its set number).
  final int match;
  final double column;
  final double row;
  final (BracketFrom, int) red;
  final (BracketFrom, int) blue;

  const BracketSlot(this.match, this.column, this.row, this.red, this.blue);
}

(BracketFrom, int) _a(int n) => (BracketFrom.alliance, n);
(BracketFrom, int) _w(int n) => (BracketFrom.winner, n);
(BracketFrom, int) _l(int n) => (BracketFrom.loser, n);

/// The double-elimination brackets, by number of alliances. The order of the
/// matches and the sides were checked against real events: FRC's 8 alliances
/// (2026isios) and FTC's 4 and 6 (27 events of 2025/26).
class BracketShape {
  final int alliances;
  final List<BracketSlot> slots;

  /// The final's place and its two sides.
  final BracketSlot last;

  /// The row where the lower bracket starts.
  final double lowerRow;

  const BracketShape(this.alliances, this.slots, this.last, this.lowerRow);

  static final eight = BracketShape(
    8,
    [
      BracketSlot(1, 0, 0, _a(1), _a(8)),
      BracketSlot(2, 0, 1, _a(4), _a(5)),
      BracketSlot(3, 0, 2, _a(2), _a(7)),
      BracketSlot(4, 0, 3, _a(3), _a(6)),
      BracketSlot(7, 1, 0.5, _w(1), _w(2)),
      BracketSlot(8, 1, 2.5, _w(3), _w(4)),
      BracketSlot(11, 2, 1.5, _w(7), _w(8)),
      BracketSlot(5, 1, 4.4, _l(1), _l(2)),
      BracketSlot(6, 1, 5.4, _l(3), _l(4)),
      BracketSlot(10, 2, 4.4, _l(8), _w(5)),
      BracketSlot(9, 2, 5.4, _l(7), _w(6)),
      BracketSlot(12, 3, 4.9, _w(10), _w(9)),
      BracketSlot(13, 4, 4.9, _l(11), _w(12)),
    ],
    BracketSlot(14, 5, 3.2, _w(11), _w(13)),
    4.4,
  );

  static final six = BracketShape(
    6,
    [
      BracketSlot(1, 0, 0, _a(4), _a(5)),
      BracketSlot(2, 0, 1, _a(3), _a(6)),
      BracketSlot(3, 1, 0, _a(1), _w(1)),
      BracketSlot(4, 1, 1, _a(2), _w(2)),
      BracketSlot(7, 2, 0.5, _w(3), _w(4)),
      BracketSlot(5, 2, 2.4, _l(3), _l(2)),
      BracketSlot(6, 2, 3.4, _l(4), _l(1)),
      BracketSlot(8, 3, 2.9, _w(6), _w(5)),
      BracketSlot(9, 4, 2.9, _l(7), _w(8)),
    ],
    BracketSlot(10, 5, 1.7, _w(7), _w(9)),
    2.4,
  );

  static final four = BracketShape(
    4,
    [
      BracketSlot(1, 0, 0, _a(1), _a(4)),
      BracketSlot(2, 0, 1, _a(2), _a(3)),
      BracketSlot(4, 1, 0.5, _w(1), _w(2)),
      BracketSlot(3, 1, 2.4, _l(1), _l(2)),
      BracketSlot(5, 2, 2.4, _l(4), _w(3)),
    ],
    BracketSlot(6, 3, 1.4, _w(4), _w(5)),
    2.4,
  );
}

/// The playoffs of an event, worked out from its schedule: the alliances and
/// the bracket.
class Playoffs {
  final List<PlayoffAlliance> alliances;

  /// Null when the bracket is not one of [BracketShape]'s (older seasons,
  /// two alliances): the matches are then listed by round.
  final BracketShape? shape;

  /// Bracket matches by their number, without the final. A tie is played
  /// again, so a number can have more than one match.
  final Map<int, List<TbaMatch>> bracket;
  final List<TbaMatch> finals;

  /// Every playoff match, in order.
  final List<TbaMatch> matches;

  /// How the bracket calls [match]: ('Playoff match', 4) or ('Final', 1).
  /// Null for other matches, and without a bracket.
  (String, int)? nameOf(TbaMatch match) {
    if (shape == null) return null;
    final last = finals.indexWhere((m) => m.key == match.key);
    if (last >= 0) return ('Final', last + 1);
    final played = bracket[match.setNumber];
    return match.matchLevel == 'sf' && (played?.contains(match) ?? false)
        ? ('Playoff match', match.setNumber)
        : null;
  }

  const Playoffs._(
      this.alliances, this.shape, this.bracket, this.finals, this.matches);

  bool get isEmpty => alliances.isEmpty && matches.isEmpty;

  static const _levels = {'ef', 'qf', 'sf', 'f'};

  /// [teamCount]: FTC's rule for the number of alliances (up to 20 teams 4,
  /// up to 40 teams 6). [official]: the alliances as the source lists them.
  factory Playoffs.of(
    List<TbaMatch> schedule, {
    required bool ftc,
    required int teamCount,
    List<PlayoffAlliance> official = const [],
  }) {
    final matches = [
      for (final m in schedule)
        if (_levels.contains(m.matchLevel)) m,
    ]..sort(TbaMatch.compareSchedule);
    final shape = _shapeOf(matches, ftc, teamCount, official.length);
    final bracket = <int, List<TbaMatch>>{};
    final finals = <TbaMatch>[];
    if (shape != null) {
      for (final m in matches) {
        if (m.matchLevel == 'f' || m.setNumber >= shape.last.match) {
          finals.add(m);
        } else {
          (bracket[m.setNumber] ??= []).add(m);
        }
      }
    }
    return Playoffs._(
      official.isNotEmpty ? official : _fromMatches(matches, shape),
      shape,
      bracket,
      finals,
      matches,
    );
  }

  static BracketShape? _shapeOf(
      List<TbaMatch> matches, bool ftc, int teamCount, int alliances) {
    // Quarter-finals mean a bracket of before 2023; several first matches of
    // "SF 1" too.
    if (matches.any((m) => m.matchLevel == 'ef' || m.matchLevel == 'qf')) {
      return null;
    }
    final sets = {
      for (final m in matches)
        if (m.matchLevel == 'sf') m.setNumber,
    };
    if (matches.isNotEmpty && sets.isEmpty) return null; // only a final
    if (matches.isEmpty && alliances == 0) return null;
    final count = alliances > 0
        ? alliances
        : !ftc
            ? 8
            : teamCount > 40
                ? 0
                : teamCount > 20
                    ? 6
                    : teamCount > 10
                        ? 4
                        : 0;
    final shape = switch (count) {
      8 when !ftc => BracketShape.eight,
      6 when ftc => BracketShape.six,
      4 when ftc => BracketShape.four,
      _ => null,
    };
    // One match more than the final: played when the lower side wins it.
    if (shape != null && sets.any((s) => s > shape.last.match + 1)) return null;
    return shape;
  }

  /// The alliances as they played. Robots that ever played together are one
  /// alliance; its number comes from its first match in the bracket.
  static List<PlayoffAlliance> _fromMatches(
      List<TbaMatch> matches, BracketShape? shape) {
    final groups = <List<int>>[];
    List<int> groupOf(List<int> side) {
      for (final g in groups) {
        if (side.any(g.contains)) {
          g.addAll(side.where((t) => !g.contains(t)));
          return g;
        }
      }
      final g = [...side];
      groups.add(g);
      return g;
    }

    final numbers = Map<List<int>, int>.identity();
    for (final m in matches) {
      final slot = m.matchLevel != 'sf'
          ? null
          : shape?.slots.where((s) => s.match == m.setNumber).firstOrNull;
      for (final (side, from) in [
        (m.redTeams, slot?.red),
        (m.blueTeams, slot?.blue),
      ]) {
        if (side.isEmpty) continue;
        final group = groupOf(side);
        if (from != null && from.$1 == BracketFrom.alliance) {
          numbers[group] ??= from.$2;
        }
      }
    }
    return [
      for (final g in groups) PlayoffAlliance(number: numbers[g] ?? 0, teams: g),
    ]..sort((a, b) => (a.number == 0 ? 99 : a.number)
        .compareTo(b.number == 0 ? 99 : b.number));
  }

  /// The alliance [side] belongs to, or null.
  PlayoffAlliance? allianceOf(List<int> side) {
    PlayoffAlliance? best;
    var most = 0;
    for (final a in alliances) {
      final shared = side.where(a.teams.contains).length;
      if (shared > most) {
        best = a;
        most = shared;
      }
    }
    return best;
  }

  /// The alliance of [team], or null.
  /// A substitute robot is not on the official list: found by its matches.
  PlayoffAlliance? allianceWith(int team) =>
      allianceOf([team]) ??
      [
        for (final m in matches)
          for (final side in [m.redTeams, m.blueTeams])
            if (side.contains(team)) allianceOf(side),
      ].nonNulls.firstOrNull;

  /// Who is on this side of a match that is not published yet, when the
  /// earlier matches already say so; else null.
  PlayoffAlliance? comingFrom((BracketFrom, int) from) {
    if (from.$1 == BracketFrom.alliance) {
      return alliances.where((a) => a.number == from.$2).firstOrNull;
    }
    final played = bracket[from.$2]?.lastOrNull;
    final red = played?.redScore, blue = played?.blueScore;
    if (played == null || red == null || blue == null || red == blue) {
      return null;
    }
    final redGoes = (red > blue) == (from.$1 == BracketFrom.winner);
    return allianceOf(redGoes ? played.redTeams : played.blueTeams);
  }
}
