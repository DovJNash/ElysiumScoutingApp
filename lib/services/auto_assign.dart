import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../models/user_model.dart';
import 'match_assignment_service.dart';
import 'tba_service.dart';

/// One assignment the automatic assignment would add.
class PlannedAssignment {
  final TeamMember member;
  final MatchAssignment assignment;
  const PlannedAssignment(this.member, this.assignment);
}

/// What the automatic assignment would do, before anything is saved.
class AutoAssignPlan {
  final List<PlannedAssignment> added;

  /// How many of the chosen matches reach each level, by the least match
  /// scouts and Super Scouts any robot of the match has, e.g. (3, 2) means
  /// at least 3 match scouts and 2 Super Scouts on every robot.
  final Map<(int, int), int> matchesAtLevel;

  /// Matches of each person at the event after the plan (existing ones of
  /// the event included), by member id.
  final Map<String, int> matchesPerMember;

  /// The team's current assignments in the chosen matches that the plan
  /// replaces (with [AutoAssign.plan]'s replaceOwn).
  final int replaced;

  const AutoAssignPlan({
    required this.added,
    required this.matchesAtLevel,
    required this.matchesPerMember,
    this.replaced = 0,
  });

  /// Matches where some robot has no match scout or no Super Scout.
  int get matchesBelowMinimum => matchesAtLevel.entries
      .where((e) => e.key.$1 < 1 || e.key.$2 < 1)
      .fold(0, (sum, e) => sum + e.value);

  /// Every match reaches the goal of 3 match scouts + 1 Super Scout.
  bool get isComplete => matchesAtLevel.keys
      .every((l) => l.$1 >= AutoAssign.goalScouts && l.$2 >= 1);
}

/// Automatic assignment of the team's people to robots (V1.4.4).
///
/// Everyone who is here works every chosen match, to get as many eyes as
/// possible on every robot, spread evenly. Each match is filled in this
/// order, a step on every robot before the next step:
/// 1 match scout, 1 Super Scout, a 2nd and a 3rd match scout, a 2nd Super
/// Scout, then more match scouts. With few people the match stops at 2 + 1
/// or 1 + 1 per robot.
///
/// Robots that need people equally: first the one the team scouted least so
/// far, counted apart for match scouting and Super Scouting (V3.1.3). With
/// few people the robots nobody scouted yet are the ones that get them.
///
/// Super Scouting is for Strategy members and Leaders; they can also be
/// match scouts. People already assigned to the robot, by any team, count;
/// existing assignments are kept.
///
/// Shifts: with a shift length, each person works that many matches in a
/// row and then has a break of [breakLength] matches. The shifts start at
/// different matches, so the breaks are spread and every match keeps about
/// the same number of people (Scouters and those who can Super Scout are
/// spread separately).
class AutoAssign {
  static const int goalScouts = 3;

  /// Can be given Super Scouting.
  static bool canSuperScout(TeamMember m) =>
      m.role == UserRole.strategy || m.role == UserRole.leader;

  /// The order robots are filled in: (Super Scouting?, people per robot).
  static const _steps = [
    (false, 1),
    (true, 1),
    (false, 2),
    (false, 3),
    (true, 2),
  ];

  /// For [plan]: the team's forms of [competitionId], and its assignments in
  /// other matches that are still to come ([ahead]). A robot that did not
  /// show up was not scouted, and practice matches do not count.
  static Map<(int, bool), int> scoutedSoFar({
    required String competitionId,
    required Iterable<ScoutingEntry> scouting,
    required Iterable<SuperScoutingEntry> superScouting,
    Iterable<EventAssignment> ahead = const [],
  }) {
    final counts = <(int, bool), int>{};
    void add(int robot, bool isSuper) {
      if (robot <= 0) return;
      counts[(robot, isSuper)] = (counts[(robot, isSuper)] ?? 0) + 1;
    }

    for (final e in scouting) {
      if (e.competition == competitionId && !e.isPractice && e.robotShowed) {
        add(e.teamNum, false);
      }
    }
    for (final e in superScouting) {
      if (e.competition == competitionId && !e.isPractice) add(e.teamNum, true);
    }
    for (final row in ahead) {
      if (row.ownTeam && row.assignment.matchLevel != 'pm') {
        add(row.assignment.teamNumber, row.assignment.isSuper);
      }
    }
    return counts;
  }

  /// Where each person's shifts start, spread over one shift + break
  /// cycle: Scouters among themselves, and those who can Super Scout
  /// among themselves.
  static Map<String, int> shiftOffsets(List<TeamMember> members, int cycle) {
    final offsets = <String, int>{};
    for (final group in [
      members.where((m) => !canSuperScout(m)).toList(),
      members.where(canSuperScout).toList(),
    ]) {
      for (var k = 0; k < group.length; k++) {
        offsets[group[k].id] = (k * cycle ~/ group.length) % cycle;
      }
    }
    return offsets;
  }

  /// Whether the person with [offset] works the [index]th chosen match.
  static bool onShift(
          int offset, int index, int shiftLength, int breakLength) =>
      (index + offset) % (shiftLength + breakLength) < shiftLength;

