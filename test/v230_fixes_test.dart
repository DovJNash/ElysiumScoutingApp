// What the code review of V2.3 found: each of these went wrong before.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/filled_form.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/leader_home_screen.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_plan_service.dart';
import 'package:frc_scouting_app/services/offline_bundle.dart';
import 'package:frc_scouting_app/services/pick_list_service.dart';
import 'package:frc_scouting_app/widgets/match_plan_view.dart';
import 'package:frc_scouting_app/widgets/pick_list_view.dart';
import 'package:frc_scouting_app/widgets/question_view.dart';
import 'package:frc_scouting_app/widgets/question_form.dart';

import 'v230_strategy_test.dart' show FakeServer, event, form, qual;

Future<void> signIn(String role, {String id = 'me', int team = 1937}) async {
  SharedPreferences.setMockInitialValues({
    'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
      UserModel(id: id, name: 'Noa', role: role, teamNumber: team).toMap(),
    ),
  });
  await AuthService.instance.restoreSession();
}

FormFile fileOf(String kind) => FormFile.tryDecode(
    File('assets/forms/frc-2026-$kind.json').readAsStringSync())!;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final list = PickListService.instance;
  final plans = MatchPlanService.instance;
  final match = qual(12, [1937, 254, 1690], [5951, 2230, 4590]);
  late FakeServer server;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    await FormDrafts.instance.debugReset();
    FormSettingsService.instance.debugSet({});
    FormLibrary.instance
        .debugSet([fileOf('match'), fileOf('super'), fileOf('pit')]);
    DataRepository.instance.scouting = [
      form(1690, 1, teleop: 50, climb: 'L3'),
      form(254, 1, teleop: 30),
    ];
    EventNumbers.instance.debugOpen(event);
    server = FakeServer();
    list.debugReset();
    list.debugCall = server.pickList;
    plans.debugReset();
    plans.debugCall = server.plan;
  });

  tearDown(
      () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
  tearDownAll(() => DataRepository.instance.scouting = []);

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await tester.pumpAndSettle();
  }

  /// Puts teams on the list, best first.
  void listed(List<int> robots) {
    for (final (i, robot) in robots.indexed) {
      server.change({'robot': robot, 'position': i + 1.0}, by: 'Dana');
    }
  }

  group('The pick list', () {
    testWidgets('a note somebody else writes meanwhile is not lost',
        (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      listed([254, 1690]);
      await show(tester, const PickListView(competition: event));
      await tester.tap(find.textContaining('The Cheesy Poofs'));
      await tester.pumpAndSettle();

      server.change({'robot': 254, 'notes': 'Broke twice'}, by: 'Dana');
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Broke twice',
      );
      // Closing the page writes nothing: nothing was changed here.
      server.received.clear();
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      expect(server.received, isEmpty);
      expect(server.picks[254]!['notes'], 'Broke twice');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a new list is offered only after the server answered',
        (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      listed([254, 1690]);
      server.down = true;
      await show(tester, const PickListView(competition: event));
      expect(find.text('Create from our data'), findsNothing);
      expect(find.text('No connection to the server.'), findsOneWidget);

      server.down = false;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Create from our data'), findsNothing);
      expect(find.textContaining('The Cheesy Poofs'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a team lands where it was dropped, whatever others do',
        (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      listed([254, 1690, 5951, 2230]);
      await show(tester, const PickListView(competition: event));
      final handle = find.byIcon(Icons.drag_handle_rounded).at(3);
      final drag = await tester.startGesture(tester.getCenter(handle));
      Future<void> up(int steps) async {
        for (var i = 0; i < steps; i++) {
          await drag.moveBy(const Offset(0, -15));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await up(5);
      // Dana moves 254 from the first place to the last in the meantime.
      server.change({'robot': 254, 'position': 9.0}, by: 'Dana');
      await tester.pump(const Duration(seconds: 6));
      expect(list.of(254)!.position, 9.0, reason: 'it came while dragging');
      await up(5);
      await drag.up();
      await tester.pumpAndSettle();
      // Dropped before 1690, as it stood on the screen.
      expect(server.order, [2230, 1690, 5951, 254]);
      expect(tester.takeException(), isNull);

      // A drag that goes nowhere lets go of the list too.
      final still = await tester.startGesture(
          tester.getCenter(find.byIcon(Icons.drag_handle_rounded).first));
      for (final way in [30.0, -30.0]) {
        await still.moveBy(Offset(0, way));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await still.up();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      server.change({'robot': 1690, 'position': -5.0}, by: 'Dana');
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      final tops = [
        for (final robot in [1690, 2230])
          tester.getTopLeft(find.textContaining('$robot\u2069 — ')).dy,
      ];
      expect(tops.first, lessThan(tops.last));
      await tester.pumpWidget(const SizedBox());
    });

    test('changes wait for their own team when another one logs in', () async {
      await signIn('Strategy');
      listed([254]);
      await list.open(event.id);
      server.down = true;
      list.change({
        254: {'notes': 'Ours'},
      });
      await list.sync();
      await pumpEventQueue();

      await signIn('Strategy', id: 'other', team: 1690);
      server.down = false;
      await list.sendWaiting();
      await list.sync();
      expect(server.received, isEmpty);

      await signIn('Strategy');
      await list.sendWaiting();
      expect(server.picks[254]!['notes'], 'Ours');
    });

    test('an answer that comes late stays with its own event', () async {
      await signIn('Strategy');
      listed([254]);
      final late = Completer<void>();
      list.debugCall = (event, since, changes) async {
        if (event != '2026test') return {'now': '0', 'rows': []};
        await late.future;
        return server.pickList(event, since, changes);
      };
      final first = list.open('2026test');
      await pumpEventQueue();
      final second = list.open('2026other');
      await pumpEventQueue();
      late.complete();
      await Future.wait([first, second]);
      expect(list.rows, isEmpty, reason: '254 is on the list of 2026test');
      await list.open('2026test');
      expect([for (final r in list.rows) r.robot], [254]);
    });

    testWidgets('asks for nothing while the app is in the background',
        (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      listed([254, 1690]);
      var asked = 0;
      list.debugCall = (event, since, changes) {
        asked++;
        return server.pickList(event, since, changes);
      };
      await show(tester, const PickListView(competition: event));
      await tester.pump(const Duration(seconds: 6));
      expect(asked, greaterThan(1));

      void app(AppLifecycleState state) =>
          tester.binding.handleAppLifecycleStateChanged(state);
      app(AppLifecycleState.inactive);
      app(AppLifecycleState.hidden);
      final before = asked;
      await tester.pump(const Duration(minutes: 5));
      expect(asked, before);

      // Back in front: at once, not after the next few seconds.
      server.change({'robot': 1690, 'notes': 'New arm'}, by: 'Dana');
      app(AppLifecycleState.inactive);
      app(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(asked, before + 1);
      expect(find.text('New arm'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('A match plan', () {
    test('saved again while it is on its way is not a conflict', () async {
      await signIn('Strategy');
      await plans.open(event.id);
      final way = <Completer<void>>[];
      plans.debugCall = (function, params) async {
        final answer = Completer<void>();
        way.add(answer);
        await answer.future;
        return server.plan(function, params);
      };
      final first = plans.save(match.key, const MatchPlan(text: 'Left'));
      await pumpEventQueue();
      expect(plans.isSending(match.key), isTrue);
      final second =
          plans.save(match.key, const MatchPlan(text: 'Left, then climb'));
      await pumpEventQueue();
      expect(way, hasLength(1), reason: 'one at a time');
      way[0].complete();
      await pumpEventQueue();
      expect(way, hasLength(2));
      way[1].complete();
      expect(await first, PlanSave.saved);
      expect(await second, PlanSave.saved);
      expect(plans.theirs(match.key), isNull);
      expect(server.plans['qm12']!['plan'], {'text': 'Left, then climb'});
      expect(plans.isSending(match.key), isFalse);
      expect(plans.isWaiting(match.key), isFalse);
    });

    testWidgets('Back does not choose between two versions', (tester) async {
      size(tester, 375, 1600);
      await signIn('Leader');
      await show(tester, MatchPlanPage(competition: event, match: match));
      server.writePlan('qm12', {'text': 'Theirs', 'defender': 254}, 'Dana');
      await tester.enterText(find.byType(TextField), 'Mine');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Theirs'), findsOneWidget);
      expect(find.textContaining('Who plays defense: '), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Keep mine'), findsOneWidget);
      expect(
          server.plans['qm12']!['plan'], {'text': 'Theirs', 'defender': 254});
      expect(plans.of(match.key)!.text, 'Mine');
      await tester.tap(find.text('Keep mine'));
      await tester.pumpAndSettle();
      expect(server.plans['qm12']!['plan'], {'text': 'Mine'});
      expect(find.textContaining('Saved.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('with two versions says so in the list', (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      await plans.open(event.id);
      server.down = true;
      await plans.save(match.key, const MatchPlan(text: 'Written offline'));
      server
        ..down = false
        ..writePlan('qm12', {'text': 'Theirs'}, 'Dana');
      // Sent by the sync of the app: no plan is open that could ask.
      await plans.sendWaiting();
      EventMatches.instance.debugSet(event.id, [
        qual(12, [1937, 254, 1690], [5951, 2230, 4590],
            at: DateTime.now().add(const Duration(minutes: 11, seconds: 30))),
      ]);
      await show(tester, const MatchPlanList(competition: event));
      expect(find.text('Two versions of the plan. Open to choose one.'),
          findsOneWidget);
      await tester.tap(find.text('Qualification 12'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use theirs'));
      await tester.pumpAndSettle();
      expect(plans.of(match.key)!.text, 'Theirs');
      expect(plans.isWaiting(match.key), isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    test('waits for its own team when another one logs in', () async {
      await signIn('Strategy');
      await plans.open(event.id);
      server.down = true;
      await plans.save(match.key, const MatchPlan(text: 'Ours'));
      server.down = false;
      await signIn('Leader', id: 'other', team: 1690);
      await plans.sendWaiting();
      expect(server.plans, isEmpty);
      await signIn('Strategy');
      await plans.sendWaiting();
      expect(server.plans['qm12']!['plan'], {'text': 'Ours'});
    });
  });

  group('Answers', () {
    test('from before a question was split count once', () {
      final answers = FormAnswers()..set('shot', 30);
      expect(answers.count('shot'), 30);
      expect(answers.count('shot', teleopPeriod), 30);
      expect(answers.count('shot', autoPeriod), isNull);
      final shot = fileOf('match').question('shot')!;
      expect(shot.split, isTrue);
      expect(answers.shown(shot), '30');
      // Corrected now: what was there is not lost.
      answers.setCount('shot', 4, autoPeriod);
      expect(answers.count('shot', teleopPeriod), 30);
      expect(answers.count('shot'), 34);
    });

    test('of the own team stay out of what every team reads', () async {
      const place = 't1937_place1', remark = 't1937_note1';
      await signIn('Scouter');
      FormLibrary.instance.debugSet([
        fileOf('match'),
        const FormFile(
          season: 2026,
          kind: FormKind.match,
          team: 1937,
          version: 1,
          questions: [
            FormQuestion(
              key: place,
              kind: QuestionKind.field,
              stage: FormStage.before,
              options: [FormOption('A')],
            ),
            FormQuestion(
              key: remark,
              kind: QuestionKind.text,
              topic: QuestionTopic.notes,
            ),
          ],
        ),
      ], team: 1937);
      final asked = FormLibrary.instance.formFor(FormKind.match, event.id)!;
      expect(asked.question(place), isNotNull);
      final entry = matchEntry(
        asked,
        FormAnswers()
          ..set(place, 'A')
          ..set(remark, 'Only for us')
          ..setCount('shot', 3, teleopPeriod),
        const FormStamp(
          id: 'id',
          uniqueKey: 'key',
          competition: '2026test',
          scouterId: 's',
          scouterName: 'Noa',
          team: 254,
          seconds: 200,
          createdAt: '2026-12-24T10:00:00Z',
        ),
        (level: 'qm', set: 1, number: 12),
      );
      expect(entry.startPos, isEmpty);
      expect(entry.notes, isEmpty);
      expect(entry.form.answers, isNot(contains('t1937_')));
      expect(entry.form.extraAnswers, contains(place));
      expect(entry.form.extraAnswers, contains('Only for us'));
    });
  });

  testWidgets('"Didn\'t see" clears a number from an earlier visit',
      (tester) async {
    size(tester, 420, 900);
    const question = FormQuestion(
        key: 'far', kind: QuestionKind.number, label: FormText('How far?'));
    final answers = FormAnswers()..set('far', 42);
    await show(
      tester,
      StatefulBuilder(
        builder: (context, setState) => QuestionView(
          question: question,
          answers: answers,
          canMiss: true,
          onChanged: () => setState(() {}),
        ),
      ),
    );
    expect(find.text('42'), findsOneWidget);
    await tester.tap(find.text("Didn't see"));
    await tester.pumpAndSettle();
    expect(answers.isUnseen('far'), isTrue);
    expect(find.text('42'), findsNothing);
  });

  testWidgets('A form that could not be saved on the device stays open',
      (tester) async {
    size(tester, 420, 7000);
    await FormDrafts.instance.debugReset();
    await signIn('Strategy');
    await FormDrafts.instance.open();
    var full = true;
    await show(
      tester,
      QuestionForm(
        kind: FormKind.superScouting,
        competition: event,
        team: event.teams.last,
        match: (level: 'qm', set: 1, number: 12),
        form: FormLibrary.instance.formFor(FormKind.superScouting, event.id)!,
        onLeave: () {},
        onSubmit: (_, __) async =>
            full ? throw const FileSystemException('No space left') : true,
      ),
    );
    await tester.enterText(find.byType(TextField).last, 'Fast robot');
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Submit'));
    await tester.pump(const Duration(seconds: 1));
    expect(
        find.text('Could not save the form. Check your answers and try again.'),
        findsOneWidget);
    expect(find.text('Fast robot'), findsOneWidget);
    expect(
        FormDrafts.instance.of(FormKind.superScouting, event.id), hasLength(1));
    // It can be sent again from the same page.
    full = false;
    await tester.tap(find.text('Submit'));
    await tester.pump(const Duration(seconds: 1));
    expect(FormDrafts.instance.of(FormKind.superScouting, event.id), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  test('The matches of a team are counted in good Hebrew', () async {
    await LocaleService.instance.setLocale(const Locale('he'));
    final t = LocaleService.instance.text;
    expect(t('1 match across competitions'), 'משחק אחד מכל התחרויות');
    expect(t('6 matches across competitions'), '6 משחקים מכל התחרויות');
  });

  testWidgets('"Teams, all events" keeps the games of two years apart',
      (tester) async {
    size(tester, 375, 812);
    await signIn(UserRole.leader);
    OfflineBundle.debugSet({
      'teams': [
        {'number': 254, 'name': 'The Cheesy Poofs'},
        {'number': 1690, 'name': 'Orbit'},
        {'number': 4590, 'name': 'GreenBlitz'},
        {'number': 5951, 'name': 'Makers Assemble'},
      ],
      'events': {
        '2026': [
          {'key': '2026isios', 'name': 'Israel Off-Season'},
        ],
        '2027': [
          {'key': '2027isde1', 'name': 'ISR District Event #1'},
        ],
      },
      'rosters': {
        '2026isios': [254, 1690],
        '2027isde1': [1690],
      },
    });
    addTearDown(() => OfflineBundle.debugSet(null));
    // A Leader made this one: it is in the list of every year.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'elysium_custom_competitions',
        json.encode([
          {
            'id': 'practice-day',
            'name': 'Practice day',
            'team_numbers': [4590, 5951],
            'created_by': 'me',
          },
        ]));
    CompetitionRepository.invalidate();
    // In the game of 2027 a ball counts double.
    final game = fileOf('match');
    FormLibrary.instance.debugSet([
      game,
      game.copyWith(season: 2027, questions: [
        for (final q in game.questions)
          q.key == 'shot' ? q.copyWith(points: 2) : q,
      ]),
    ]);
    ScoutingEntry at(String competition, int team, {required int game}) =>
        matchEntry(
          FormLibrary.instance.formFor(FormKind.match, '${game}isde1')!,
          FormAnswers()..setCount('shot', 10, teleopPeriod),
          FormStamp(
            id: '$competition-$team',
            uniqueKey: '$competition-$team',
            competition: competition,
            scouterId: 's',
            scouterName: 'Dana',
            team: team,
            seconds: 200,
            createdAt: '2026-12-24T10:00:00Z',
          ),
          (level: 'qm', set: 1, number: 1),
        );
    DataRepository.instance.scouting = [
      at('2026isios', 254, game: 2026),
      at('2026isios', 1690, game: 2026),
      at('2027isde1', 1690, game: 2027),
      // Sent by an app from before V2.3, which only knew the game of 2026.
      ScoutingEntry.fromMap({
        ...at('practice-day', 5951, game: 2026).toSqliteMap(),
        ...FilledForm.none.toMap(),
      }),
      at('practice-day', 4590, game: 2027),
    ];
    await CurrentEvent.instance.setYear(2026);
    addTearDown(() =>
        CurrentEvent.instance.setYear(CompetitionRepository.seasons.last));

    /// "254 • The Cheesy Poofs, 1 match across competitions, 10.0".
    List<String> rows() => [
          for (final tile in find.byType(ListTile).evaluate())
            tester
                .widgetList<Text>(find.descendant(
                    of: find.byWidget(tile.widget),
                    matching: find.byType(Text)))
                .map((text) => text.data)
                .skip(1)
                .join(', '),
        ];

    await tester.pumpWidget(const MaterialApp(home: ScoutRatingsPage()));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Teams, all events'));
    await tester.pumpAndSettle();
    // The year of the event that is open.
    expect(
        rows(),
        unorderedEquals([
          '254 • The Cheesy Poofs, 1 match across competitions, 10.0',
          '1690 • Orbit, 1 match across competitions, 10.0',
          '5951 • Makers Assemble, 1 match across competitions, 10.0',
        ]));

    await tester.tap(find.text('2027'));
    await tester.pumpAndSettle();
    expect(
        rows(),
        unorderedEquals([
          '1690 • Orbit, 1 match across competitions, 20.0',
          '4590 • GreenBlitz, 1 match across competitions, 20.0',
        ]));

    // The event that is open stays as it is.
    expect(CurrentEvent.instance.year, 2026);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
