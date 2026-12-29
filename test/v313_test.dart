import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auto_assign.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/nexus_service.dart';
import 'package:frc_scouting_app/services/notification_plan.dart' as plan;
import 'package:frc_scouting_app/services/tba_service.dart';

/// V3.1.3: auto-assign begins with the robots nobody scouted yet, and no
/// countdown to a match that was played.
const event = '2627-ILEAM1';

TbaMatch qual(
  int number, {
  List<int> red = const [1, 2, 3],
  List<int> blue = const [4, 5, 6],
  DateTime? at,
  int? score,
}) =>
    TbaMatch(
      key: '${event}_qm$number',
      competitionKey: event,
      matchLevel: 'qm',
      matchNumber: number,
      setNumber: 1,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: at,
      redScore: score,
      blueScore: score,
    );

List<TeamMember> people(int scouters, int strategy) => [
      for (var i = 0; i < scouters; i++)
        TeamMember(id: 's$i', name: 'Scouter $i', role: UserRole.scouter),
      for (var i = 0; i < strategy; i++)
        TeamMember(id: 't$i', name: 'Strategy $i', role: UserRole.strategy),
    ];

EventAssignment assigned(int match, int robot,
        {bool own = true, bool isSuper = false, String level = 'qm'}) =>
    EventAssignment(
      assignedTo: 'x',
      ownTeam: own,
      assignment: MatchAssignment(
        competitionId: event,
        matchLevel: level,
        setNumber: 1,
        matchNumber: match,
        teamNumber: robot,
        kind:
            isSuper ? MatchAssignment.superScouting : MatchAssignment.scouting,
      ),
    );

void main() {
  group('Auto-assign', () {
    /// The robots that get somebody in each match.
    List<Set<int>> robots(
      List<TbaMatch> matches,
      List<TeamMember> members, {
      Map<(int, bool), int> scouted = const {},
      bool isSuper = false,
    }) {
      final added = AutoAssign.plan(
        competitionId: event,
        matches: matches,
        members: members,
        existing: const [],
        scouted: scouted,
      ).added;
      return [
        for (final m in matches)
          {
            for (final p in added)
              if (p.assignment.matchNumber == m.matchNumber &&
                  p.assignment.isSuper == isSuper)
                p.assignment.teamNumber,
          },
      ];
    }

    test('few people go to the robots nobody scouted yet', () {
      expect(
        robots([qual(1)], people(2, 0),
            scouted: {
              for (final r in [1, 2, 3, 5]) (r, false): 1,
            }),
        [
          {4, 6}
        ],
      );
    });

    test('then to the ones scouted least', () {
      expect(
        robots([qual(1)], people(3, 0),
            scouted: {
              (1, false): 4, (2, false): 2, (3, false): 3, //
              (4, false): 1, (5, false): 5,
            }),
        [
          {6, 4, 2}
        ],
      );
    });

    test('Super Scouting is counted apart from match scouting', () {
      // Six Scouters take the robots, one Strategy member is left.
      expect(
        robots(
          [qual(1)],
          people(6, 1),
          isSuper: true,
          scouted: {
            (6, false): 9,
            for (final r in [1, 2, 3, 4, 5]) (r, true): 1,
          },
        ),
        [
          {6}
        ],
      );
    });

    test('the next matches take the robots the plan did not reach', () {
      final got = robots([qual(1), qual(2), qual(3)], people(2, 0));
      expect(got, everyElement(hasLength(2)));
      expect(got.expand((r) => r).toSet(), {1, 2, 3, 4, 5, 6});
    });

    test('every robot still gets somebody before one gets a second', () {
      expect(
        robots([qual(1)], people(6, 0), scouted: {(1, false): 50}),
        [
          {1, 2, 3, 4, 5, 6}
        ],
      );
    });

    test('counts the forms of this event and what is planned ahead', () {
      ScoutingEntry form(int team,
              {String level = 'qm', String at = event, bool came = true}) =>
          ScoutingEntry.fromMap({
            'ID': '$team-$level-$at',
            'uniqueKey': '$team-$level-$at',
            'competition': at,
            'scouterId': 'a',
            'scouterName': 'a',
            'teamNum': team,
            'matchNum': 1,
            'matchLevel': level,
            'robotShowed': came,
          });
      expect(
        AutoAssign.scoutedSoFar(
          competitionId: event,
          scouting: [
            form(1),
            form(1),
            form(2, level: 'pm'),
            form(3, at: 'other'),
            form(4, came: false),
          ],
          superScouting: const [],
          ahead: [
            assigned(9, 1),
            assigned(9, 5, isSuper: true),
            assigned(9, 6, own: false),
            assigned(2, 6, level: 'pm'),
          ],
        ),
        {(1, false): 3, (5, true): 1},
      );
    });
  });

  group('A match that was played', () {
    final day = DateTime(2026, 12, 29);
    final night = DateTime(2026, 12, 30, 0, 4);

    /// As Nexus sent East League Meet 1 the night after it.
    NexusMatch nexus(int number, DateTime scheduled, DateTime estimate,
            [String status = 'Queuing soon']) =>
        NexusMatch(
          matchLevel: 'qm',
          setNumber: 1,
          matchNumber: number,
          label: 'Qualification $number',
          status: status,
          scheduledStartTime: scheduled,
          estimatedStartTime: estimate,
        );
    final first = day.add(const Duration(hours: 10, minutes: 10));
    final fourteenth = day.add(const Duration(hours: 12, minutes: 46));
    final idle = [
      nexus(1, first, night.add(const Duration(minutes: 9))),
      nexus(14, fourteenth, night.add(const Duration(hours: 2, minutes: 45))),
    ];

    test('a queue nobody moves gives no live times, only the schedule', () {
      final kept = NexusMatch.withoutIdleQueue(idle, night);
      expect([for (final m in kept) m.estimatedStartTime], [null, null]);
      expect([for (final m in kept) m.status], ['', '']);
      expect([for (final m in kept) m.startTime], [first, fourteenth]);
      // The same during the event: Qualification 14 is being played.
      expect(
        NexusMatch.withoutIdleQueue(idle, fourteenth).last.estimatedStartTime,
        isNull,
      );
    });

    test('a queue that works keeps its times', () {
      final before = first.subtract(const Duration(minutes: 20));
      expect(NexusMatch.withoutIdleQueue(idle, before), same(idle));
      final moving = [
        nexus(1, first, first, 'On field'),
        nexus(14, fourteenth, fourteenth.add(const Duration(minutes: 25))),
      ];
      expect(NexusMatch.withoutIdleQueue(moving, fourteenth), same(moving));
      expect(liveStart(moving.last, qual(14, at: fourteenth)),
          fourteenth.add(const Duration(minutes: 25)));
    });

    test('keeps its own time, and an estimate hours away does not count', () {
      expect(liveStart(idle.last, qual(14, at: fourteenth, score: 64)),
          fourteenth);
      expect(liveStart(idle.last, qual(14, at: fourteenth)), fourteenth);
      expect(liveStart(null, qual(14, at: fourteenth)), fourteenth);
      expect(liveStart(null, null), isNull);
    });

    test('is over on the home screen and gets no reminder', () {
      final matches = [qual(1, at: first), qual(14, at: fourteenth)];
      EventMatches.instance.debugSet(event, matches, idle);
      expect(EventMatches.instance.isOver('qm', 1, 14, now: night), isTrue);
      expect(
        plan.planReminders(
          assignments: [assigned(14, 1).assignment],
          schedules: {event: matches},
          live: {event: idle},
          now: night,
        ),
        isEmpty,
      );
    });
  });
}