  /// [scouted]: how often the team scouted each robot already, or will in
  /// matches that are not in [matches], by its number and whether it was
  /// Super Scouting. See [scoutedSoFar].
  static AutoAssignPlan plan({
    required String competitionId,
    required List<TbaMatch> matches,
    required List<TeamMember> members,
    required List<EventAssignment> existing,
    int? shiftLength,
    int breakLength = 2,
    bool replaceOwn = false,
    Map<(int, bool), int> scouted = const {},
  }) {
    // Start over: the team's own assignments in these matches are left out
    // (they are cleared before the plan is saved).
    final chosen = {
      for (final m in matches)
        MatchAssignment.matchKeyOf(m.matchLevel, m.setNumber, m.matchNumber),
    };
    var replaced = 0;
    if (replaceOwn) {
      final kept = <EventAssignment>[];
      for (final row in existing) {
        if (row.ownTeam && !row.fixed && chosen.contains(row.matchKey)) {
          replaced++;
        } else {
          kept.add(row);
        }
      }
      existing = kept;
    }
    final shifts = shiftLength != null && shiftLength > 0 && breakLength > 0;
    final offsets = shifts
        ? shiftOffsets(members, shiftLength + breakLength)
        : const <String, int>{};
    final load = {for (final m in members) m.id: 0};
    final byMatch = <String, List<EventAssignment>>{};
    for (final row in existing) {
      byMatch.putIfAbsent(row.matchKey, () => []).add(row);
      final who = row.assignedTo;
      if (row.ownTeam && who != null && load.containsKey(who)) {
        load[who] = load[who]! + 1;
      }
    }

    final seen = {...scouted};
    final added = <PlannedAssignment>[];
    final matchesAtLevel = <(int, int), int>{};

    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final robots = match.allTeams;
      if (robots.isEmpty) continue;
      final key = MatchAssignment.matchKeyOf(
        match.matchLevel,
        match.setNumber,
        match.matchNumber,
      );
      final scouts = {for (final r in robots) r: 0};
      final supers = {for (final r in robots) r: 0};
      final busy = <String>{};
      // Practice matches do not count in the data.
      void see(int robot, bool superScouting) {
        if (match.matchLevel == 'pm') return;
        final what = (robot, superScouting);
        seen[what] = (seen[what] ?? 0) + 1;
      }

      for (final row in byMatch[key] ?? const <EventAssignment>[]) {
        final robot = row.assignment.teamNumber;
        if (row.ownTeam && row.assignedTo != null) busy.add(row.assignedTo!);
        if (!scouts.containsKey(robot)) continue;
        if (row.ownTeam) see(robot, row.assignment.isSuper);
        if (row.assignment.isSuper) {
          supers[robot] = supers[robot]! + 1;
        } else {
          scouts[robot] = scouts[robot]! + 1;
        }
      }
      final free = members
          .where((m) =>
              !busy.contains(m.id) &&
              (!shifts || onShift(offsets[m.id]!, i, shiftLength, breakLength)))
          .toList();

      void give(TeamMember member, int robot, bool superScouting) {
        free.remove(member);
        load[member.id] = load[member.id]! + 1;
        added.add(PlannedAssignment(
          member,
          MatchAssignment(
            competitionId: competitionId,
            matchLevel: match.matchLevel,
            setNumber: match.setNumber,
            matchNumber: match.matchNumber,
            teamNumber: robot,
            kind: superScouting
                ? MatchAssignment.superScouting
                : MatchAssignment.scouting,
          ),
        ));
        final counts = superScouting ? supers : scouts;
        counts[robot] = counts[robot]! + 1;
        see(robot, superScouting);
      }

      // The robot with the fewest people (of that kind) below [goal]. Of
      // equal ones the one scouted least so far, then the match order (red
      // 1..3, blue 1..3).
      int? neediest(bool superScouting, int goal) {
        final counts = superScouting ? supers : scouts;
        int before(int robot) => seen[(robot, superScouting)] ?? 0;
        int? best;
        for (final r in robots) {
          if (counts[r]! >= goal) continue;
          if (best == null ||
              counts[r]! < counts[best]! ||
              counts[r]! == counts[best]! && before(r) < before(best)) {
            best = r;
          }
        }
        return best;
      }

      // Who goes next: for Super Scouting only those who can; for match
      // scouting Scouters first (the others are needed for Super Scouting).
      // Then fewest matches so far, then by name.
      TeamMember? next(bool superScouting) {
        final pool =
            superScouting ? free.where(canSuperScout).toList() : List.of(free);
        if (pool.isEmpty) return null;
        pool.sort((a, b) {
          if (!superScouting) {
            final byRole =
                (canSuperScout(a) ? 1 : 0).compareTo(canSuperScout(b) ? 1 : 0);
            if (byRole != 0) return byRole;
          }
          final byLoad = load[a.id]!.compareTo(load[b.id]!);
          return byLoad != 0 ? byLoad : a.name.compareTo(b.name);
        });
        return pool.first;
      }

      void fill(bool superScouting, int goal) {
        while (true) {
          final robot = neediest(superScouting, goal);
          final person = robot == null ? null : next(superScouting);
          if (robot == null || person == null) return;
          give(person, robot, superScouting);
        }
      }

      for (final (superScouting, goal) in _steps) {
        fill(superScouting, goal);
      }
      // Everyone left: more match scouts, evenly.
      fill(false, 1 << 20);

      int least(Map<int, int> counts) =>
          robots.map((r) => counts[r]!).reduce((a, b) => a < b ? a : b);
      final level = (least(scouts), least(supers));
      matchesAtLevel[level] = (matchesAtLevel[level] ?? 0) + 1;
    }

    return AutoAssignPlan(
      added: added,
      matchesAtLevel: matchesAtLevel,
      matchesPerMember: load,
      replaced: replaced,
    );
  }
}
