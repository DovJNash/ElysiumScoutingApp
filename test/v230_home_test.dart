import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/app_navigation.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/event_work.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/match_plan_service.dart';
import 'package:frc_scouting_app/services/match_reminder_service.dart';
import 'package:frc_scouting_app/services/pick_list_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/app_back.dart';
import 'package:frc_scouting_app/widgets/role_home.dart';
import 'package:frc_scouting_app/widgets/role_shell.dart';
import 'package:frc_scouting_app/widgets/scout_hub.dart';
import 'package:frc_scouting_app/widgets/strategy_section.dart';

const event = CompetitionInfo(
  id: '2026test',
  name: 'Event',
  teams: [
    TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
    TeamInfo(number: 2230, name: 'General Angels', logoUrl: ''),
    TeamInfo(number: 5951, name: 'Makers Assemble', logoUrl: ''),
    TeamInfo(number: 4590, name: 'GreenBlitz', logoUrl: ''),
    TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: ''),
    TeamInfo(number: 3075, name: 'Ha-Dream Team', logoUrl: ''),
  ],
);

Future<void> signIn(String role) async {
  SharedPreferences.setMockInitialValues({
    'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
      UserModel(id: 'me', name: 'Noa', role: role, teamNumber: 1937).toMap(),
    ),
  });
  await AuthService.instance.restoreSession();
}

ScoutingEntry form(int team, int number, {String by = 'me'}) => matchEntry(
      FormLibrary.instance.formFor(FormKind.match, event.id)!,
      FormAnswers()..setCount('shot', 12, teleopPeriod),
      FormStamp(
        id: '$by-$team-$number',
        uniqueKey: '$by-$team-$number',
        competition: event.id,
        scouterId: by,
        scouterName: by,
        team: team,
        seconds: 200,
        createdAt: '2026-12-24T10:00:00Z',
      ),
      (level: 'qm', set: 1, number: number),
    );

MatchAssignment scout(int number, int team,
        {String level = 'qm', String kind = MatchAssignment.scouting}) =>
    MatchAssignment(
      competitionId: event.id,
      matchLevel: level,
      setNumber: 1,
      matchNumber: number,
      teamNumber: team,
      kind: kind,
    );

