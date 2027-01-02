import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/all_teams_data_service.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/auto_assign.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/network_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/shared_plan_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/auto_assign_page.dart';
import 'package:frc_scouting_app/widgets/coordinators_page.dart';
import 'package:frc_scouting_app/widgets/shared_assignments_page.dart';
import 'package:frc_scouting_app/widgets/shared_scouting_page.dart';
import 'package:frc_scouting_app/widgets/what_is_shared_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.3: the teams that share get Match, Super and Pit forms with the first
/// name of the scout, and plan the scouting of an event together. FTC too.
const event = CompetitionInfo(id: '2027test', name: 'Event', teams: [
  TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
  TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
]);

const question = 'Does your team want shared scouting?';

TbaMatch qual(int n) => TbaMatch(
      key: '2027test_qm$n',
      competitionKey: '2027test',
      matchLevel: 'qm',
      matchNumber: n,
      setNumber: 1,
      redTeams: const [1690, 2231, 3316],
      blueTeams: const [1937, 5990, 4590],
      scheduledAt: null,
      redScore: null,
      blueScore: null,
    );

Map<String, dynamic> planned(
        String who, String name, int team, int match, int robot,
        [String kind = 'scouting']) =>
    {
      'assigned_to': who,
      'user_name': name,
      'scout_team': team,
      'match_level': 'qm',
      'set_number': 1,
      'match_number': match,
      'team_number': robot,
      'kind': kind,
    };

