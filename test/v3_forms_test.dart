import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/robot_spot.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/robot_photo_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/match_form.dart';
import 'package:frc_scouting_app/widgets/leader_operations_page.dart';
import 'package:frc_scouting_app/widgets/practice_competition_page.dart';
import 'package:frc_scouting_app/widgets/question_editor.dart';
import 'package:frc_scouting_app/widgets/robot_spot_picker.dart';
import 'package:frc_scouting_app/widgets/scout_hub.dart';
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';

final ftcFile = FormFile.tryDecode(
    File('assets/forms/ftc-2026-match.json').readAsStringSync())!;
final ftcForm = TeamForm(ftcFile, null, ftcFile.questions);
final startPos = ftcFile.question('startPos')!;

const event = CompetitionInfo(
  id: '2627-ILSOM1',
  name: 'South League Meet 1',
  teams: [TeamInfo(number: 9662, name: 'Apollo', logoUrl: '')],
);

Future<void> signIn(String role, {bool ftc = true}) async {
  SharedPreferences.setMockInitialValues({
    'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
      UserModel(
        id: 'me',
        name: 'Noa',
        role: role,
        teamNumber: 9662,
        program: ftc ? Program.ftc : Program.frc,
      ).toMap(),
    ),
    'elysium_offline_credentials': json.encode({'noa': 'pretend'}),
  });
  await AuthService.instance.restoreSession();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    await FormDrafts.instance.debugReset();
    FormSettingsService.instance.debugSet({});
    FormLibrary.instance.debugSet([ftcFile]);
  });

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('The FTC match form', () {
    test('is complete, in both languages', () {
      expect(FormFile.tryDecode(ftcFile.encode())!.encode(), ftcFile.encode());
      expect((ftcFile.program, ftcFile.season), ('ftc', 2026));
      final keys = ftcFile.questions.map((q) => q.key).toSet();
      expect(keys, hasLength(ftcFile.questions.length));
      for (final q in ftcFile.questions) {
        expect(questionProblem(q), isNull, reason: q.key);
        expect(q.label.he, isNotEmpty, reason: q.key);
        for (final c in [q.when, q.autoWhen]) {
          if (c != null) expect(keys, contains(c.key), reason: q.key);
        }
        if (q.outOf.isNotEmpty) expect(keys, contains(q.outOf));
      }
    });

    test('asks about Autonomous only when the robot moved', () {
      final still = FormAnswers()..set('autoMoved', false);
      final moved = FormAnswers()..set('autoMoved', true);
      List<String> auto(FormAnswers a) =>
          [for (final (q, _) in questionsOfStep(ftcForm, a, 1)) q.key];
      expect(auto(still), ['autoMoved']);
      expect(
        auto(moved),
        containsAll([
          'pollenShot', 'pollenScored', 'pollenIntake', 'nectarShot',
          'nectarScored', 'nectarIntake', 'autoFrom', 'tips', 'autoFlower',
          'garden', 'autoWall', 'autoPark', //
        ]),
      );
      expect(auto(moved), isNot(contains('flowerPollen')));
      moved.set('autoFlower', true);
      expect(auto(moved), containsAll(['flowerPollen', 'flowerNectar']));
      // Teleop asks in any case.
      List<String> teleop(FormAnswers a) =>
          [for (final (q, _) in questionsOfStep(ftcForm, a, 2)) q.key];
      expect(teleop(still), contains('pollenShot'));
      expect(teleop(still), isNot(contains('flowerPollen')));
    });
  });

  group('The starting position', () {
    final areas = [
      for (final o in startPos.options)
        Rect.fromLTRB(o.area![0], o.area![1], o.area![2], o.area![3]),
    ];

    test('is always on a wall of its own side, off the marked places', () {
      final random = Random(1);
      final half = startPos.robot / 2;
      final w = startPos.imageWidth, h = startPos.imageHeight;
      for (var i = 0; i < 3000; i++) {
        final red = i.isEven;
        final wish = Offset(random.nextDouble() * w * 1.2 - w * .1,
            random.nextDouble() * h * 1.2 - h * .1);
        final spot = RobotSpot.closest(startPos, wish, red: red);
        final box = Rect.fromCenter(
            center: Offset(spot.x * w, spot.y * h),
            width: half * 2,
            height: half * 2);
        expect(spot.red, red);
        // Saved with three digits, so about a pixel of play.
        const play = 1.5;
        expect(box.left > -play && box.right < w + play, isTrue);
        expect(
            red ? box.top >= h / 2 - play : box.bottom <= h / 2 + play, isTrue,
            reason: '$box');
        final touches = box.left < play ||
            box.right > w - play ||
            (red ? box.bottom > h - play : box.top < play);
        expect(touches, isTrue, reason: '$box');
        for (final area in areas) {
          expect(box.deflate(play).overlaps(area), isFalse,
              reason: '$box $area');
        }
      }
    });

    test('is kept as it was saved, and names its wall', () {
      final spot =
          RobotSpot.closest(startPos, const Offset(600, 1190), red: true);
      expect(RobotSpot.parse('$spot').toString(), '$spot');
      expect(spot.wall, 'Alliance wall');
      expect(RobotSpot.parse(''), isNull);
      expect(RobotSpot.parse('Left Trench'), isNull);
    });

    testWidgets('the robot is dragged on the field', (tester) async {
      size(tester, 420, 700);
      var picked = '';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(children: [
              RobotSpotPicker(
                question: startPos,
                picked: picked,
                red: true,
                team: 9662,
                onPicked: (v) => setState(() => picked = v),
              ),
              const SizedBox(height: 1500),
            ]),
          ),
        ),
      ));
      // A robot that already stands in the right place is only touched.
      await tester.tap(find.byType(RobotBox));
      await tester.pump();
      expect(RobotSpot.parse(picked)!.wall, 'Alliance wall');
      await tester.drag(find.byType(RobotBox), const Offset(60, 0));
      await tester.pump();
      final first = RobotSpot.parse(picked)!;
      expect(first.red, isTrue);
      await tester.drag(find.byType(RobotBox), const Offset(-60, 0));
      await tester.pump();
      expect(RobotSpot.parse(picked)!.x, lessThan(first.x));
      // The page did not scroll under the finger.
      expect(
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .pixels,
          0);
    });
  });

  group('Filling in', () {
    Widget page({FormDraft? draft, bool preview = false, VoidCallback? done}) =>
        MaterialApp(
          home: Scaffold(
            body: MatchForm(
              competition: event,
              team: event.teams.first,
              match: (level: 'qm', set: 1, number: 12),
              red: true,
              form: ftcForm,
              draft: draft,
              preview: preview,
              onLeave: () {},
              onSubmitted: done ?? () {},
            ),
          ),
        );

    Future<void> tap(WidgetTester tester, Finder what) async {
      await tester.ensureVisible(what);
      await tester.pump();
      await tester.tap(what);
      await tester.pump(const Duration(milliseconds: 300));
    }

    for (final (name, width, height) in [
      ('a small phone', 340.0, 600.0),
      ('a phone', 390.0, 780.0),
      ('a phone held sideways', 760.0, 360.0),
      ('a laptop', 1280.0, 720.0),
    ]) {
      for (final hebrew in [false, true]) {
        testWidgets('all steps on $name${hebrew ? ', in Hebrew' : ''}',
            (tester) async {
          size(tester, width, height);
          await tester.runAsync(() =>
              LocaleService.instance.setLocale(Locale(hebrew ? 'he' : 'en')));
          final t = LocaleService.instance.text;
          var sent = false;
          await tester.pumpWidget(page(preview: true, done: () => sent = true));
          // Not without the starting position.
          await tap(tester, find.text(t('Next')));
          expect(find.byType(RobotSpotPicker), findsOneWidget);
          await tester.ensureVisible(find.byType(RobotBox));
          await tester.pump();
          await tester.drag(find.byType(RobotBox), const Offset(30, 0));
          // The message over the buttons goes away.
          await tester.pumpAndSettle();
          await tap(tester, find.text(t('Next')));
          expect(tester.takeException(), isNull);
          expect(find.byType(RobotSpotPicker), findsNothing);
          await tap(tester, find.text(t('Yes')).first);
          expect(tester.takeException(), isNull);
          expect(
              find.text(ftcFile.question('pollenShot')!.title), findsOneWidget);
          await tap(tester, find.text(t('Next')));
          expect(tester.takeException(), isNull);
          await tap(tester, find.text(t('Next')));
          expect(tester.takeException(), isNull);
          await tap(tester, find.text(t('Submit')));
          await tester.pumpAndSettle();
          // Empty answers are asked about once more.
          await tap(tester, find.text(t("I didn't see it, send anyway")));
          await tester.pumpAndSettle();
          expect(sent, isTrue);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('an unfinished form goes on where it stopped', (tester) async {
      size(tester, 390, 780);
      await FormDrafts.instance.debugReset();
      await signIn(UserRole.scouter);
      await FormDrafts.instance.open();
      await tester.pumpWidget(page());
      await tester.ensureVisible(find.byType(RobotBox));
      await tester.pump();
      await tester.drag(find.byType(RobotBox), const Offset(30, 0));
      await tester.pump();
      await tap(tester, find.text('Next'));
      await tap(tester, find.text('Yes').first);
      await tester.pumpWidget(const SizedBox());
      await FormDrafts.instance.flush();
      await FormDrafts.instance.debugReset();
      await FormDrafts.instance.open();
      final draft = FormDrafts.instance.of(FormKind.match, event.id).single;
      expect(draft.page, '1');
      expect(draft.answers.yes('autoMoved'), isTrue);
      expect(RobotSpot.parse(draft.answers.textOf('startPos')), isNotNull);
      await tester.pumpWidget(page(draft: draft));
      await tester.pump();
      expect(find.text('Pollen shot'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('The FTC numbers', () {
    FormAnswers match(int shot, int scored, {bool moved = true}) {
      final a = FormAnswers()
        ..set('startPos', '0.533,0.936')
        ..set('autoMoved', moved)
        ..setCount('pollenShot', shot, teleopPeriod)
        ..setCount('pollenScored', scored, teleopPeriod)
        ..setCount('tips', 1, teleopPeriod)
        ..set('teleopFrom', ['Floor'])
        ..set('park', true);
      return a;
    }

    TeamStandingSummary summary(List<FormAnswers> answers) =>
        AnalyticsService.computeTeamStandings(
          competition: event,
          form: ftcFile,
          superEntries: const [],
          scoutingEntries: [
            for (final (i, a) in answers.indexed)
              matchEntry(
                ftcForm,
                a,
                FormStamp(
                  id: '$i',
                  uniqueKey: '$i',
                  competition: event.id,
                  scouterId: 's',
                  scouterName: 'Noa',
                  team: 9662,
                  seconds: 150,
                  createdAt: '2026-12-21T10:00:00Z',
                ),
                (level: 'qm', set: 1, number: i + 1),
              ),
          ],
        ).single;

    test('accuracy is what was scored out of what was shot', () {
      final team = summary([match(10, 5), match(20, 18)]);
      final accuracy = TeamMetric.of(ftcFile)
          .firstWhere((m) => m.label.contains('accuracy'));
      expect(accuracy.valueOf(team), closeTo(.7, .001));
      expect(accuracy.format(accuracy.valueOf(team)), contains('70%'));
      // A match without a shot says nothing about accuracy.
      final shy = summary([match(10, 5), match(0, 0)]);
      expect(accuracy.valueOf(shy), closeTo(.5, .001));
    });

    test('points are the ones of the game', () {
      // A tip (20) and parking (5).
      expect(summary([match(10, 5)]).compositeRating, 25);
    });

    testWidgets('the team page shows where it starts', (tester) async {
      size(tester, 390, 3000);
      await tester.pumpWidget(MaterialApp(
        home: TeamNumbersPage(summary([match(10, 5), match(20, 18)])),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
            of: find.byType(RobotSpotsView), matching: find.byType(RobotBox)),
        findsNWidgets(2),
      );
      expect(find.text('Pollen accuracy'), findsOneWidget);
    });
  });

  group('Events', () {
    CompetitionInfo starts(String day) => CompetitionInfo(
        id: '2027isde1', name: 'District 1', teams: const [], startDate: day);

    test('can be scouted from their first day on', () {
      final comp = starts('2027-01-18');
      expect(comp.notStarted(DateTime(2027, 1, 17, 23, 59)), isTrue);
      expect(comp.notStarted(DateTime(2027, 1, 18)), isFalse);
      expect(starts('').notStarted(), isFalse);
    });

    testWidgets('one that is still ahead says so', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home:
            Scaffold(body: EventNotStarted(competition: starts('2027-01-18'))),
      ));
      expect(find.text('This event has not started yet'), findsOneWidget);
      expect(find.textContaining('18.1.2027'), findsOneWidget);
    });

    test('a practice copy has its own id and the matches of the event', () {
      TbaTeam team(int n) => TbaTeam(number: n, name: 'T$n');
      TbaMatch match(String level, int n, List<int> red) => TbaMatch(
            key: '2026isde1_$level$n',
            competitionKey: '2026isde1',
            matchLevel: level,
            matchNumber: n,
            setNumber: 1,
            redTeams: red,
            blueTeams: const [4, 5, 6],
            scheduledAt: DateTime(2026, 3),
            redScore: 5,
            blueScore: 6,
          );
      const real = TbaEvent(key: '2026isde1', name: 'District 1');
      final copy = PracticeCompetition.of(
        real,
        [for (var n = 1; n <= 12; n++) team(n)],
        [
          match('qm', 2, [1, 2, 3]),
          match('qm', 1, [7, 8, 99]),
          match('sf', 1, [1, 2, 3]),
          match('qm', 3, [1, 2]),
        ],
        name: 'Practice',
      );
      final comp = copy.competition;
      expect(comp.id, startsWith('2026isde1-practice-'));
      expect(comp.id, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
      expect(comp.notStarted(), isFalse);
      expect([for (final q in copy.quals) q.matchNumber], [1, 2]);
      // A team that only stands in the schedule is in the list too.
      expect(comp.teams.map((t) => t.number), contains(99));
      expect(comp.teams, hasLength(13));
    });
  });

  group('Pictures of robots', () {
    final picture = img.encodePng(img.Image(width: 2000, height: 1500));

    test('are small and have no place or time in them', () {
      final big = img.Image(width: 3000, height: 2000)
        ..exif.imageIfd.make = 'Phone';
      final small = img.decodeJpg(smallRobotPhoto(img.encodeJpg(big))!)!;
      expect((small.width, small.height), (900, 600));
      expect(small.exif.imageIfd.make, isNot('Phone'));
      expect(smallRobotPhoto(utf8.encode('not a picture')), isNull);
    });

    test('wait for the internet, and are sent once', () async {
      await signIn(UserRole.leader, ftc: false);
      final service = RobotPhotoService.forTest();
      var online = false;
      final sent = <int>[];
      service.debugRpc = (name, params) async {
        if (!online) throw const SocketException('offline');
        if (name == 'robot_photos_since') return const [];
        sent.add(params['p_team'] as int);
        return '2026-12-27T10:00:00Z';
      };
      expect(await service.put('2026isde1', 254, picture), isTrue);
      await service.sendWaiting();
      expect(service.isWaiting('2026isde1', 254), isTrue);
      expect(service.of('2026isde1', 254), isNotNull);
      expect(service.of('2026isde2', 254), isNull);

      // After a restart it is still there and still waits.
      final again = RobotPhotoService.forTest()..debugRpc = service.debugRpc;
      online = true;
      await again.open('2026isde1');
      expect(again.of('2026isde1', 254), isNotNull);
      await again.sendWaiting();
      await again.sendWaiting();
      expect(sent, [254]);
      expect(again.isWaiting('2026isde1', 254), isFalse);
    });

    test('of other teams come from the server', () async {
      await signIn(UserRole.scouter, ftc: false);
      final service = RobotPhotoService.forTest();
      final asked = <Object?>[];
      service.debugRpc = (name, params) async {
        asked.add(params['p_since']);
        return [
          {
            'team_number': 1690,
            'image': base64Encode(picture),
            'mime': 'image/jpeg',
            'updated_at': '2026-12-27T10:00:00Z',
          }
        ];
      };
      await service.open('2026isde1');
      expect(service.of('2026isde1', 1690), isNotNull);
      final again = RobotPhotoService.forTest()..debugRpc = service.debugRpc;
      await again.open('2026isde1');
      expect(asked, [null, '2026-12-27T10:00:00Z']);
    });
  });

  test('the points of FTC are not explained with the FRC game', () {
    final points = TeamMetric.of(ftcFile).firstWhere((m) => m.id == 'points');
    expect(points.meaning, isNot(contains('fuel')));
    expect(points.meaning, contains('from the answers in the forms'));
  });

  group('FTC Super Scouting and Pit Scouting', () {
    testWidgets('have their tabs, and say that they come soon', (tester) async {
      await signIn(UserRole.leader);
      CurrentEvent.instance.debugSet([event], event);
      await tester
          .pumpWidget(const MaterialApp(home: Scaffold(body: ScoutHub())));
      await tester.pump();
      for (final tab in ['Super', 'Pit']) {
        await tester.tap(find.text(tab));
        await tester.pump();
        expect(find.text('Coming soon'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a Leader can set the Strategy code and open the forms',
        (tester) async {
      await signIn(UserRole.leader);
      await tester.pumpWidget(const MaterialApp(home: LeaderOperationsPage()));
      await tester.pump();
      expect(find.text('New Strategy code'), findsOneWidget);
      expect(find.text('Forms'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
