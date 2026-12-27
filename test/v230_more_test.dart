import 'dart:convert';
import 'dart:io';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/pit_scouting_entry.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/scouting_v4.dart';
import 'package:frc_scouting_app/models/super_scouting_entry.dart';
import 'package:frc_scouting_app/models/super_scouting_v5.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/event_work.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_plan_service.dart';
import 'package:frc_scouting_app/services/match_timer.dart';
import 'package:frc_scouting_app/services/pick_list_service.dart';
import 'package:frc_scouting_app/services/pit_scouting_service.dart';
import 'package:frc_scouting_app/services/sync_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/compare_view.dart';
import 'package:frc_scouting_app/widgets/data_export_sheet.dart';
import 'package:frc_scouting_app/widgets/event_section.dart';
import 'package:frc_scouting_app/widgets/match_form.dart';
import 'package:frc_scouting_app/widgets/match_plan_view.dart';
import 'package:frc_scouting_app/widgets/role_home.dart';

import 'v230_strategy_test.dart' show FakeServer, event, form, qual, signIn;

FormFile fileOf(String kind) => FormFile.tryDecode(
    File('assets/forms/frc-2026-$kind.json').readAsStringSync())!;

final matchFile = fileOf('match');
final superFile = fileOf('super');
final pitFile = fileOf('pit');

TbaMatch practice(int number, List<int> red, List<int> blue, {DateTime? at}) =>
    TbaMatch(
      key: '2026test_pm$number',
      competitionKey: event.id,
      matchLevel: 'pm',
      matchNumber: number,
      setNumber: 1,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: at,
      redScore: null,
      blueScore: null,
    );

