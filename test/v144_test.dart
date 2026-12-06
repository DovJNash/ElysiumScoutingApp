import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/auto_assign.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/auto_assign_page.dart';
import 'package:frc_scouting_app/widgets/clear_assignments_page.dart';
import 'package:frc_scouting_app/widgets/shift_grid.dart';

TbaMatch qual(int n, List<int> red, List<int> blue,
        {DateTime? at, int? score}) =>
    TbaMatch(
      key: '2026isde1_qm$n',
      competitionKey: '2026isde1',
      matchLevel: 'qm',
      matchNumber: n,
      setNumber: 1,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: at,
      redScore: score,
      blueScore: score,
    );

List<TeamMember> people(int scouters, int strategy, [int leaders = 0]) => [
      for (var i = 0; i < scouters; i++)
        TeamMember(id: 's$i', name: 'Scouter $i', role: UserRole.scouter),
      for (var i = 0; i < strategy; i++)
        TeamMember(id: 't$i', name: 'Strategy $i', role: UserRole.strategy),
      for (var i = 0; i < leaders; i++)
        TeamMember(id: 'l$i', name: 'Leader $i', role: UserRole.leader),
    ];

void main() {
  final matches = [
    for (var n = 1; n <= 10; n++)
      qual(n, [100 + n, 200 + n, 300 + n], [400 + n, 500 + n, 600 + n]),
  ];

  AutoAssignPlan planFor(List<TeamMember> members,
          {List<EventAssignment> existing = const [], List<TbaMatch>? only}) =>
      AutoAssign.plan(
        competitionId: '2026isde1',
        matches: only ?? matches,
        members: members,
        existing: existing,
      );

  /// (match scouts, Super Scouts) on [robot] in [match].
  (int, int) on(AutoAssignPlan plan, TbaMatch match, int robot) {
    final here = plan.added.where((p) =>
        p.assignment.matchNumber == match.matchNumber &&
        p.assignment.teamNumber == robot);
    return (
      here.where((p) => !p.assignment.isSuper).length,
      here.where((p) => p.assignment.isSuper).length,
    );
  }

  group('automatic assignment (V1.4.4)', () {
    test('everyone works every match, nobody twice in one match', () {
      final team = people(6, 3);
      final plan = planFor(team);
      for (final match in matches) {
        final who = plan.added
            .where((p) => p.assignment.matchNumber == match.matchNumber)
            .map((p) => p.member.id)
            .toList();
        expect(who.length, team.length);
        expect(who.toSet().length, who.length);
      }
      expect(plan.matchesPerMember.values.toSet(), {10});
    });

    test('9 people (6 Scouters, 3 Strategy): a scout on every robot first', () {
      final plan = planFor(people(6, 3));
      for (final match in matches) {
        for (final robot in match.allTeams) {
          expect(on(plan, match, robot).$1, greaterThanOrEqualTo(1));
        }
        final supers = match.allTeams.map((r) => on(plan, match, r).$2);
        expect(supers.fold(0, (a, b) => a + b), 3);
      }
      expect(plan.matchesAtLevel, {(1, 0): 10});
      expect(plan.matchesBelowMinimum, 10);
      for (final p in plan.added.where((p) => p.assignment.isSuper)) {
        expect(AutoAssign.canSuperScout(p.member), isTrue);
      }
    });

    test('24 people: 3 match scouts + 1 Super Scout on every robot', () {
      final plan = planFor(people(18, 6));
      expect(plan.matchesAtLevel, {(3, 1): 10});
      expect(plan.isComplete, isTrue);
      for (final match in matches) {
        for (final robot in match.allTeams) {
          expect(on(plan, match, robot), (3, 1));
        }
      }
    });

    test('30 people with Leaders: 3 + 2 on every robot', () {
      final plan = planFor(people(18, 6, 6));
      expect(plan.matchesAtLevel, {(3, 2): 10});
      for (final p in plan.added.where((p) => p.assignment.isSuper)) {
        expect(p.member.role, isNot(UserRole.scouter));
      }
    });

    test('15 people: 1 + 1 everywhere, the rest as 2nd scouts', () {
      final plan = planFor(people(9, 6));
      expect(plan.matchesAtLevel, {(1, 1): 10});
      final match = matches.first;
      final seconds =
          match.allTeams.where((r) => on(plan, match, r).$1 == 2).length;
      expect(seconds, 3);
    });

    test('12 people, 6 can Super Scout: 1 + 1 on every robot', () {
      // Strategy members and Leaders can do either kind.
      final plan = planFor(people(6, 3, 3));
      expect(plan.matchesAtLevel, {(1, 1): 10});
      expect(plan.matchesBelowMinimum, 0);
    });

    test('more people than 3 + 2: extra match scouts, evenly', () {
      final plan = planFor(people(24, 6, 6));
      final match = matches.first;
      final counts = match.allTeams.map((r) => on(plan, match, r).$1).toList();
      expect(counts.reduce((a, b) => a > b ? a : b) -
          counts.reduce((a, b) => a < b ? a : b), lessThanOrEqualTo(1));
      expect(plan.matchesAtLevel, {(4, 2): 10});
    });

    test('assignments of other teams count; people already in a match stay',
        () {
      EventAssignment row(String? who, bool own, String kind, int robot) =>
          EventAssignment(
            assignedTo: who,
            ownTeam: own,
            assignment: MatchAssignment(
              competitionId: '2026isde1',
              matchLevel: 'qm',
              setNumber: 1,
              matchNumber: 1,
              teamNumber: robot,
              kind: kind,
            ),
          );
      final plan = planFor(
        people(18, 6),
        only: [matches.first],
        existing: [
          for (final kind in ['scouting', 'scouting', 'scouting', 'super'])
            row(null, false, kind, 101),
          row('s0', true, 'scouting', 201),
        ],
      );
      expect(plan.added.where((p) => p.member.id == 's0'), isEmpty);
      // Robot 101 already has 3 + 1 from other teams: the other robots
      // reach 3 + 1 first, then the extra people are spread over all six.
      for (final robot in matches.first.allTeams.where((r) => r != 101)) {
        expect(on(plan, matches.first, robot).$1, greaterThanOrEqualTo(3));
        expect(on(plan, matches.first, robot).$2, greaterThanOrEqualTo(1));
      }
      expect(on(plan, matches.first, 101), (1, 1));
      expect(plan.added.length, 23);
    });
  });

  group('shifts with breaks', () {
    final long = [
      for (var n = 1; n <= 24; n++)
        qual(n, [100 + n, 200 + n, 300 + n], [400 + n, 500 + n, 600 + n]),
    ];

    test('4 in a row, then a 2-match break; the same people every match', () {
      final team = people(6, 3);
      final plan = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: long,
        members: team,
        existing: const [],
        shiftLength: 4,
        breakLength: 2,
      );
      for (final m in team) {
        final worked = [
          for (final match in long)
            plan.added.any((p) =>
                p.member.id == m.id &&
                p.assignment.matchNumber == match.matchNumber),
        ];
        var run = 0, rest = 0;
        for (var i = 0; i < worked.length; i++) {
          if (worked[i]) {
            // A break inside the range is a full one.
            if (rest > 0 && run == 0 && i > rest) expect(rest, 2);
            run++;
            rest = 0;
            expect(run, lessThanOrEqualTo(4));
          } else {
            rest++;
            run = 0;
          }
        }
        expect(worked.where((w) => w).length, 16);
      }
      for (final match in long) {
        final here = plan.added
            .where((p) => p.assignment.matchNumber == match.matchNumber);
        // 6 people work each match: a match scout on every robot comes
        // before Super Scouting.
        expect(here.length, 6);
        expect(here.map((p) => p.assignment.teamNumber).toSet().length, 6);
      }
    });

    test("start over: the team's assignments in these matches are replaced",
        () {
      final team = people(6, 3);
      final full = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: long,
        members: team,
        existing: const [],
      );
      final existing = [
        for (final p in full.added)
          EventAssignment(
            assignedTo: p.member.id,
            ownTeam: true,
            assignment: p.assignment,
          ),
      ];
      final kept = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: long,
        members: team,
        existing: existing,
        shiftLength: 4,
      );
      expect(kept.added, isEmpty);
      final redo = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: long,
        members: team,
        existing: existing,
        shiftLength: 4,
        replaceOwn: true,
      );
      expect(redo.replaced, 24 * 9);
      expect(redo.added.length, 24 * 6);
    });

    test('breaks are written out by phase and match number', () {
      final schedule = [
        for (var n = 1; n <= 3; n++)
          TbaMatch(
            key: '2026isde1_pm$n',
            competitionKey: '2026isde1',
            matchLevel: 'pm',
            matchNumber: n,
            setNumber: 1,
            redTeams: const [1],
            blueTeams: const [2],
            scheduledAt: null,
            redScore: null,
            blueScore: null,
          ),
        ...long.take(8),
      ];
      final works = {
        for (final n in [1, 2, 3, 4])
          MatchAssignment.matchKeyOf('qm', 1, n): 'scouting',
        MatchAssignment.matchKeyOf('qm', 1, 7): 'super',
      };
      expect(ShiftGrid.breaksOf(schedule, works, (t) => t), [
        'Practice \u20661\u20133\u2069',
        'Qualification \u20665\u20136\u2069',
        'Qualification 8',
      ]);
      expect(ShiftGrid.breaksOf(long.take(2).toList(), {
        MatchAssignment.matchKeyOf('qm', 1, 1): 'scouting',
        MatchAssignment.matchKeyOf('qm', 1, 2): 'scouting',
      }, (t) => t), isEmpty);
      expect(ShiftGrid.phaseOf(schedule.first), 'Practice');
      expect(ShiftGrid.numberOf(long.first), '1');
    });

    test('without shifts everyone works every match', () {
      final plan = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: long,
        members: people(6, 3),
        existing: const [],
      );
      expect(plan.added.length, 24 * 9);
    });
  });

  group('practice forms are left out of the data', () {
    ScoutingEntry form(int team, String level, String scouter) =>
        ScoutingEntry.fromMap({
          'ID': '$team-$level-$scouter',
          'uniqueKey': '$team-$level-$scouter',
          'competition': 'c',
          'scouterId': scouter,
          'scouterName': scouter,
          'teamNum': team,
          'matchNum': 1,
          'matchLevel': level,
        });

    test('team stats and scout ratings skip practice forms', () {
      final competition = CompetitionInfo(
        id: 'c',
        name: 'Event',
        teams: [
          for (final n in [1937, 5990])
            TeamInfo(number: n, name: '$n', logoUrl: ''),
        ],
      );
      final entries = [form(1937, 'qm', 'a'), form(5990, 'pm', 'a')];
      expect(entries.last.isPractice, isTrue);
      final standings = AnalyticsService.computeTeamStandings(
        competition: competition,
        scoutingEntries: entries,
        superEntries: const [],
      );
      expect(standings.map((t) => t.teamNum), [1937]);
      final board = AnalyticsService.computeScoutLeaderboard(
        competitionId: 'c',
        scoutingEntries: [form(5990, 'pm', 'a'), form(5990, 'pm', 'b')],
        superEntries: const [],
      );
      expect(board, isEmpty);
    });
  });

  group('schedule updates', () {
    test('the schedule signature changes with matches and robots only', () {
      final a = [qual(1, [1, 2, 3], [4, 5, 6])];
      final later = [
        qual(1, [1, 2, 3], [4, 5, 6], at: DateTime(2026, 12, 7), score: 10),
      ];
      final more = [...a, qual(2, [7, 8, 9], [10, 11, 12])];
      expect(ScheduleService.signatureOf(later), ScheduleService.signatureOf(a));
      expect(ScheduleService.signatureOf(more),
          isNot(ScheduleService.signatureOf(a)));
      expect(ScheduleService.signatureOf(const []),
          isNot(ScheduleService.signatureOf(a)));
    });

    test('future assignments: matches without a result that did not start',
        () {
      final now = DateTime(2026, 12, 7, 10);
      expect(ClearAssignmentsPage.isUpcoming(qual(1, [], []), now), isTrue);
      expect(
          ClearAssignmentsPage.isUpcoming(
              qual(2, [], [], at: DateTime(2026, 12, 7, 11)), now),
          isTrue);
      expect(
          ClearAssignmentsPage.isUpcoming(
              qual(3, [], [], at: DateTime(2026, 12, 7, 9)), now),
          isFalse);
      expect(
          ClearAssignmentsPage.isUpcoming(qual(4, [], [], score: 5), now),
          isFalse);
    });
  });

  testWidgets('the Leader pages show in Hebrew', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('he'));
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final team = people(2, 1, 1);
    await tester.pumpWidget(MaterialApp(
      home: AutoAssignPage(
        event: const TbaEvent(key: '2026isde1', name: 'ISR 1'),
        matches: matches,
        members: team,
      ),
    ));
    await tester.pump();
    expect(find.textContaining('כל מי שנמצא כאן (ולא בהפסקה) משובץ'), findsOneWidget);
    expect(find.text('Leader 0'), findsOneWidget);
    expect(find.text('משמרות עם הפסקות'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      home: ClearAssignmentsPage(
        event: const TbaEvent(key: '2026isde1', name: 'ISR 1'),
        matches: matches,
        members: team,
      ),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('ניקוי שיבוצים עתידיים'), findsOneWidget);
    expect(find.text('כולם'), findsOneWidget);
    expect(find.textContaining('ב-10 המשחקים שעוד לא התחילו'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNWidgets(5));
    await LocaleService.instance.setLocale(const Locale('en'));
  });
}