/// Match [n] starts [minutes] from now; the ones before now were played.
TbaMatch qual(int n, int minutes, List<int> red, List<int> blue) => TbaMatch(
      key: '2026test_qm$n',
      competitionKey: '2026test',
      matchLevel: 'qm',
      matchNumber: n,
      setNumber: 1,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: DateTime.now().add(Duration(minutes: minutes, seconds: -20)),
      redScore: minutes < 0 ? 80 : null,
      blueScore: minutes < 0 ? 64 : null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The app asks for the schedule every 2 minutes for as long as it runs.
  ScheduleService.instance.watch(() => null);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    FormLibrary.instance.debugSet([
      FormFile.tryDecode(
          File('assets/forms/frc-2026-match.json').readAsStringSync())!,
    ]);
    await FormDrafts.instance.debugReset();
    DataRepository.instance.scouting = [];
    EventNumbers.instance.debugOpen(event);
    EventMatches.instance.debugSet(event.id, [
      qual(1, -60, [1937, 254, 1690], [5951, 2230, 4590]),
      qual(2, -40, [254, 1690, 5951], [2230, 4590, 3075]),
      qual(3, 6, [5951, 2230, 254], [1690, 4590, 3075]),
      qual(4, 12, [1937, 2230, 3075], [1690, 254, 4590]),
      qual(5, 20, [5951, 1690, 3075], [2230, 254, 4590]),
    ]);
    EventWork.instance.debugSet(event.id);
    final picks = <int, Map<String, dynamic>>{};
    PickListService.instance
      ..debugReset()
      ..debugCall = (event, since, changes) async {
        for (final c in changes) {
          picks[c['robot'] as int] = {
            'position': 0.0,
            ...?picks[c['robot']],
            ...c,
          };
        }
        return {'now': '1', 'rows': picks.values.toList()};
      };
    MatchPlanService.instance
      ..debugReset()
      ..debugCall = (function, params) async => [
            {
              'match': 'qm4',
              'plan': {'text': 'Stay on the left'},
              'version': 1,
              'updated_name': 'Dana',
            },
          ];
    AppNavigation.sectionRequest.value = null;
    AppNavigation.scoutRequest.value = null;
    AppNavigation.pickMatchRequest.value = false;
    ScoutHub.request.value = null;
  });

  tearDownAll(() => DataRepository.instance.scouting = []);

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, [Widget? screen]) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: screen ?? const RoleHome(competition: event)),
    ));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Every text on the screen, from top to bottom (not the numbers that
  /// stand in for a logo).
  List<String> texts(WidgetTester tester) => [
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if ((t.data ?? '').replaceAll(RegExp('[\u2066-\u2069]'), '')
              case final text when int.tryParse(text) == null)
            text,
      ];

  group('The Scouter', () {
    testWidgets('sees the next match, its robot, the countdown and Start',
        (tester) async {
      size(tester, 375, 812);
      await signIn('Scouter');
      DataRepository.instance.scouting = [form(254, 1)];
      EventWork.instance.debugSet(event.id, mine: [
        scout(4, 254),
        scout(1, 254),
        scout(3, 1690),
        scout(2, 2230),
        scout(5, 3075, kind: MatchAssignment.superScouting),
      ]);
      await show(tester);
      final seen = texts(tester);
      expect(seen.take(6), [
        'Your next match',
        'Qualification 3',
        'in 6 min',
        '1690 — Orbit',
        'Blue alliance',
        'Start scouting',
      ]);
      expect(seen, contains('Qualification 4 · in 12 min'));
      expect(seen, contains('3075 — Ha-Dream Team · Super Scouting'));
      expect(seen, contains('1 / 5 done'));
      // Played, and not sent.
      expect(seen, contains('2230 — General Angels · The match was played'));

      await tester.tap(find.text('Start scouting'));
      expect(AppNavigation.scoutRequest.value!.teamNumber, 1690);
      expect(AppNavigation.sectionRequest.value, 'Scout');

      // The plan for our next match, without any number of a team.
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pump();
      expect(texts(tester), contains('Plan by Dana'));
      expect(find.text('Pick list'), findsNothing);
    });

    testWidgets('continues a form that was started', (tester) async {
      size(tester, 375, 812);
      await signIn('Scouter');
      await FormDrafts.instance.debugReset();
      await FormDrafts.instance.open();
      FormDraft draft(int number, int team) => FormDraft(
            kind: FormKind.match,
            competition: event.id,
            level: 'qm',
            set: 1,
            number: number,
            team: team,
            formRef: 'frc-2026-match@1',
            answers: FormAnswers()..setCount('shot', 3, autoPeriod),
          );
      FormDrafts.instance
        ..save(draft(3, 1690))
        ..save(draft(2, 254));
      EventWork.instance.debugSet(event.id, mine: [scout(3, 1690)]);
      await show(tester);
      // The next match was started already: the button continues it.
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Start scouting'), findsNothing);
      expect(
          texts(tester), contains('254 — The Cheesy Poofs · Unfinished form'));
      await tester.tap(find.textContaining('Unfinished form'));
      expect(AppNavigation.scoutRequest.value!.matchNumber, 2);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('without assignments can choose a match', (tester) async {
      size(tester, 375, 812);
      await signIn('Scouter');
      await show(tester);
      await tester.tap(find.text('Choose a match myself'));
      expect(AppNavigation.pickMatchRequest.value, isTrue);
      expect(AppNavigation.sectionRequest.value, 'Scout');
    });
  });

  group('Strategy', () {
    testWidgets('sees our next match and the top of the pick list',
        (tester) async {
      for (final (width, height) in [(375.0, 1000.0), (1280.0, 800.0)]) {
        size(tester, width, height);
        await signIn('Strategy');
        DataRepository.instance.scouting = [form(1690, 1), form(254, 1)];
        EventNumbers.instance.debugOpen(event);
        await PickListService.instance.open(event.id);
        PickListService.instance.change({
          254: {'position': 1.0},
          1690: {'position': 2.0, 'taken': true},
          2230: {'position': 3.0, 'do_not_pick': true},
          5951: {'position': 4.0},
        });
        await PickListService.instance.sync();
        await show(tester);
        final seen = texts(tester);
        expect(seen, contains('Our next match'));
        expect(seen, contains('Qualification 4'));
        expect(seen, contains('in 12 min'));
        // Taken and unwanted teams are not the best ones left.
        final top = seen.where((t) => t.contains(' — ')).toList();
        expect(top, ['254 — The Cheesy Poofs', '5951 — Makers Assemble']);
        await tester.tap(find.text('Whole list'));
        expect(AppNavigation.sectionRequest.value, 'Strategy');
        expect(StrategySection.tab.value, StrategyTab.picks);
        await tester.tap(find.text('All our matches'));
        expect(StrategySection.tab.value, StrategyTab.plans);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('The Leader', () {
    testWidgets('sees whose forms are missing and what nobody scouted',
        (tester) async {
      for (final (width, height) in [(375.0, 1400.0), (1280.0, 900.0)]) {
        size(tester, width, height);
        await signIn('Leader');
        DataRepository.instance.scouting = [
          form(254, 1, by: 'dana'),
          form(1690, 2, by: 'yoav'),
          form(5951, 2, by: 'noam'),
        ];
        EventNumbers.instance.debugOpen(event);
        EventWork.instance.debugSet(event.id, team: [
          PersonAssignment('dana', 'Dana', scout(1, 254)),
          PersonAssignment('dana', 'Dana', scout(2, 2230)),
          PersonAssignment('noam', 'Noam', scout(1, 1690)),
          PersonAssignment('noam', 'Noam', scout(2, 4590)),
          // Sent, not played yet, and practice: nothing is missing.
          PersonAssignment('yoav', 'Yoav', scout(2, 1690)),
          PersonAssignment('yoav', 'Yoav', scout(4, 1690)),
          PersonAssignment('yoav', 'Yoav', scout(1, 1690, level: 'pm')),
        ]);
        await show(
          tester,
          RoleHome(competition: event, tools: [
            ('Submitted forms', (_) => const Scaffold(body: Text('The page'))),
          ]),
        );
        final seen = texts(tester);
        expect(
            seen, contains('Qualification 1 (1690), Qualification 2 (4590)'));
        expect(seen, contains('Qualification 2 (2230)'));
        expect(seen, isNot(contains('Yoav')));
        expect(seen.indexOf('Noam'), lessThan(seen.indexOf('Dana')));

        // Nobody scouted these; the ones that play first are on top.
        expect(seen, contains('Nobody scouted them yet'));
        expect(seen.where((t) => t.contains(' — ')).toList(), [
          '2230 — General Angels',
          '3075 — Ha-Dream Team',
          '4590 — GreenBlitz',
        ]);
        expect(seen, contains('Qualification 3 · in 6 min'));
        expect(seen, contains('Our next match'));
        await tester.tap(find.text('Submitted forms'));
        await tester.pumpAndSettle();
        expect(find.text('The page'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('sees when everything arrived', (tester) async {
      size(tester, 375, 1400);
      await signIn('Leader');
      DataRepository.instance.scouting = [
        for (final t in event.teams) form(t.number, 1, by: 'dana'),
      ];
      EventNumbers.instance.debugOpen(event);
      EventWork.instance.debugSet(event.id, team: [
        PersonAssignment('dana', 'Dana', scout(1, 254)),
      ]);
      await show(tester);
      expect(find.text('Everyone sent their forms.'), findsOneWidget);
      expect(find.text('Every team has at least one form.'), findsOneWidget);
    });
  });

  group('The reminder of a match', () {
    for (final sent in [true, false]) {
      testWidgets(
          sent
              ? 'does not come after the form of that match was sent'
              : 'waits until the open form is closed', (tester) async {
        size(tester, 375, 812);
        await signIn('Scouter');
        CurrentEvent.instance.debugSet([event], event);
        // Match 3 starts in a minute, so its reminder is due.
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('elysium_match_assignments_me',
            json.encode([scout(3, 1690).toMap()]));
        await prefs.setString(
            'tba_matches_${event.id}',
            json.encode([
              qual(3, 1, [5951, 2230, 254], [1690, 4590, 3075]).toJson(),
            ]));
        final open = ValueNotifier(true);
        await tester.pumpWidget(MaterialApp(
          home: RoleShell(destinations: [
            ShellDestination(
              icon: Icons.circle_outlined,
              selectedIcon: Icons.circle,
              label: 'Home',
              builder: (_) => ValueListenableBuilder(
                valueListenable: open,
                builder: (_, open, __) => open
                    ? const FormFocusMarker(child: Text('A form'))
                    : const Text('No form'),
              ),
            ),
          ]),
        ));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(
            MatchReminderService.instance.due?.matchTitle, 'Qualification 3');
        expect(find.text('Your match is starting'), findsNothing);

        if (sent) DataRepository.instance.scouting = [form(1690, 3)];
        open.value = false;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.text('Your match is starting'),
            sent ? findsNothing : findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('The sections', () {
    Widget shell() => MaterialApp(
          home: RoleShell(destinations: [
            for (final (label, icon) in [
              ('Home', Icons.home_outlined),
              ('Scout', Icons.assignment_outlined),
              ('Data', Icons.bar_chart_outlined),
              ('Strategy', Icons.format_list_numbered_rounded),
              ('Event', Icons.calendar_month_outlined),
            ])
              ShellDestination(
                icon: icon,
                selectedIcon: icon,
                label: label,
                builder: (_) => TextField(key: ValueKey(label)),
              ),
          ]),
        );

    testWidgets('are at the bottom of a phone and the side of a laptop',
        (tester) async {
      CurrentEvent.instance.debugSet([event], event);
      await signIn('Leader');
      size(tester, 375, 812);
      await tester.pumpWidget(shell());
      await tester.pump();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      await tester.tap(find.text('Data'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const ValueKey('Data')), 'kept');

      // A wider window: the same page, with what was typed.
      size(tester, 1280, 800);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.text('kept'), findsOneWidget);

      // The home screen opens a section by its name.
      AppNavigation.openSection('Strategy');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('Strategy')), findsOneWidget);
      expect(AppNavigation.sectionRequest.value, isNull);
      expect(find.text('kept'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('fit in Hebrew, also on a low window', (tester) async {
      CurrentEvent.instance.debugSet([event], event);
      await signIn('Leader');
      await LocaleService.instance.setLocale(const Locale('he'));
      for (final (width, height) in [(320.0, 568.0), (900.0, 380.0)]) {
        size(tester, width, height);
        await tester.pumpWidget(shell());
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });
  });
}