/// V2.3, what the other tests leave out: where an unfinished form opens, the
/// teams nobody has scouted, the export, what is sent after a while without
/// internet, comparing teams on a phone, and the rankings table.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final list = PickListService.instance;
  final plans = MatchPlanService.instance;
  late FakeServer server;

  // The font of the app: the one of the tests is much wider.
  setUpAll(() async {
    final rubik = FontLoader('Rubik');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      rubik.addFont(File('assets/fonts/rubik/Rubik-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView));
    }
    await rubik.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    await FormDrafts.instance.debugReset();
    FormSettingsService.instance.debugSet({});
    FormLibrary.instance.debugSet([matchFile, superFile, pitFile]);
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
    PitScoutingService.instance.entries.clear();
    EventNumbers.instance.debugOpen(event);
    EventMatches.instance.debugSet(event.id, const []);
    EventWork.instance.debugSet(event.id);
    server = FakeServer();
    list
      ..debugReset()
      ..debugCall = server.pickList;
    plans
      ..debugReset()
      ..debugCall = server.plan;
  });

  tearDownAll(() {
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
    PitScoutingService.instance.entries.clear();
  });

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// With the look and the font of the app, in the language that is set.
  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(
      theme: Elysium.theme(),
      home: Directionality(
        textDirection: LocaleService.instance.isHebrew
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: Scaffold(body: screen),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('An unfinished match form', () {
    const robot = TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: '');
    const match = (level: 'qm', set: 1, number: 12);

    FormDraft draft(String page, {DateTime? started, FormAnswers? answers}) =>
        FormDraft(
          kind: FormKind.match,
          competition: event.id,
          level: match.level,
          set: match.set,
          number: match.number,
          team: robot.number,
          formRef: matchFile.ref,
          answers: answers ?? FormAnswers(),
          page: page,
          timer: MatchTimer(matchFile.timing, startedAt: started).toJson(),
        );

    /// Like after a restart: the form that was open before is gone.
    Future<void> open(WidgetTester tester, [FormDraft? draft]) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MatchForm(
            competition: event,
            team: robot,
            match: match,
            red: true,
            form: FormLibrary.instance.formFor(FormKind.match, event.id)!,
            draft: draft,
            onLeave: () {},
            onSubmitted: () {},
          ),
        ),
      ));
      await tester.pump();
    }

    Future<void> openDrafts() async {
      // Again inside the test, so its waits run on the time of the test.
      await FormDrafts.instance.debugReset();
      await signIn('Scouter');
      await FormDrafts.instance.open();
    }

    testWidgets('opens at the step where it was left', (tester) async {
      size(tester, 390, 2400);
      await openDrafts();
      final started = DateTime.now().subtract(const Duration(minutes: 1));
      final answers = FormAnswers()..set('startPos', 'Hub');
      for (final (page, question) in [
        ('0', 'startPos'),
        ('1', 'autoMoved'),
        ('2', 'delivered'),
        ('3', 'climb'),
        // Written by the test version of V2.3, which had other pages.
        ('live', 'startPos'),
      ]) {
        await open(tester, draft(page, started: started, answers: answers));
        expect(find.text(matchFile.question(question)!.title), findsOneWidget,
            reason: page);
        expect(tester.takeException(), isNull, reason: page);
      }
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('The teams nobody has scouted', () {
    /// The teams under the heading, from top to bottom.
    List<int> listed(WidgetTester tester) => [
          for (final t in tester.widgetList<Text>(find.byType(Text)))
            if (RegExp('^\u2066(\\d+)\u2069 — ').firstMatch(t.data ?? '')
                case final team?)
              int.parse(team.group(1)!),
        ];

    testWidgets('are only teams that play, and never our own', (tester) async {
      size(tester, 375, 1400);
      await signIn('Leader');
      DataRepository.instance.scouting = [form(254, 1), form(1690, 1)];
      EventNumbers.instance.debugOpen(event);
      final now = DateTime.now();
      // 3075 is on the list of the event, but it only came to practice.
      final matches = [
        practice(1, [3075, 254, 1690], [5951, 2230, 4590],
            at: now.subtract(const Duration(hours: 20))),
        qual(1, [1937, 254, 1690], [5951, 2230, 4590],
            at: now.subtract(const Duration(hours: 1)),
            redScore: 80,
            blueScore: 64),
        qual(2, [1937, 254, 5951], [1690, 2230, 4590],
            at: now.add(const Duration(minutes: 10))),
      ];
      EventMatches.instance.debugSet(event.id, matches);
      await show(tester, const RoleHome(competition: event));
      expect(find.text('Nobody scouted them yet'), findsOneWidget);
      expect(listed(tester), [2230, 4590, 5951]);

      // It got into a qualification match after all.
      EventMatches.instance.debugSet(event.id, [
        ...matches,
        qual(3, [3075, 254, 1690], [5951, 2230, 4590],
            at: now.add(const Duration(minutes: 20))),
      ]);
      await tester.pumpAndSettle();
      expect(listed(tester), [2230, 4590, 5951, 3075]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('are all of them until the qualification matches are out',
        (tester) async {
      size(tester, 375, 1400);
      await signIn('Leader');
      DataRepository.instance.scouting = [form(254, 1), form(1690, 1)];
      EventNumbers.instance.debugOpen(event);
      for (final matches in [
        <TbaMatch>[],
        [
          practice(1, [1937, 254, 1690], [5951, 2230, 4590]),
        ],
      ]) {
        EventMatches.instance.debugSet(event.id, matches);
        await show(tester, const RoleHome(competition: event));
        expect(listed(tester), unorderedEquals([2230, 3075, 4590, 5951]));
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('Our next match', () {
    Future<String> next(WidgetTester tester) async {
      size(tester, 375, 1400);
      await show(tester, const RoleHome(competition: event));
      final row = tester.widget<PlanMatchRow>(find.byType(PlanMatchRow));
      await tester.pumpWidget(const SizedBox());
      return row.match.title;
    }

    testWidgets('is not one from before a match that was played',
        (tester) async {
      await signIn('Leader');
      EventMatches.instance.debugSet(event.id, [
        // The schedule gave it no time.
        practice(1, [1937, 254, 1690], [5951, 2230, 4590]),
        qual(1, [1937, 254, 1690], [5951, 2230, 4590],
            at: DateTime.now().subtract(const Duration(hours: 1)),
            redScore: 80,
            blueScore: 64),
        qual(2, [1937, 254, 5951], [1690, 2230, 4590],
            at: DateTime.now().add(const Duration(minutes: 10))),
      ]);
      expect(await next(tester), 'Qualification 2');
    });

    testWidgets('is not one that already has forms', (tester) async {
      await signIn('Leader');
      // The quals the app makes for a competition of a Leader have no times
      // and no scores.
      EventMatches.instance.debugSet(event.id, [
        qual(1, [1937, 254, 1690], [5951, 2230, 4590]),
        qual(2, [1937, 254, 5951], [1690, 2230, 4590]),
        qual(3, [1937, 2230, 5951], [1690, 254, 4590]),
      ]);
      DataRepository.instance.scouting = [
        for (final team in [254, 1690, 5951]) ...[form(team, 1), form(team, 2)],
      ];
      EventNumbers.instance.debugOpen(event);
      expect(await next(tester), 'Qualification 3');
    });
  });

  group('"No forms for this event yet"', () {
    testWidgets('is not said when our own robot has a form', (tester) async {
      size(tester, 375, 1400);
      await signIn('Leader');
      DataRepository.instance.scouting = [form(1937, 1)];
      EventNumbers.instance.debugOpen(event);
      await show(tester, const RoleHome(competition: event));
      final said = find.text('No forms for this event yet').evaluate().length;
      await tester.pumpWidget(const SizedBox());
      expect(said, 0);
    });
  });

  group('The export', () {
    const match = (level: 'qm', set: 1, number: 12);
    FormStamp stamp(int team) => FormStamp(
          id: 'new-$team',
          uniqueKey: 'new-$team',
          competition: event.id,
          scouterId: 's',
          scouterName: 'Dana',
          team: team,
          seconds: 200,
          createdAt: '2026-12-24T10:00:00Z',
        );
    TeamForm formOf(FormKind kind) =>
        FormLibrary.instance.formFor(kind, event.id)!;

    /// A form of V2.3, as it is read back from the device.
    ScoutingEntry filled() => ScoutingEntry.fromMap(matchEntry(
          formOf(FormKind.match),
          FormAnswers()
            ..set('startPos', 'Left Bump')
            ..setCount('shot', 12, autoPeriod)
            ..setCount('shot', 30, teleopPeriod)
            ..setCount('delivered', 7)
            ..set('autoMoved', true)
            ..set('autoClimb', false)
            ..set('climb', 'Did not climb')
            ..set('defense', 0)
            ..setUnseen('handling', true)
            ..set('driver', 4)
            ..set('collect', ['Neutral Zone', 'Depot'])
            ..set('notes', 'Fast, but it tips over'),
          stamp(254),
          match,
        ).toSqliteMap());

    /// A form that V2.2.5 sent.
    ScoutingEntry old() => ScoutingEntry.fromMap({
          'ID': 'old',
          'uniqueKey': 'old',
          'competition': event.id,
          'scouterId': 's',
          'scouterName': 'Yoav',
          'teamNum': 1690,
          'matchNum': 3,
          'autoShoot': 9,
          'teleopShoot': 21,
          'notes': 'Sent by V2.2.5',
          'v4Data': ScoutingV4Data.combined(
            startZone: 'Hub',
            auto: AutoV4()
              ..moved = true
              ..ballsShot = 9,
            active: TeleopPhaseV4(active: true)
              ..scored = true
              ..ballsShot = 21,
            inactive: TeleopPhaseV4(active: false)
              ..actions = ['Delivery']
              ..ballsDelivered = 6,
            endgame: EndgameV4()
              ..climbed = true
              ..climbLevel = 'L3',
            driverSkill: 4,
          ).encode(),
        });

    test('has a column for each question, with plain numbers', () {
      DataRepository.instance.scouting = [filled()];
      final row = DataExport.rows(ExportKind.match, event.id).single;
      expect(row, {
        'Competition': event.id,
        'Match': 'Qualification 12',
        'Team': '254',
        'Scouter': 'Dana',
        'Robot showed up': 'Yes',
        'Starting position': 'Left Bump',
        'Balls shot (Autonomous)': '12',
        'Balls shot (Teleop)': '30',
        'Balls delivered': '7',
        'Moved in Autonomous': 'Yes',
        'Climbed in Autonomous': 'No',
        'Endgame climb': 'Did not climb',
        'Defense it played': '0',
        'Handling defense': "Didn't see",
        'Driving': '4',
        'Collected from': 'Neutral Zone, Depot',
        'Notes': 'Fast, but it tips over',
        'Synced': 'Waiting for internet',
      });
      // No question is missing, and none is there twice.
      final fields = DataExport.fields([row]);
      expect(fields.toSet(), hasLength(fields.length));
      for (final q in matchFile.questions) {
        expect(
          fields.where((f) => f == q.title || f.startsWith('${q.title} (')),
          hasLength(q.split ? 2 : 1),
          reason: q.key,
        );
      }
    });

    test('keeps the values of forms from V2.2.5 next to the new ones', () {
      DataRepository.instance.scouting = [filled(), old()];
      final rows = DataExport.rows(ExportKind.match, event.id);
      final last = rows.last;
      expect(last['Auto: balls shot'], '9');
      expect(last['Teleop · Hub active · Balls shot'], '21');
      expect(last['Teleop · Hub inactive · Balls delivered'], '6');
      expect(last['Endgame · Climb level'], 'L3');
      expect(last['Driver skill'], startsWith('4/5'));
      expect(DataExport.fields(rows),
          containsAll(last.keys.toSet()..remove('Synced')));

      // The file: what a form was not asked stays empty.
      expect(
        DataExport.csv(
          rows,
          [
            'Team',
            'Balls shot (Autonomous)',
            'Handling defense',
            'Notes',
            'Auto: balls shot',
          ],
          LocaleService.instance.text,
        ),
        'Team,Balls shot (Autonomous),Handling defense,Notes,Auto: balls shot\r\n'
        '254,12,Didn\'t see,"Fast, but it tips over",\r\n'
        '1690,,,Sent by V2.2.5,9\r\n',
      );
    });

    test('is in Hebrew too, and a robot that did not come says so', () async {
      await LocaleService.instance.setLocale(const Locale('he'));
      final absent = matchEntry(
        formOf(FormKind.match),
        FormAnswers(),
        stamp(5951),
        match,
        robotShowed: false,
      );
      DataRepository.instance.scouting = [filled(), absent];
      final rows = DataExport.rows(ExportKind.match, event.id);
      final climb = matchFile.question('climb')!;
      expect(climb.title, 'טיפוס באנדגיים');
      expect(rows.first[climb.title],
          climb.options.firstWhere((o) => o.none).label.he);
      expect(rows.first['${matchFile.question('shot')!.title} (טלאופ)'], '30');
      expect(rows.last['Robot showed up'], 'No');
      expect(rows.last.containsKey(climb.title), isFalse);
    });

    test('has the Super Scouting and pit forms of both versions', () {
      final report = superEntry(
        formOf(FormKind.superScouting),
        FormAnswers()
          ..set('shooterType', 'Turret')
          ..set('shooting', true)
          ..set('bps', 4)
          ..set('broke', false)
          ..set('conclusions', 'A good partner'),
        stamp(254),
        match,
      );
      DataRepository.instance.superScouting = [
        report,
        SuperScoutingEntry.fromMap({
          'ID': 'old',
          'competition': event.id,
          'scouterName': 'Yoav',
          'teamNum': 1690,
          'v5Data': (SuperV5Data()
                ..shooting = true
                ..bps = 3
                ..conclusions = 'Weak climb'
                ..matchNumber = 3)
              .encode(),
        }),
      ];
      final supers = DataExport.rows(ExportKind.superScouting, event.id);
      expect(supers.first['Match'], 'Qualification 12');
      expect(supers.first['Shooting rate (balls per second)'], '4');
      expect(supers.first['Did the robot break?'], 'No');
      // Asked only about a robot that broke.
      expect(supers.first.containsKey('What broke?'), isFalse);
      expect(supers.last['Match'], 'Qualification 3');
      expect(supers.last['Shooting rate (BPS)'], startsWith('3/5'));
      expect([for (final r in supers) r['Conclusions']],
          ['A good partner', 'Weak climb']);

      PitScoutingService.instance.entries.addAll([
        pitEntry(
          formOf(FormKind.pit),
          FormAnswers()
            ..set('driveType', 'Swerve')
            ..set('climbing', ['L1', 'L3'])
            ..set('ballsInContainer', 60),
          stamp(254),
        ),
        PitScoutingEntry.fromMap({
          'id': 'old',
          'competition': event.id,
          'scouterName': 'Yoav',
          'teamNum': 1690,
          'v5Data': PitScoutingEntry.encodeV5({
            'driveType': 'Tank',
            'climbing': 'L1',
            'ballsInContainer': '45',
          }),
        }),
      ]);
      final pits = DataExport.rows(ExportKind.pit, event.id);
      expect([for (final r in pits) r['Drive type']], ['Swerve', 'Tank']);
      expect([for (final r in pits) r['Climbing (which stages)']],
          ['L1, L3', 'L1']);
      expect([for (final r in pits) r['Number of balls in the container']],
          ['60', '45']);
    });
  });

  group('What was changed without internet', () {
    final match = qual(12, [1937, 254, 1690], [5951, 2230, 4590]);

    /// How often the server was asked anything.
    late int asked;

    void count() {
      asked = 0;
      list.debugCall = (event, since, changes) {
        asked++;
        return server.pickList(event, since, changes);
      };
      plans.debugCall = (function, params) {
        asked++;
        return server.plan(function, params);
      };
    }

    setUp(count);

    test('on the pick list goes out while no screen shows the list', () async {
      await signIn('Strategy');
      server.change({'robot': 254, 'position': 1.0}, by: 'Dana');
      await list.open(event.id);
      // The screen was open for a while.
      list
        ..watch()
        ..unwatch();
      server.down = true;
      list.change({
        254: {'notes': 'Fast'},
        1690: {'position': 2.0},
      });
      await list.sync();
      await list.sendWaiting();
      expect(list.hasUnsent, isTrue, reason: 'still no connection');
      expect(server.received, isEmpty);

      server.down = false;
      await list.sendWaiting();
      expect(server.received, [
        {'robot': 254, 'notes': 'Fast'},
        {'robot': 1690, 'position': 2.0},
      ]);
      expect(server.order, [254, 1690]);
      expect(list.hasUnsent, isFalse);
      expect(list.offline, isFalse);

      asked = 0;
      await list.sendWaiting();
      await pumpEventQueue();
      expect(asked, 0, reason: 'nothing waits');
    });

    test('in a match plan goes out while no screen shows it', () async {
      await signIn('Strategy');
      await plans.open(event.id);
      server.down = true;
      await plans.save(match.key, const MatchPlan(text: 'We start left'));
      await plans.sendWaiting();
      expect(plans.isWaiting(match.key), isTrue, reason: 'still no connection');

      server.down = false;
      await plans.sendWaiting();
      expect(server.plans['qm12']!['plan'], {'text': 'We start left'});
      expect(plans.isWaiting(match.key), isFalse);
      expect(plans.of(match.key)!.version, 1);

      asked = 0;
      await plans.sendWaiting();
      await pumpEventQueue();
      expect(asked, 0, reason: 'nothing waits');
    });

    test('never replaces the plan somebody else wrote in the meantime',
        () async {
      await signIn('Strategy');
      server.writePlan('qm12', {'text': 'We start left'}, 'Dana');
      await plans.open(event.id);
      final read = plans.of(match.key)!;
      server.down = true;
      await plans.save(
          match.key, MatchPlan(text: 'We start right', version: read.version));
      server.writePlan('qm12', {'text': 'Defend 2230'}, 'Dana');
      server.down = false;

      Future<void> nothingLost() async {
        expect(server.plans['qm12']!['plan'], {'text': 'Defend 2230'});
        expect(plans.theirs(match.key)!.text, 'Defend 2230');
        expect(plans.theirs(match.key)!.updatedName, 'Dana');
        expect(plans.of(match.key)!.text, 'We start right');
        expect(plans.isWaiting(match.key), isTrue);
        // Somebody has to choose first: it is not sent again by itself.
        asked = 0;
        await plans.sendWaiting();
        expect(asked, 0);
      }

      await plans.sendWaiting();
      await nothingLost();

      // The same after the app was closed and opened again.
      plans.debugReset();
      count();
      await plans.open(event.id);
      await nothingLost();
    });

    // The uploads, deletions and downloads of the sync go straight to
    // Supabase, so only this part of it can be tried here.
    test('goes out with the sync of the app', () async {
      await signIn('Strategy');
      await list.open(event.id);
      await plans.open(event.id);
      server.down = true;
      list.change({
        254: {'notes': 'Fast'},
      });
      await list.sync();
      await plans.save(match.key, const MatchPlan(text: 'We start left'));
      server.down = false;
      await SyncService.instance.syncAll();
      expect(SyncService.instance.lastError, isNull);
      expect(server.picks[254]!['notes'], 'Fast');
      expect(server.plans['qm12']!['plan'], {'text': 'We start left'});
    },
        skip: Platform.isMacOS
            ? 'The forms are in SQLite there, which tests do not have'
            : false);
  });

  group('Comparing four teams on a phone', () {
    /// The lines a text takes on the screen.
    int linesOf(Element text) {
      final paragraph = text.renderObject! as RenderParagraph;
      final all = TextSelection(
        baseOffset: 0,
        extentOffset: paragraph.text.toPlainText().length,
      );
      return {
        for (final box in paragraph.getBoxesForSelection(all,
            boxHeightStyle: BoxHeightStyle.max))
          box.top.round(),
      }.length;
    }

    /// What a row says about each team.
    List<String?> row(WidgetTester tester, String label) => [
          for (final t in tester.widgetList<Text>(find.descendant(
            of: find
                .ancestor(of: find.text(label), matching: find.byType(Row))
                .first,
            matching: find.byType(Text),
          )))
            if (t.data != label) t.data,
        ];

    setUp(() {
      // The widest there is: numbers of three digits, a team of five.
      DataRepository.instance.scouting = [
        for (final (i, points) in [251, 262, 248].indexed)
          form(1690, i + 1, auto: 63, teleop: points, climb: 'L3'),
        form(5951, 1, auto: 120, teleop: 225, climb: 'L1'),
        form(5951, 2, auto: 12, teleop: 105),
        form(5951, 3, auto: 120, teleop: 360, climb: 'L1'),
        form(10935, 1, auto: 104, teleop: 130),
        form(10935, 2, auto: 101, teleop: 128, climb: 'L2'),
        form(2230, 1, auto: 100, teleop: 104),
      ];
      EventNumbers.instance.debugOpen(event);
    });

    for (final language in ['en', 'he']) {
      testWidgets('every number stays on one line ($language)', (tester) async {
        size(tester, 375, 812);
        await signIn('Strategy');
        await LocaleService.instance.setLocale(Locale(language));
        await show(
          tester,
          CompareView(
            competition: event,
            teams: const [10935, 1690, 5951, 2230],
            onChanged: (_) {},
          ),
        );
        final numbers = <String>{};
        void check() {
          expect(tester.takeException(), isNull);
          for (final e in find.textContaining(RegExp(r'\d')).evaluate()) {
            final text = (e.widget as Text).data!;
            expect(linesOf(e), 1, reason: text);
            numbers.add(text.replaceAll(RegExp('[\u2066-\u2069]'), ''));
          }
        }

        check();
        await tester.drag(find.byType(ListView), const Offset(0, -600));
        await tester.pumpAndSettle();
        check();
        // They were there: teams, points, a share, and a range.
        expect(numbers, containsAll(['10935', '346.7', '100%', '341-355']));
      });
    }

    testWidgets('too few matches say nothing about consistency',
        (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      await show(
        tester,
        CompareView(
          competition: event,
          teams: const [10935, 1690, 5951, 2230],
          onChanged: (_) {},
        ),
      );
      expect(row(tester, 'Matches scouted'), ['2', '3', '3', '1']);
      expect(row(tester, 'Consistency'), ['-', 'Steady', 'Changes a lot', '-']);
    });
  });

  group('The rankings', () {
    final rankings = TbaRankings.fromJson(Map<String, dynamic>.from(
        (json.decode(File('test/fixtures/event_info.json').readAsStringSync())
            as Map)['frc_rankings'] as Map));

    /// The Event section with what was saved on the device, at its rankings.
    Future<void> openRankings(WidgetTester tester) async {
      await signIn('Strategy');
      final saved = await SharedPreferences.getInstance();
      await saved.setString(
          'tba_rankings_${event.id}', json.encode(rankings.toJson()));
      await saved.setString(
        'tba_teams_${event.id}',
        json.encode([
          for (final row in rankings.rows)
            {
              'key': 'frc${row.teamNumber}',
              'nickname': 'A robot with quite a long name ${row.teamNumber}',
              'logoUrl': '',
            },
        ]),
      );
      await saved.setString(
        'tba_matches_${event.id}',
        json.encode([
          qual(1, [1690, 2630, 4590], [1574, 254, 1937]).toJson(),
        ]),
      );
      await show(tester, const EventSection(competition: event));
      await tester.tap(find.text(LocaleService.instance.text('Rankings')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    /// The teams from top to bottom, as they are on the screen.
    List<int> shown(WidgetTester tester) {
      final found = [
        for (final e in find.textContaining(RegExp(r'^\d+ — ')).evaluate())
          (
            (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
            int.parse((e.widget as Text).data!.split(' ').first),
          ),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      return [for (final (_, team) in found) team];
    }

    testWidgets('on a laptop are sorted by the header that is tapped',
        (tester) async {
      size(tester, 1280, 800);
      await openRankings(tester);
      const official = [1690, 2630, 4590, 1574];
      expect(shown(tester), official);

      Future<void> tap(String header) async {
        await tester.tap(find.text(header));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: header);
      }

      // The best on top; a second tap turns it around.
      await tap('Avg Auto Fuel');
      expect(shown(tester), [2630, 4590, 1690, 1574]);
      expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
      await tap('Avg Auto Fuel');
      expect(shown(tester), [1574, 1690, 4590, 2630]);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      await tap('Team');
      expect(shown(tester), [1574, 1690, 2630, 4590]);
      await tap('Rank');
      expect(shown(tester), official);

      // Every other header sorts by its own column. Equal teams stay in the
      // order of the ranking.
      List<int> by(num Function(TbaRankingRow row) value) =>
          ([...rankings.rows]..sort((a, b) {
                  final order = value(b).compareTo(value(a));
                  return order != 0 ? order : a.rank.compareTo(b.rank);
                }))
              .map((r) => r.teamNumber)
              .toList();
      for (final (i, column) in rankings.sortColumns.indexed) {
        await tap(column);
        expect(shown(tester), by((r) => double.parse(r.sortValues[i])),
            reason: column);
      }
      for (final (i, column) in rankings.extraColumns.indexed) {
        await tap(column);
        expect(shown(tester), by((r) => double.parse(r.extraValues[i])),
            reason: column);
      }
      await tap('Record (W-L-T)');
      expect(shown(tester), by((r) => r.wins));
      await tester.pumpWidget(const SizedBox());
    });

    for (final language in ['en', 'he']) {
      testWidgets('fit on a phone ($language)', (tester) async {
        size(tester, 375, 812);
        await LocaleService.instance.setLocale(Locale(language));
        final t = LocaleService.instance.text;
        // The tabs, and then the rankings as a list.
        await openRankings(tester);
        expect(shown(tester), [1690, 2630, 4590, 1574]);
        expect(find.text(t('Sort by')), findsOneWidget);
        for (final column in ['Avg Auto Fuel', 'Total Ranking Points']) {
          await tester.tap(find.byType(DropdownButton<String>));
          await tester.pumpAndSettle();
          await tester.tap(find.text(t(column)).last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: column);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
