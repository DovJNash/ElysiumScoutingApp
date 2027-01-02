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
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/compare_score.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/pick_list_service.dart';
import 'package:frc_scouting_app/widgets/compare_view.dart';
import 'package:frc_scouting_app/widgets/pick_list_view.dart' show metricsOf;
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';

/// V3.2: the person who compares chooses the criteria.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const event = CompetitionInfo(id: '2026test', name: 'Event', teams: [
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
    TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: ''),
    TeamInfo(number: 5951, name: 'Makers Assemble', logoUrl: ''),
    TeamInfo(number: 2230, name: 'General Angels', logoUrl: ''),
    TeamInfo(number: 4590, name: 'GreenBlitz', logoUrl: ''),
  ]);

  ScoutingEntry form(int team, int number,
      {int auto = 0, int teleop = 0, int? driver}) {
    final answers = FormAnswers()
      ..setCount('shot', auto, autoPeriod)
      ..setCount('shot', teleop, teleopPeriod);
    if (driver != null) answers.set('driver', driver);
    return matchEntry(
      FormLibrary.instance.formFor(FormKind.match, event.id)!,
      answers,
      FormStamp(
        id: '$team-$number',
        uniqueKey: '$team-$number',
        competition: event.id,
        scouterId: 's',
        scouterName: 'Dana',
        team: team,
        seconds: 200,
        createdAt: '2026-12-24T10:00:00Z',
      ),
      (level: 'qm', set: 1, number: number),
    );
  }

  Future<void> signIn(String id, String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'current_frc_user_v3_${SupabaseConfig.projectRef}',
      json.encode(
          UserModel(id: id, name: name, role: 'Strategy', teamNumber: 1937)
              .toMap()),
    );
    await AuthService.instance.restoreSession();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    BlobStore.debugInstance = MemoryBlobStore();
    await LocaleService.instance.setLocale(const Locale('en'));
    await signIn('me', 'Noa');
    FormLibrary.instance.debugSet([
      FormFile.tryDecode(
          File('assets/forms/frc-2026-match.json').readAsStringSync())!,
    ]);
    // 1690 is the best in Autonomous, 254 in Teleop. Nobody rated the driver
    // of 5951, and nobody scouted 4590.
    DataRepository.instance.scouting = [
      form(1690, 1, auto: 20, teleop: 30, driver: 5),
      form(1690, 2, auto: 20, teleop: 30, driver: 5),
      form(254, 1, auto: 10, teleop: 50, driver: 3),
      form(254, 2, auto: 10, teleop: 50, driver: 3),
      form(5951, 1, auto: 0, teleop: 10),
      form(2230, 1, auto: 10, teleop: 50, driver: 3),
      form(2230, 2, auto: 10, teleop: 50, driver: 3),
    ];
    EventNumbers.instance.debugOpen(event);
    PickListService.instance.debugReset();
  });
  tearDownAll(() => DataRepository.instance.scouting = []);

  List<TeamStandingSummary> all() => EventNumbers.instance.standings;
  List<TeamStandingSummary> teams(List<int> numbers) =>
      [for (final n in numbers) all().firstWhere((t) => t.teamNum == n)];
  List<CompareResult> score(List<int> numbers, List<TeamMetric> criteria) =>
      compareTeams(teams: teams(numbers), event: all(), criteria: criteria);

  group('The score', () {
    test('without criteria there is none', () {
      for (final r in score([1690, 254], const [])) {
        expect(r.score, isNull);
        expect(r.place, isNull);
        expect(r.missing, isEmpty);
      }
      expect(score([], [TeamMetric.points]), isEmpty);
    });

    test('the order of the criteria decides', () {
      const auto = TeamMetric.autoFuel, teleop = TeamMetric.teleopFuel;
      var results = score([254, 1690], [auto, teleop]);
      // 1690: (1 x 2 + 0.5 x 1) / 3; 254: (0.5 x 2 + 1 x 1) / 3.
      expect([for (final r in results) r.team.teamNum], [1690, 254]);
      expect([for (final r in results) r.place], [1, 2]);
      expect(results[0].score, closeTo(250 / 3, .001));
      expect(results[1].score, closeTo(200 / 3, .001));

      results = score([254, 1690], [teleop, auto]);
      expect([for (final r in results) r.team.teamNum], [254, 1690]);
      expect(results[0].score, closeTo(250 / 3, .001));
    });

    test('a missing number is left out and is not a 0', () {
      final results =
          score([5951, 254], [TeamMetric.driver, TeamMetric.autoFuel]);
      final makers = results.firstWhere((r) => r.team.teamNum == 5951);
      expect(makers.missing, [TeamMetric.driver]);
      expect(makers.score, 0); // the lowest in Autonomous, which it has
      final poofs = results.firstWhere((r) => r.team.teamNum == 254);
      expect(poofs.missing, isEmpty);
      // The lowest driver at the event, and half way in Autonomous.
      expect(poofs.score, closeTo(100 / 6, .001));
    });

    test('a team without any of the numbers has no place, and is last', () {
      final results = score([5951, 254, 1690], [TeamMetric.driver]);
      expect([for (final r in results) (r.team.teamNum, r.place)],
          [(1690, 1), (254, 2), (5951, null)]);
      expect(results.last.score, isNull);
      expect(results.last.missing, [TeamMetric.driver]);
    });

    test('equal teams share a place', () {
      final results = score(
          [254, 5951, 2230, 1690], [TeamMetric.teleopFuel, TeamMetric.points]);
      expect([for (final r in results) (r.team.teamNum, r.place)],
          [(254, 1), (2230, 1), (1690, 3), (5951, 4)]);
    });

    test('everybody the same is the best', () {
      final same = teams([254, 2230]);
      final results = compareTeams(
          teams: same, event: same, criteria: [TeamMetric.autoFuel]);
      expect([for (final r in results) (r.score, r.place)],
          [(100.0, 1), (100.0, 1)]);
      final one = teams([5951]);
      expect(
          compareTeams(teams: one, event: one, criteria: [TeamMetric.points])
              .single
              .score,
          100);
    });
  });

  group('The page', () {
    void size(WidgetTester tester, double width) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    var opened = 0;
    Future<void> show(WidgetTester tester,
        [List<int> compared = const [254, 1690, 5951]]) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CompareView(
            key: ValueKey(opened++),
            competition: event,
            teams: compared,
            onChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    /// The names of the criteria, from top to bottom, and whether they are on.
    List<(String, bool)> offered(WidgetTester tester) => [
          for (final c in tester
              .widgetList<CheckboxListTile>(find.byType(CheckboxListTile)))
            ((c.key! as ValueKey).value as String, c.value!),
        ];

    Future<void> tick(WidgetTester tester, String id) async {
      final tile = find.byKey(ValueKey(id));
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.tapAt(const Offset(20, 10));
      await tester.pumpAndSettle();
    }

    String t(String key) => LocaleService.instance.text(key);

    for (final (language, width) in [
      ('en', 360.0),
      ('he', 360.0),
      ('en', 1280.0),
      ('he', 1280.0),
    ]) {
      testWidgets('nothing is chosen at first ($language, ${width.round()})',
          (tester) async {
        size(tester, width);
        await LocaleService.instance.setLocale(Locale(language));
        await show(tester);
        expect(find.text(t('Choose what to compare')), findsOneWidget);
        expect(find.text(t('Place')), findsNothing);
        expect(find.text(t('Score')), findsNothing);
        expect(find.text(t('Points')), findsNothing);
        expect(find.text('Orbit'), findsOneWidget);

        await tester.tap(find.text(t('Choose what to compare')));
        await tester.pumpAndSettle();
        // Every criterion of the form, and none is on.
        expect(offered(tester),
            [for (final m in metricsOf(event.id)) (m.id, false)]);
        expect(tester.takeException(), isNull);

        await tick(tester, 'shot.teleop');
        await tick(tester, 'driver');
        await close(tester);
        expect(find.text(t('1st')), findsNWidgets(2), reason: 'a tie');
        expect(find.text(t('Teleop fuel')), findsOneWidget);
        expect(find.text(t('Points')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('only what is ticked is in the table, by importance',
        (tester) async {
      size(tester, 360);
      await show(tester);
      await tester.tap(find.text('Choose what to compare'));
      await tester.pumpAndSettle();
      await tick(tester, 'shot.auto');
      await tick(tester, 'shot.teleop');
      expect(offered(tester).take(3), [
        ('shot.auto', true),
        ('shot.teleop', true),
        ('points', false),
      ]);
      await close(tester);

      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      List<String> row(String label) {
        final y = tester.getCenter(find.text(label)).dy;
        final cells = [
          for (final e in find.byType(Text).evaluate())
            if ((e.widget as Text).data case final text? when text != label)
              if ((e.renderObject! as RenderBox) case final box)
                (box.localToGlobal(box.size.center(Offset.zero)), text),
        ]..sort((a, b) => a.$1.dx.compareTo(b.$1.dx));
        return [
          for (final (at, text) in cells)
            if ((at.dy - y).abs() < 14 && at.dx > 100) text,
        ];
      }

      expect(row('Place'), ['2nd', '1st', '3rd']);
      expect(row('Score'), ['66.7', '83.3', '0']);
      expect(top('AUTO fuel'), lessThan(top('Teleop fuel')));
      expect(find.text('Driver'), findsNothing);
      expect(find.text('Consistency'), findsNothing);
      // The average of the event is next to each one.
      expect(find.text('Average 10'), findsOneWidget);
      expect(find.text('Average 35'), findsOneWidget);
      // One match is not much.
      expect(find.text('5951: Only 1 match scouted'), findsOneWidget);

      // Teleop is dragged above Autonomous: now 254 is the best.
      await tester.tap(find.text('What to compare (2)'));
      await tester.pumpAndSettle();
      final handle = find.byIcon(Icons.drag_handle_rounded).at(1);
      final drag = await tester.startGesture(tester.getCenter(handle));
      for (var i = 0; i < 8; i++) {
        await drag.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(offered(tester).first, ('shot.teleop', true));
      await close(tester);
      expect(row('Place'), ['1st', '2nd', '3rd']);
      expect(top('Teleop fuel'), lessThan(top('AUTO fuel')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('says what is missing, also for a team nobody scouted',
        (tester) async {
      size(tester, 360);
      await show(tester, [254, 5951, 4590]);
      await tester.tap(find.text('Choose what to compare'));
      await tester.pumpAndSettle();
      await tick(tester, 'driver');
      await tick(tester, 'shot.auto');
      await close(tester);
      expect(find.text('5951: No data for Driver, so it is not in the score.'),
          findsOneWidget);
      expect(find.text('4590: Not scouted yet'), findsOneWidget);
      expect(find.text('3rd'), findsNothing);
    });

    testWidgets('the choice stays on the device, for each person',
        (tester) async {
      size(tester, 360);
      await show(tester);
      await tester.tap(find.text('Choose what to compare'));
      await tester.pumpAndSettle();
      await tick(tester, 'driver');
      await tick(tester, 'points');
      await close(tester);

      await show(tester);
      expect(find.text('What to compare (2)'), findsOneWidget);
      await tester.tap(find.text('What to compare (2)'));
      await tester.pumpAndSettle();
      expect(offered(tester).take(2), [('driver', true), ('points', true)]);
      await close(tester);

      // Somebody else signs in on this phone.
      await signIn('other', 'Dana');
      await show(tester);
      expect(find.text('Choose what to compare'), findsOneWidget);

      await signIn('me', 'Noa');
      await show(tester);
      await tester.tap(find.text('What to compare (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(offered(tester).where((c) => c.$2), isEmpty);
      await close(tester);
      expect(find.text('Choose what to compare'), findsOneWidget);
      expect(find.text('Place'), findsNothing);
      await show(tester);
      expect(find.text('Choose what to compare'), findsOneWidget);
    });
  });
}
