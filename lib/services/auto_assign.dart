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

  /// Robot spots still missing a match scout / a Super Scout after the plan
  /// (not enough people).
  final int missingScouts;
  final int missingSupers;

  /// Matches of each person at the event after the plan (existing ones of
  /// the event included), by member id.
  final Map<String, int> matchesPerMember;

  const AutoAssignPlan({
    required this.added,
    required this.missingScouts,
    required this.missingSupers,
    required this.matchesPerMember,
  });

  bool get isComplete => missingScouts == 0 && missingSupers == 0;
}

/// Automatic assignment of the team's scouts to robots.
///
/// For every robot in every chosen match the goal is at least
/// [scoutsPerRobot] match scouts and [supersPerRobot] Super Scouts. People
/// already assigned to the robot, by any team, count toward the goal; the
/// Leader's team fills what is missing. Existing assignments are kept.
///
/// The team's people are spread as evenly as possible: in each match the
/// robots with the fewest people get the next person, and the person with
/// the fewest matches so far (and who did not scout the match before) goes
/// first. Super Scouting is given only to Strategy members.
class AutoAssign {
  static AutoAssignPlan plan({
    required String competitionId,
    required List<TbaMatch> matches,
    required List<TeamMember> members,
    required List<EventAssignment> existing,
    int scoutsPerRobot = 2,
    int supersPerRobot = 1,
    bool everyoneEveryMatch = false,
  }) {
    final load = {for (final m in members) m.id: 0};
    // Index (in [matches]) of each person's latest match, for rest.
    final last = <String, int>{};
    final order = {
      for (var i = 0; i < matches.length; i++)
        MatchAssignment.matchKeyOf(
          matches[i].matchLevel,
          matches[i].setNumber,
          matches[i].matchNumber,
        ): i,
    };
    final byMatch = <String, List<EventAssignment>>{};
    for (final row in existing) {
      byMatch.putIfAbsent(row.matchKey, () => []).add(row);
      final who = row.assignedTo;
      if (row.ownTeam && who != null && load.containsKey(who)) {
        load[who] = load[who]! + 1;
        final index = order[row.matchKey];
        if (index != null && index > (last[who] ?? -1)) last[who] = index;
      }
    }

    final added = <PlannedAssignment>[];
    var missingScouts = 0;
    var missingSupers = 0;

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
      for (final row in byMatch[key] ?? const <EventAssignment>[]) {
        final robot = row.assignment.teamNumber;
        if (row.ownTeam && row.assignedTo != null) busy.add(row.assignedTo!);
        if (!scouts.containsKey(robot)) continue;
        if (row.assignment.isSuper) {
          supers[robot] = supers[robot]! + 1;
        } else {
          scouts[robot] = scouts[robot]! + 1;
        }
      }
      final free = members.where((m) => !busy.contains(m.id)).toList();

      // Fewest matches first, then whoever rested longest, then Scouters
      // before Strategy (Strategy people are needed for Super Scouting).
      int compare(TeamMember a, TeamMember b) {
        final byLoad = load[a.id]!.compareTo(load[b.id]!);
        if (byLoad != 0) return byLoad;
        final byRest = (last[a.id] ?? -1).compareTo(last[b.id] ?? -1);
        if (byRest != 0) return byRest;
        final aScouter = a.role == UserRole.scouter ? 0 : 1;
        final bScouter = b.role == UserRole.scouter ? 0 : 1;
        if (aScouter != bScouter) return aScouter.compareTo(bScouter);
        return a.name.compareTo(b.name);
      }

      void give(TeamMember member, int robot, String kind) {
        free.remove(member);
        load[member.id] = load[member.id]! + 1;
        last[member.id] = i;
        added.add(PlannedAssignment(
          member,
          MatchAssignment(
            competitionId: competitionId,
            matchLevel: match.matchLevel,
            setNumber: match.setNumber,
            matchNumber: match.matchNumber,
            teamNumber: robot,
            kind: kind,
          ),
        ));
      }

      // The robot with the fewest people (of that kind) next; ties keep the
      // match order (red 1..3, blue 1..3).
      int? neediest(Map<int, int> counts, int goal) {
        int? best;
        for (final r in robots) {
          if (counts[r]! >= goal) continue;
          if (best == null || counts[r]! < counts[best]!) best = r;
        }
        return best;
      }

      // Super Scouts first: only Strategy members can do it.
      while (true) {
        final robot = neediest(supers, supersPerRobot);
        if (robot == null) break;
        final candidates =
            free.where((m) => m.role == UserRole.strategy).toList()..sort(compare);
        if (candidates.isEmpty) break;
        give(candidates.first, robot, MatchAssignment.superScouting);
        supers[robot] = supers[robot]! + 1;
      }

      while (true) {
        final robot = neediest(scouts, scoutsPerRobot);
        if (robot == null || free.isEmpty) break;
        free.sort(compare);
        give(free.first, robot, MatchAssignment.scouting);
        scouts[robot] = scouts[robot]! + 1;
      }

      // Optional: everyone left also scouts, spread over the robots.
      if (everyoneEveryMatch) {
        while (free.isNotEmpty) {
          final robot = neediest(scouts, 1 << 20)!;
          free.sort(compare);
          give(free.first, robot, MatchAssignment.scouting);
          scouts[robot] = scouts[robot]! + 1;
        }
      }

      for (final r in robots) {
        if (scouts[r]! < scoutsPerRobot) missingScouts += scoutsPerRobot - scouts[r]!;
        if (supers[r]! < supersPerRobot) missingSupers += supersPerRobot - supers[r]!;
      }
    }

    return AutoAssignPlan(
      added: added,
      missingScouts: missingScouts,
      missingSupers: missingSupers,
      matchesPerMember: load,
    );
  }
}
