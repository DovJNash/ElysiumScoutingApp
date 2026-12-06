import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/widgets/auto_assign_page.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auto_assign.dart';
import 'package:frc_scouting_app/models/match_title.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/nexus_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';

TbaMatch qual(int n, List<int> red, List<int> blue) => TbaMatch(
      key: '2026isde1_qm$n',
      competitionKey: '2026isde1',
      matchLevel: 'qm',
      matchNumber: n,
      setNumber: 1,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: null,
      redScore: null,
      blueScore: null,
    );

List<TeamMember> people(int scouters, int strategy) => [
      for (var i = 0; i < scouters; i++)
        TeamMember(id: 's$i', name: 'Scouter $i', role: UserRole.scouter),
      for (var i = 0; i < strategy; i++)
        TeamMember(id: 't$i', name: 'Strategy $i', role: UserRole.strategy),
    ];

void main() {
  final matches = [
    for (var n = 1; n <= 10; n++)
      qual(n, [100 + n, 200 + n, 300 + n], [400 + n, 500 + n, 600 + n]),
  ];

  group('automatic assignment', () {
    test('enough people: every robot gets 2 scouts and 1 Super Scout', () {
      final plan = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: matches,
        members: people(12, 6),
        existing: const [],
      );
      expect(plan.isComplete, isTrue);
      expect(plan.added.length, 10 * 18);
      for (final match in matches) {
        for (final robot in match.allTeams) {
          final here = plan.added.where((p) =>
              p.assignment.matchNumber == match.matchNumber &&
              p.assignment.teamNumber == robot);
          expect(here.where((p) => !p.assignment.isSuper).length, 2);
          expect(here.where((p) => p.assignment.isSuper).length, 1);
        }
      }
      // Super Scouting only for Strategy members.
      for (final p in plan.added.where((p) => p.assignment.isSuper)) {
        expect(p.member.role, UserRole.strategy);
      }
    });

    test('nobody gets two robots in one match', () {
      final plan = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: matches,
        members: people(20, 8),
        existing: const [],
        everyoneEveryMatch: true,
      );
      for (final match in matches) {
        final who = plan.added
            .where((p) => p.assignment.matchNumber == match.matchNumber)
            .map((p) => p.member.id)
            .toList();
        expect(who.toSet().length, who.length);
        expect(who.length, 28);
      }
    });

    test('few people: spread evenly over robots and people', () {
      final plan = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: matches,
        members: people(9, 3),
        existing: const [],
      );
      // 12 people for 18 spots a match: every robot gets at least one scout.
      for (final match in matches) {
        for (final robot in match.allTeams) {
          expect(
            plan.added.any((p) =>
                p.assignment.matchNumber == match.matchNumber &&
                p.assignment.teamNumber == robot &&
                !p.assignment.isSuper),
            isTrue,
          );
        }
      }
      expect(plan.missingSupers, 10 * 3);
      final counts = plan.matchesPerMember.values.toList();
      expect(counts.reduce((a, b) => a > b ? a : b) -
          counts.reduce((a, b) => a < b ? a : b), lessThanOrEqualTo(1));
    });

    test('assignments of other teams count toward the goal', () {
      final existing = [
        for (final kind in ['scouting', 'scouting', 'super'])
          EventAssignment(
            assignedTo: null,
            ownTeam: false,
            assignment: MatchAssignment(
              competitionId: '2026isde1',
              matchLevel: 'qm',
              setNumber: 1,
              matchNumber: 1,
              teamNumber: 101,
              kind: kind,
            ),
          ),
      ];
      final plan = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: [matches.first],
        members: people(12, 6),
        existing: existing,
      );
      expect(plan.added.where((p) => p.assignment.teamNumber == 101), isEmpty);
      expect(plan.added.length, 15);
      expect(plan.isComplete, isTrue);
    });

    test('people already assigned in a match are not used again there', () {
      final existing = [
        EventAssignment(
          assignedTo: 's0',
          ownTeam: true,
          assignment: const MatchAssignment(
            competitionId: '2026isde1',
            matchLevel: 'qm',
            setNumber: 1,
            matchNumber: 1,
            teamNumber: 101,
          ),
        ),
      ];
      final plan = AutoAssign.plan(
        competitionId: '2026isde1',
        matches: [matches.first],
        members: people(12, 6),
        existing: existing,
      );
      expect(plan.added.where((p) => p.member.id == 's0'), isEmpty);
    });
  });

  test('match times survive the saved copy', () {
    final match = TbaMatch.fromJson({
      'key': '2026isde1_qm1',
      'event_key': '2026isde1',
      'comp_level': 'qm',
      'match_number': 1,
      'set_number': 1,
      'time': 1782642600,
      'actual_time': 1782642873,
      'alliances': {
        'red': {'team_keys': ['frc1937'], 'score': 50},
        'blue': {'team_keys': ['frc5990'], 'score': 40},
      },
    });
    final back = TbaMatch.fromJson(match.toJson());
    expect(back.scheduledAt, match.scheduledAt);
    expect(back.playedAt, match.playedAt);
    expect(back.shownTime, match.playedAt);
  });

  testWidgets('the auto-assign screen lists who is here', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: AutoAssignPage(
        event: const TbaEvent(key: '2026isde1', name: 'ISR 1'),
        matches: matches,
        members: people(2, 1),
      ),
    ));
    await tester.pump();
    final t = LocaleService.instance.text;
    expect(find.text('Scouter 0'), findsOneWidget);
    expect(find.text('Strategy 0'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNWidgets(3));
    expect(find.text(t('Who is here?')), findsOneWidget);
  });

  group('practice matches and the off-season event', () {
    test('Nexus practice matches become schedule matches', () {
      final m = NexusMatch.fromJson({
        'label': 'Practice 3',
        'status': 'Now queuing',
        'redTeams': ['1937', '11390', null],
        'blueTeams': ['3075', '4416', '2212'],
        'times': {'scheduledStartTime': 1783346400000},
      })!;
      expect((m.matchLevel, m.setNumber, m.matchNumber), ('pm', 1, 3));
      expect(m.redTeams, [1937, 11390]);
      final match = m.toTbaMatch('2026isios');
      expect(match.key, '2026isios_pm3');
      expect(match.title, 'Practice 3');
      expect(match.scheduledAt, isNotNull);
      expect(NexusMatch.parseLabel('Playoff 8'), ('sf', 8, 1));
    });

    test('the schedule keeps TBA matches and adds what only Nexus has', () {
      final tbaQual = qual(1, [1], [2]);
      final nexusQual = NexusMatch.fromJson({
        'label': 'Qualification 1',
        'redTeams': ['9'],
        'blueTeams': ['8'],
      })!.toTbaMatch('2026isde1');
      final practice = NexusMatch.fromJson({
        'label': 'Practice 1',
        'redTeams': ['5'],
        'blueTeams': ['6'],
      })!.toTbaMatch('2026isde1');
      final merged =
          ScheduleService.mergeSchedule([tbaQual], [nexusQual, practice]);
      expect(merged.map((m) => m.title), ['Practice 1', 'Qualification 1']);
      expect(merged.last.redTeams, [1]);
    });

    test('an event is live between its first and last day', () {
      const event = TbaEvent(
        key: '2026isios',
        name: 'FIRST Israel Off Season',
        startDate: '2026-12-06',
        endDate: '2026-12-08',
      );
      expect(event.isOn(DateTime(2026, 12, 6, 8)), isTrue);
      expect(event.isOn(DateTime(2026, 12, 8, 23)), isTrue);
      expect(event.isOn(DateTime(2026, 12, 9)), isFalse);
      expect(TbaEvent.fromJson(event.toJson()).endDate, '2026-12-08');
    });

    test('match names', () {
      expect(fullMatchTitle('pm', 1, 4), 'Practice 4');
      expect(fullMatchTitle('qm', 1, 4), 'Qualification 4');
      expect(fullMatchTitle('sf', 2, 1), 'SF 2-1');
    });
  });
}
