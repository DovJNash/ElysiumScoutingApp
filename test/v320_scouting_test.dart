import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/app_navigation.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/assigned_match_card.dart';
import 'package:frc_scouting_app/widgets/question_form.dart';
import 'package:frc_scouting_app/widgets/question_view.dart';
import 'package:frc_scouting_app/widgets/responsive_counter_pad.dart';
import 'package:frc_scouting_app/widgets/role_home.dart';
import 'package:frc_scouting_app/widgets/scout_hub.dart';
import 'package:frc_scouting_app/widgets/scout_match_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.2: the Scouting page begins with the next match to scout, and counters
/// start at 0.
const event = CompetitionInfo(
  id: '2026test',
  name: 'Event',
  teams: [
    TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
    TeamInfo(number: 2230, name: 'General Angels', logoUrl: ''),
    TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: ''),
  ],
);

MatchAssignment scout(int number, int team, {bool isSuper = false}) =>
    MatchAssignment(
      competitionId: event.id,
      matchLevel: 'qm',
      setNumber: 1,
      matchNumber: number,
      teamNumber: team,
      kind: isSuper ? MatchAssignment.superScouting : MatchAssignment.scouting,
    );

/// Match [n] starts [minutes] from now; the ones before now were played.
TbaMatch qual(int n, int minutes) => TbaMatch(
      key: '${event.id}_qm$n',
      competitionKey: event.id,
      matchLevel: 'qm',
      matchNumber: n,
      setNumber: 1,
      redTeams: const [1937, 254, 1690],
      blueTeams: const [5951, 2230, 4590],
      scheduledAt: DateTime.now().add(Duration(minutes: minutes, seconds: -20)),
      redScore: minutes < 0 ? 80 : null,
      blueScore: minutes < 0 ? 64 : null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ScheduleService.instance.watch(() => null);

  final matches = [
    qual(1, -60),
    qual(2, -40),
    qual(3, 6),
    qual(4, 12),
    qual(5, 20),
  ];

  Future<void> signIn(String role, [List<MatchAssignment> mine = const []]) {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(id: 'me', name: 'Noa', role: role, teamNumber: 1937).toMap(),
      ),
      'tba_matches_${event.id}':
          json.encode([for (final m in matches) m.toJson()]),
      'elysium_match_assignments_me':
          json.encode([for (final a in mine) a.toMap()]),
    });
    return AuthService.instance.restoreSession();
  }

  setUp(() async {
    await signIn('Scouter');
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    FormLibrary.instance.debugSet([
      FormFile.tryDecode(
          File('assets/forms/frc-2026-match.json').readAsStringSync())!,
    ]);
    await FormDrafts.instance.debugReset();
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
    EventMatches.instance.debugSet(event.id, matches);
    CurrentEvent.instance.debugSet([event], event);
    AppNavigation.scoutRequest.value = null;
    ScoutHub.request.value = null;
  });
  tearDownAll(() => DataRepository.instance.scouting = []);

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(ListenableBuilder(
      listenable: LocaleService.instance,
      builder: (_, __) => MaterialApp(
        theme: Elysium.theme(),
        home: Directionality(
          textDirection: LocaleService.instance.isHebrew
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: Scaffold(body: page),
        ),
      ),
    ));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// The match numbers of the cards under the next match, from top to bottom.
  List<int> cards(WidgetTester tester) => [
        for (final c in tester
            .widgetList<AssignedMatchCard>(find.byType(AssignedMatchCard)))
          c.assignment.matchNumber,
      ];

  group('The Scouting page', () {
    for (final isSuper in [false, true]) {
      testWidgets(
          'has the next match on top, then the others in order '
          '(${isSuper ? 'Super' : 'Match'})', (tester) async {
        size(tester, 360, 3000);
        final picked = <MatchAssignment>[];
        await show(
          tester,
          AssignedMatchesPage(
            competition: event,
            superScouting: isSuper,
            assignments: [
              scout(5, 2230, isSuper: isSuper),
              scout(2, 1690, isSuper: isSuper),
              scout(4, 254, isSuper: isSuper),
              scout(3, 1690, isSuper: isSuper),
            ],
            onPick: (a, _) => picked.add(a),
          ),
        );
        final next =
            tester.widget<NextMatchToScout>(find.byType(NextMatchToScout));
        expect(next.assignment.matchNumber, 3);
        expect(find.text('Your next match'), findsOneWidget);
        expect(find.text('Qualification 3'), findsOneWidget);
        expect(find.text('in 6 min'), findsOneWidget);
        // The coming ones in order, and at the end what was played already.
        expect(cards(tester), [4, 5, 2]);
        double top(Finder what) => tester.getTopLeft(what).dy;
        expect(top(find.byType(NextMatchToScout)),
            lessThan(top(find.byType(AssignedMatchCard).first)));
        expect(top(find.text('Not sent yet')),
            greaterThan(top(find.byType(AssignedMatchCard).at(1))));

        await tester.tap(find.text('Start scouting'));
        expect(picked.single.matchNumber, 3);
        expect(picked.single.teamNumber, 1690);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('goes on to the next one when a form was sent', (tester) async {
      size(tester, 360, 3000);
      DataRepository.instance.scouting = [
        matchEntry(
          FormLibrary.instance.formFor(FormKind.match, event.id)!,
          FormAnswers()..setCount('shot', 12, teleopPeriod),
          FormStamp(
            id: 'a',
            uniqueKey: 'a',
            competition: event.id,
            scouterId: 'me',
            scouterName: 'Noa',
            team: 1690,
            seconds: 200,
            createdAt: '2026-12-24T10:00:00Z',
          ),
          (level: 'qm', set: 1, number: 3),
        ),
      ];
      await show(
        tester,
        AssignedMatchesPage(
          competition: event,
          assignments: [scout(3, 1690), scout(4, 254)],
          onPick: (_, __) {},
        ),
      );
      expect(find.text('Qualification 4'), findsOneWidget);
      expect(cards(tester), isEmpty);
      expect(find.text('Already submitted (1)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('has no next match when all of them were played',
        (tester) async {
      size(tester, 360, 3000);
      await show(
        tester,
        AssignedMatchesPage(
          competition: event,
          assignments: [scout(2, 254), scout(1, 1690)],
          onPick: (_, __) {},
        ),
      );
      expect(find.byType(NextMatchToScout), findsNothing);
      expect(find.text('Your next match'), findsNothing);
      expect(cards(tester), [1, 2]);
      await tester.pumpWidget(const SizedBox());
    });

    for (final language in ['en', 'he']) {
      for (final width in [360.0, 1280.0]) {
        testWidgets('fits $width wide ($language)', (tester) async {
          size(tester, width, 900);
          await LocaleService.instance.setLocale(Locale(language));
          await show(
            tester,
            AssignedMatchesPage(
              competition: event,
              assignments: [scout(3, 1690), scout(4, 254), scout(1, 2230)],
              onPick: (_, __) {},
            ),
          );
          expect(find.byType(NextMatchToScout), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('shows it for Match and for Super', (tester) async {
      size(tester, 360, 3000);
      await signIn('Leader', [
        scout(4, 254),
        scout(3, 1690),
        scout(5, 2230, isSuper: true),
        scout(4, 1690, isSuper: true),
      ]);
      await show(tester, const ScoutHub());
      NextMatchToScout next() =>
          tester.widget<NextMatchToScout>(find.byType(NextMatchToScout));
      expect(next().assignment.matchNumber, 3);
      expect(next().assignment.isSuper, isFalse);
      await tester.tap(find.text('Super'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(next().assignment.matchNumber, 4);
      expect(next().assignment.isSuper, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is as before without assignments', (tester) async {
      size(tester, 360, 900);
      await signIn('Leader');
      await show(tester, const ScoutHub());
      expect(find.byType(NextMatchToScout), findsNothing);
      expect(find.byType(ScoutMatchPicker), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await signIn('Scouter');
      await show(tester, const ScoutHub());
      expect(find.byType(NextMatchToScout), findsNothing);
      expect(find.text('No matches assigned to you here'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Counters', () {
    const question = FormQuestion(
      key: 'fuel',
      kind: QuestionKind.counter,
      label: FormText('How many?'),
    );

    Future<FormAnswers> showCounter(WidgetTester tester) async {
      final answers = FormAnswers();
      await show(
        tester,
        StatefulBuilder(
          builder: (context, setState) => QuestionView(
            question: question,
            answers: answers,
            onChanged: () => setState(() {}),
          ),
        ),
      );
      return answers;
    }

    testWidgets('show 0 before the first tap, and nothing is saved yet',
        (tester) async {
      final answers = await showCounter(tester);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('\u2013'), findsNothing);
      // Not a 0 in the averages.
      expect(answers.has('fuel'), isFalse);
    });

    testWidgets('left at 0, are sent as 0 in a Super or pit form',
        (tester) async {
      const file = FormFile(
        kind: FormKind.pit,
        season: 2027,
        version: 1,
        questions: [question],
      );
      FormAnswers? sent;
      await show(
        tester,
        QuestionForm(
          kind: FormKind.pit,
          competition: event,
          team: event.teams.first,
          form: TeamForm(file, null, file.questions),
          preview: true,
          onLeave: () {},
          onSubmit: (answers, _) async {
            sent = answers;
            return true;
          },
        ),
      );
      await tester.tap(find.byType(FilledButton).last);
      await tester.pump();
      expect(sent?.count('fuel'), 0);
      expect(sent?.has('fuel'), isTrue);
    });

    testWidgets('stay at 0 with the minus button', (tester) async {
      final answers = await showCounter(tester);
      await tester.tap(find.text('\u2212'));
      await tester.pump();
      await tester.tap(find.text('\u2212'));
      await tester.pump();
      expect(find.text('0'), findsOneWidget);
      expect(answers.count('fuel'), 0);
      await tester.tap(find.text('\u2066+1\u2069'));
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      expect(answers.count('fuel'), 1);
    });

    testWidgets('a typed "-3" stays at 0', (tester) async {
      var value = 0;
      await show(
        tester,
        StatefulBuilder(
          builder: (context, setState) => ResponsiveCounterPad(
            label: 'How many?',
            value: value,
            extraDeltas: const [-10, 10],
            onChanged: (n) => setState(() => value = n),
          ),
        ),
      );
      expect(find.text('0'), findsOneWidget);
      await tester.tap(find.text('0'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '-3');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(value, 0);

      await tester.tap(find.text('0'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '4');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(value, 4);
      // -10 from 4 ends at 0.
      await tester.tap(find.text('-10'));
      await tester.pump();
      expect(value, 0);
    });
  });
}
