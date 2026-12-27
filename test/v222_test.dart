import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  var n = 0;
  ScoutingEntry form(
    int team,
    int match, {
    String level = 'qm',
    int fuel = 0,
    int defence = 0,
    int driver = 0,
  }) {
    n++;
    return ScoutingEntry.fromMap({
      'ID': 'f$n',
      'uniqueKey': 'u$n',
      'competition': 'c',
      'scouterId': 's$n',
      'scouterName': 'Scout $n',
      'teamNum': team,
      'matchNum': match,
      'matchLevel': level,
      'matchSet': 1,
      'teleopShoot': fuel,
      'doingDefence': defence,
      'driverSkill': driver,
    });
  }

  final competition = CompetitionInfo(
    id: 'c',
    name: 'Event',
    teams: [
      for (var i = 1; i <= 12; i++)
        TeamInfo(number: 100 + i, name: 'Robot $i', logoUrl: ''),
    ],
  );

  List<TeamStandingSummary> standings(List<ScoutingEntry> forms) =>
      AnalyticsService.computeTeamStandings(
        competition: competition,
        scoutingEntries: forms,
        superEntries: const [],
      );

  TbaMatch match(int number, List<int> red, List<int> blue, {int? score}) =>
      TbaMatch(
        key: 'c_qm$number',
        competitionKey: 'c',
        matchLevel: 'qm',
        matchNumber: number,
        setNumber: 1,
        redTeams: red,
        blueTeams: blue,
        scheduledAt: null,
        redScore: score,
        blueScore: score,
      );

  Widget list(List<TeamStandingSummary> teams, TeamListChoice choice) =>
      MaterialApp(
        home: Scaffold(
          body: TeamNumbersView(
            competition: competition,
            standings: teams,
            choice: choice,
            source: 'source',
          ),
        ),
      );

  /// Tall enough for every row, so nothing is left unbuilt.
  void tallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('match by match', () {
    test('each match once, in playing order, with the median', () {
      final t = standings([
        form(101, 1, level: 'sf', fuel: 50),
        form(101, 7, fuel: 10),
        form(101, 7, fuel: 12),
        form(101, 7, fuel: 100),
        form(101, 2, fuel: 30, defence: 6),
      ]).single;
      expect([for (final m in t.matches) '${m.level}${m.number}'],
          ['qm2', 'qm7', 'sf1']);
      expect([for (final m in t.matches) m.points], [30, 12, 50]);
      expect(t.matches[1].forms, 3);
      expect(t.matches.first.did('defense'), isTrue);
      expect(t.matchesScouted, 3);
    });
  });

  group('ranking', () {
    test('teams without a rating come last, without a place', () {
      final ranked = rankTeams(
        standings([
          form(101, 1, fuel: 90),
          form(102, 1, fuel: 10, driver: 4),
          form(103, 1, fuel: 20, driver: 10),
        ]),
        TeamMetric.driver,
      );
      expect([for (final r in ranked) (r.$1, r.$2.teamNum)],
          [(1, 103), (2, 102), (null, 101)]);
    });

    test('numbers are short', () {
      expect(shortNumber(199), '199');
      expect(shortNumber(126.33333333333333), '126.3');
      expect(TeamMetric.climb.format(0.5), '50%');
      expect(TeamMetric.driver.format(null), '-');
    });

    test('the next match is the first one not played', () {
      final matches = [
        match(1, [101, 102, 103], [104, 105, 106], score: 10),
        match(2, [107, 108, 109], [110, 111, 112]),
        match(3, [101, 108, 109], [110, 111, 112]),
      ];
      expect(nextMatchOf(101, matches)?.matchNumber, 3);
      expect(nextMatchOf(104, matches), isNull);
    });
  });

  group('teams list', () {
    testWidgets('shows every team, and warns about a single match',
        (tester) async {
      tallScreen(tester);
      final teams = standings([
        for (var i = 1; i <= 12; i++) form(100 + i, 1, fuel: i * 10),
        form(101, 2, fuel: 10),
      ]);
      await tester.pumpWidget(list(teams, TeamListChoice()));
      for (var i = 1; i <= 12; i++) {
        expect(find.text('${100 + i} — Robot $i'), findsOneWidget);
      }
      expect(find.text('Only 1 match scouted'), findsNWidgets(11));
      expect(find.text('2 matches scouted'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a match shows its robots, also one nobody scouted',
        (tester) async {
      tallScreen(tester);
      final teams = standings([
        form(101, 1, fuel: 10),
        form(104, 1, fuel: 20),
        form(112, 1, fuel: 30),
      ]);
      final choice = TeamListChoice()
        ..match = match(5, [101, 102, 103], [104, 105, 106]);
      await tester.pumpWidget(list(teams, choice));
      expect(find.text('101 — Robot 1'), findsOneWidget);
      expect(find.text('112 — Robot 12'), findsNothing);
      expect(find.text('Not scouted yet'), findsNWidgets(4));
    });

    testWidgets('sorting by driver moves the teams', (tester) async {
      tallScreen(tester);
      final teams = standings([
        form(101, 1, fuel: 90, driver: 2),
        form(102, 1, fuel: 10, driver: 10),
      ]);
      await tester.pumpWidget(list(teams, TeamListChoice()));
      double top(String team) => tester.getTopLeft(find.text(team)).dy;
      expect(top('101 — Robot 1'), lessThan(top('102 — Robot 2')));
      await tester.tap(find.text('Points'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Driver').last);
      await tester.pumpAndSettle();
      expect(top('102 — Robot 2'), lessThan(top('101 — Robot 1')));
      expect(find.text('5/5'), findsOneWidget);
    });

    testWidgets('a team opens its page with every match', (tester) async {
      tallScreen(tester);
      final teams = standings([
        form(101, 1, fuel: 10),
        form(101, 4, fuel: 33, driver: 8),
      ]);
      await tester.pumpWidget(list(teams, TeamListChoice()));
      await tester.tap(find.text('101 — Robot 1'));
      await tester.pumpAndSettle();
      expect(find.text('Averages of 2 scouted matches.'), findsOneWidget);
      expect(find.text('Qualification 1'), findsOneWidget);
      expect(find.text('Qualification 4'), findsOneWidget);
      expect(find.text('21.5'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
