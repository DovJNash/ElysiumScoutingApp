import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/alliance_text.dart';
import 'package:frc_scouting_app/widgets/assigned_match_card.dart';
import 'package:frc_scouting_app/widgets/assignments_overview.dart';
import 'package:frc_scouting_app/widgets/match_list.dart';

/// V3.1.1: the name of a team is under its number.
const names = {
  1937: 'Elysium',
  254: 'The Cheesy Poofs of San Jose',
  10695: 'Supercalifragilistic Robotics',
  5951: 'Makers Assemble',
  2230: 'General Angels',
  45900: 'Thunderboltsandlightning',
};
const red = [1937, 254, 10695], blue = [5951, 2230, 45900];

CompetitionInfo eventOf(Map<int, String> names) => CompetitionInfo(
      id: '2026test',
      name: 'District 1',
      teams: [
        for (final e in names.entries)
          TeamInfo(number: e.key, name: e.value, logoUrl: ''),
      ],
    );
final event = eventOf(names);

final match = TbaMatch(
  key: '2026test_qm1',
  competitionKey: '2026test',
  matchLevel: 'qm',
  matchNumber: 1,
  setNumber: 1,
  redTeams: red,
  blueTeams: blue,
  scheduledAt: DateTime.now().add(const Duration(minutes: 9)),
  redScore: null,
  blueScore: null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The app asks for the schedule every 2 minutes for as long as it runs.
  ScheduleService.instance.watch(() => null);

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        const UserModel(id: 'me', name: 'Noa', role: 'Leader', teamNumber: 1937)
            .toMap(),
      ),
      'tba_matches_2026test': json.encode([match.toJson()]),
      'elysium_offline_credentials': json.encode({'noa': 'only-in-tests'}),
      'assignment_overview_v2_2026test': json.encode([
        for (final (i, team) in [...red, ...blue].indexed)
          {
            'assigned_to': '$i',
            'user_name': 'Scout With A Long Name ${i + 1}',
            'match_level': 'qm',
            'set_number': 1,
            'match_number': 1,
            'team_number': team,
            'kind': 'scouting',
          },
      ]),
    });
    await AuthService.instance.restoreSession();
    await LocaleService.instance.setLocale(const Locale('en'));
    CurrentEvent.instance.debugSet([event], event);
    EventMatches.instance.debugSet(event.id, [match]);
  });

  Future<void> show(WidgetTester tester, Widget page, double width) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The name stands under the number, over the same place.
  void expectUnder(WidgetTester tester, Finder name, Finder number) {
    final below = tester.getRect(name), above = tester.getRect(number);
    expect(below.top, greaterThanOrEqualTo(above.bottom - 1));
    expect(below.overlaps(above.translate(0, below.top - above.top)), isTrue);
  }

  test('a number is not a name', () {
    CurrentEvent.instance.debugSet(
      [],
      eventOf({1: '1', 2: 'Team 2', 3: 'Team Three'}),
    );
    expect([
      for (final n in [1, 2, 3, 4]) CurrentEvent.instance.teamName(n)
    ], [
      '',
      '',
      'Team Three',
      ''
    ]);
  });

  testWidgets('without names the robots stay on one line', (tester) async {
    CurrentEvent.instance.debugSet([], eventOf({1937: 'Team 1937'}));
    await show(tester, const AllianceText(red: red, blue: blue), 390);
    expect(find.textContaining('Team 1937'), findsNothing);
    expect(find.byType(TeamNameText), findsNothing);
    expect(tester.getSize(find.byType(AllianceText)).height, lessThan(24));
  });

  for (final width in [311.0, 390.0, 1280.0]) {
    for (final hebrew in [false, true]) {
      testWidgets(
          'both alliances with names, $width wide${hebrew ? ', in Hebrew' : ''}',
          (tester) async {
        await tester.runAsync(() =>
            LocaleService.instance.setLocale(Locale(hebrew ? 'he' : 'en')));
        await show(
          tester,
          ListView(padding: const EdgeInsets.all(16), children: [
            MatchRow(match: match, onTap: () {}),
          ]),
          width,
        );
        expect(tester.takeException(), isNull);
        for (final MapEntry(key: number, value: name) in names.entries) {
          expectUnder(tester, find.text(name), find.text('$number'));
        }
        // Red first, in Hebrew too, and close together on a laptop.
        final left = [
          for (final n in [...red, ...blue])
            tester.getTopLeft(find.text('$n')).dx,
        ];
        expect(left, [...left]..sort());
        expect(left.last - left.first, lessThan(600));
      });
    }
  }

  testWidgets('names that come later show up', (tester) async {
    CurrentEvent.instance.debugSet([], eventOf({}));
    await show(tester, const AllianceText(red: red, blue: blue), 390);
    expect(find.text('Elysium'), findsNothing);
    CurrentEvent.instance.upsert(event);
    await tester.pump();
    expect(find.text('Elysium'), findsOneWidget);
  });

  testWidgets('a table has the names under the numbers', (tester) async {
    await show(
      tester,
      MatchTable(
        matches: [match],
        next: match,
        start: (m) => m.shownTime,
        robot: (m, team, red) => RobotNumber(team, red: red),
      ),
      1000,
    );
    expect(tester.takeException(), isNull);
    expectUnder(tester, find.text('Elysium'), find.text('\u20661937\u2069'));
    expect(find.byType(TeamNameText), findsNWidgets(6));
  });

  for (final width in [311.0, 390.0, 1000.0]) {
    testWidgets('the assignments, $width wide', (tester) async {
      await show(tester, AssignmentsOverview(competition: event), width);
      await tester.tap(find.text('By match'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expectUnder(tester, find.text('Elysium'), find.text('\u20661937\u2069'));
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final width in [311.0, 390.0]) {
    testWidgets('the card of your match, $width wide', (tester) async {
      await show(
        tester,
        ListView(children: [
          AssignedMatchCard(
            assignment: const MatchAssignment(
              competitionId: '2026test',
              matchLevel: 'qm',
              setNumber: 1,
              matchNumber: 1,
              teamNumber: 254,
            ),
            match: match,
            competition: event,
          ),
        ]),
        width,
      );
      expect(tester.takeException(), isNull);
      expectUnder(tester, find.text('Elysium'), find.text('1937'));
      // Red and blue are as high, whatever the names are.
      final heights = {
        for (final name in names.values) tester.getTopLeft(find.text(name)).dy,
      };
      expect(heights, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a long word gets smaller instead of being cut in two',
      (tester) async {
    double? sizeOf(String name) =>
        tester.widget<Text>(find.text(name)).style!.fontSize;
    Future<void> show(double width) => tester.pumpWidget(MaterialApp(
          home: Center(
            child: SizedBox(
              width: width,
              child: const Column(children: [
                TeamNameText('Steampunk', maxLines: 2),
                TeamNameText('A B', maxLines: 2),
              ]),
            ),
          ),
        ));
    // Every letter of the test font is as wide as it is high: 9 x 11 = 99.
    await show(90);
    expect(sizeOf('Steampunk'), inInclusiveRange(9, 10));
    expect(tester.getSize(find.text('Steampunk')).height, lessThan(14));
    expect(sizeOf('A B'), 11);
    await show(120);
    expect(sizeOf('Steampunk'), 11);
    // Never too small to read.
    await show(30);
    expect(sizeOf('Steampunk'), 7.5);
    // It ends in "…" then, in one line (V3.1.4).
    expect(tester.getSize(find.text('Steampunk')).height, lessThan(12));
  });
}