final answer = {
  'coordinator': true,
  'coordinators': [
    {'name': 'Dana', 'team': 1690},
  ],
  'mine': ['me'],
  'plan': [planned('a', 'Noa', 1690, 1, 2231)],
  'pool': [
    for (final (id, name, team, role) in [
      ('a', 'Noa', 1690, 'Scouter'),
      ('b', 'Rotem', 5990, 'Strategy'),
      ('c', 'Tal', 5990, 'Scouter'),
    ])
      {
        'user_id': id,
        'user_name': name,
        'scout_team': team,
        'user_role': role,
      },
  ],
  'busy': [
    {
      'assigned_to': 'c',
      'match_level': 'qm',
      'set_number': 1,
      'match_number': 1,
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ScheduleService.instance.watch(() => null);
  final network = NetworkService.instance;

  Future<void> signIn(String role, {String program = 'frc'}) async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(UserModel(
        id: 'me',
        name: 'Noa',
        role: role,
        teamNumber: 1937,
        program: program,
      ).toMap()),
      'elysium_offline_credentials': json.encode({'noa': 'only-in-tests'}),
    });
    await AuthService.instance.restoreSession();
  }

  setUp(() async {
    BlobStore.debugInstance = MemoryBlobStore();
    await signIn('Leader');
    await LocaleService.instance.setLocale(const Locale('en'));
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
    CurrentEvent.instance.debugSet([event], event);
    network.forgetAdmin();
    SharingQuestion.debugReset();
    SharedAssignmentsPage.debugLoad = (_) async => SharedPlan.fromJson(answer);
  });
  tearDown(() => SharedAssignmentsPage.debugLoad = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> show(WidgetTester tester, Widget page,
      {double width = 360, double height = 740}) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
      theme: Elysium.theme(),
      builder: (context, child) => Directionality(
        textDirection: LocaleService.instance.isHebrew
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: child!,
      ),
      home: page,
    ));
    await settle(tester);
  }

  /// In both languages, on a phone and wide: nothing too long, and nothing
  /// that was forgotten in English.
  Future<void> everywhere(WidgetTester tester, Widget Function() page,
      {List<String> english = const []}) async {
    for (final language in ['en', 'he']) {
      await LocaleService.instance.setLocale(Locale(language));
      for (final width in [320.0, 1100.0]) {
        await show(tester, page(), width: width);
        expect(tester.takeException(), isNull, reason: '$language $width');
        for (final text in english) {
          expect(find.textContaining(text),
              language == 'en' ? findsWidgets : findsNothing,
              reason: text);
        }
      }
    }
  }

  AllTeamsData forms(SharedForms kind) => AllTeamsData([
        {
          kind.id: 'x',
          'uniqueKey': 'x',
          'competition': event.id,
          'scouterId': 'team:1690',
          'scouterName': 'Dana, 1690',
          'scoutingTeam': 1690,
          'teamNum': 1690,
          'matchNum': 3,
          'matchLevel': 'qm',
          'matchSet': 1,
          'createdAt': '2027-01-02T10:00:00Z',
        },
      ]);
  Widget page() => Scaffold(
        body: SharedScoutingPage(
          competition: event,
          load: (kind) async => forms(kind),
        ),
      );

  group('The question', () {
    const home = SharingQuestion(child: Scaffold(body: Text('home')));

    testWidgets('comes again after the Yes of V3.2, and says why',
        (tester) async {
      network.debugSetSharing(true, level: 1);
      await show(tester, home);
      expect(find.text(question), findsOneWidget);
      expect(find.text('There is more to share now.'), findsOneWidget);
      expect(find.textContaining('Super and Pit forms'), findsOneWidget);
    });

    testWidgets('does not say that to who was never asked', (tester) async {
      network.debugSetSharing(null);
      await show(tester, home);
      expect(find.text(question), findsOneWidget);
      expect(find.text('There is more to share now.'), findsNothing);
    });

    testWidgets('comes for an FTC Leader, with match forms only',
        (tester) async {
      await signIn('Leader', program: 'ftc');
      network.debugSetSharing(null);
      await show(tester, home);
      expect(find.text(question), findsOneWidget);
      expect(find.textContaining('match forms'), findsOneWidget);
      expect(find.textContaining('Pit'), findsNothing);
    });

    testWidgets('does not come after a No or the new Yes', (tester) async {
      for (final answer in [true, false]) {
        network.debugSetSharing(answer);
        await show(tester, home);
        expect(find.text(question), findsNothing);
      }
    });

    testWidgets('fits in Hebrew', (tester) async {
      network.debugSetSharing(true, level: 1);
      await everywhere(tester, () {
        SharingQuestion.debugReset();
        return home;
      }, english: [question, 'There is more']);
    });
  });

  group('The Shared section', () {
    for (final (role, program, level, tabs) in [
      ('Leader', 'frc', 2, ['Match', 'Super', 'Pit', 'Assignments']),
      ('Strategy', 'frc', 2, ['Match', 'Super', 'Pit']),
      ('Leader', 'ftc', 2, ['Match', 'Assignments']),
      ('Leader', 'frc', 1, <String>[]),
    ]) {
      testWidgets('of a $role in $program at level $level', (tester) async {
        await signIn(role, program: program);
        network.debugSetSharing(true, level: level);
        await show(tester, page());
        for (final tab in ['Super', 'Pit', 'Assignments']) {
          expect(find.text(tab),
              tabs.contains(tab) ? findsOneWidget : findsNothing,
              reason: tab);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('shows the scout\'s first name and team, and nothing to edit',
        (tester) async {
      network.debugSetSharing(true);
      for (final tab in ['Super', 'Pit']) {
        await show(tester, page());
        await tester.tap(find.text(tab));
        await settle(tester);
        if (find.textContaining('Dana, 1690').evaluate().isEmpty) {
          await tester.tap(find.textContaining('1690').first);
          await settle(tester);
        }
        expect(find.textContaining('Dana, 1690'), findsWidgets, reason: tab);
        for (final icon in [
          Icons.edit_rounded,
          Icons.edit_outlined,
          Icons.delete_outline_rounded,
        ]) {
          expect(find.byIcon(icon), findsNothing);
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('fits, and so does What is shared', (tester) async {
      network.debugSetSharing(true);
      await everywhere(tester, page, english: ['Assignments']);
      await everywhere(tester, () => const WhatIsSharedPage());
      await signIn('Leader', program: 'ftc');
      await everywhere(tester, () => const WhatIsSharedPage());
      expect(find.textContaining('Pit'), findsNothing);
    });
  });

  group('The shared plan', () {
    const plans = Scaffold(body: SharedAssignmentsPage(competition: event));

    test('has people of other teams with their team', () {
      final plan = SharedPlan.fromJson(answer);
      expect(plan.coordinators, ['Dana, 1690']);
      expect(plan.rows.single['user_name'], 'Noa, 1690');
      expect(plan.people.map((p) => p.name),
          ['Noa, 1690', 'Rotem, 5990', 'Tal, 5990']);
      final old = SharedPlan.fromJson(const {});
      expect(old.coordinator, isFalse);
      expect([...old.rows, ...old.people], isEmpty);
    });

    test('never takes somebody from a match of the own team', () {
      final plan = SharedPlan.fromJson(answer);
      final auto = AutoAssign.plan(
        competitionId: event.id,
        matches: [qual(1), qual(2)],
        members: plan.people,
        existing: plan.existing(event.id),
        replaceOwn: true,
      );
      Set<String> inMatch(int n) => {
            for (final p in auto.added)
              if (p.assignment.matchNumber == n) p.member.id,
          };
      expect(inMatch(1), {'a', 'b'}); // c works for the own team
      expect(inMatch(2), {'a', 'b', 'c'});
      expect(auto.replaced, 1); // only the plan's own row
    });

    testWidgets('only who makes it can change it', (tester) async {
      await show(tester, plans);
      expect(find.textContaining('Dana, 1690'), findsOneWidget);
      expect(find.text('Scouts your team gives: 1'), findsOneWidget);
      expect(find.text('Auto-assign'), findsOneWidget);
      expect(find.text('Change one match'), findsOneWidget);

      SharedAssignmentsPage.debugLoad = (_) async =>
          SharedPlan.fromJson({...answer, 'coordinator': false, 'pool': null});
      await show(tester, plans);
      expect(find.text('Auto-assign'), findsNothing);
      expect(find.text('Change one match'), findsNothing);
      expect(find.text('Choose'), findsOneWidget);
    });

    testWidgets('the saved copy can be read but not changed', (tester) async {
      SharedAssignmentsPage.debugLoad =
          (_) async => SharedPlan.fromJson(answer, saved: true);
      await show(tester, plans);
      expect(find.text('No internet: showing the copy saved on this device.'),
          findsOneWidget);
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Auto-assign'))
              .onPressed,
          isNull);
    });

    testWidgets('a Leader gives scouts', (tester) async {
      Set<String>? saved;
      await show(
        tester,
        GiveScoutsPage(
          event: event.id,
          given: const {'me', 'left'},
          load: () async => const [
            TeamMember(id: 'me', name: 'Ori Cohen', role: 'Leader'),
            TeamMember(id: 'x', name: 'Bar Levi', role: 'Scouter'),
          ],
          save: (ids) async => saved = {...ids},
        ),
      );
      await tester.tap(find.text('Bar Levi'));
      await settle(tester);
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(saved, {'me', 'x'}); // not the account that is gone
    });

    testWidgets('one match by hand: add and remove', (tester) async {
      var rows = [...answer['plan'] as List];
      await show(
        tester,
        SharedMatchPage(
          competition: event,
          matches: [qual(1), qual(2)],
          plan: SharedPlan.fromJson(answer),
          save: (match, next) async {
            rows = [
              for (final (who, a) in next)
                planned(who.id, who.name.split(',').first, 1, a.matchNumber,
                    a.teamNumber, a.kind),
            ];
            return SharedPlan.fromJson({...answer, 'plan': rows});
          },
        ),
      );
      expect(find.text('Noa, 1690'), findsOneWidget);
      await tester.tap(find.byTooltip('Add').first);
      await settle(tester);
      // Noa is in this match already, and Tal scouts for the own team.
      expect(find.text('Rotem, 5990'), findsOneWidget);
      expect(find.text('Tal, 5990'), findsNothing);
      await tester.tap(find.text('Rotem, 5990'));
      await settle(tester);
      expect({for (final r in rows) (r['assigned_to'], r['team_number'])},
          {('a', 2231), ('b', 1690)});
      await tester.tap(find.byTooltip('Remove').last);
      await settle(tester);
      expect([for (final r in rows) r['assigned_to']], ['b']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('all its pages fit in both languages', (tester) async {
      final plan = SharedPlan.fromJson(answer);
      await everywhere(tester, () => plans,
          english: ['Makes the plan', 'Scouts your team gives', 'Choose']);
      await everywhere(
        tester,
        () => GiveScoutsPage(
          event: event.id,
          given: const {},
          load: () async => plan.people,
        ),
        english: ['Other teams see', 'Save'],
      );
      await everywhere(
        tester,
        () => SharedMatchPage(
            competition: event, matches: [qual(1), qual(2)], plan: plan),
        english: ['Change one match'],
      );
    });

    testWidgets('the automatic plan of all teams', (tester) async {
      List<(TeamMember, MatchAssignment)>? saved;
      final plan = SharedPlan.fromJson(answer);
      Widget auto() => AutoAssignPage(
            event: TbaEvent(key: event.id, name: event.name),
            matches: [qual(1), qual(2)],
            members: plan.people,
            shared: SharedAutoAssign(
              existing: plan.existing(event.id),
              scouting: const [],
              superScouting: const [],
              save: (clear, rows) async {
                expect(clear, hasLength(2));
                saved = rows;
                return rows.length;
              },
            ),
          );
      await everywhere(tester, auto, english: ['from their own team']);
      final t = LocaleService.instance.text;
      await show(tester, auto(), height: 3000);
      await tester.tap(find.text(t('Preview')));
      await settle(tester);
      expect(find.textContaining('null'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(t('Assign')));
      await settle(tester);
      await tester.tap(find.text(t('Replace')));
      await settle(tester);
      expect(saved, isNotEmpty);
    });
  });

  test('the Hebrew count works with and without Super', () async {
    await LocaleService.instance.setLocale(const Locale('he'));
    final t = LocaleService.instance.text;
    expect(t('2 per robot: 5 matches'), startsWith('2 לכל'));
    expect(t('2 + 1 per robot: 5 matches'), startsWith('2 + 1 לכל'));
  });

  group('Admins choose who makes the plan', () {
    final calls = <String>[];
    Widget admins() => CoordinatorsPage(
          events: (ftc) async => [
            TbaEvent(
                key: ftc ? '2627-ILCMP' : event.id,
                name: ftc ? 'Israel Championship' : 'Event'),
          ],
          load: (id, ftc) async => ftc
              ? const []
              : const [
                  (id: 'l1', name: 'Dana', team: 1690, on: false),
                  (id: 'l2', name: 'Amit', team: 5990, on: true),
                ],
          save: (id, who, on, ftc) async => calls.add('$id $who $on $ftc'),
        );

    testWidgets('with a switch for every Leader', (tester) async {
      calls.clear();
      await show(tester, admins());
      expect(find.byType(Switch), findsNWidgets(2));
      await tester.tap(find.byType(Switch).first);
      await settle(tester);
      expect(calls, ['2027test l1 true false']);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
      await tester.tap(find.text('FTC'));
      await settle(tester);
      expect(find.byType(Switch), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits in both languages', (tester) async {
      await everywhere(tester, admins);
    });
  });
}
