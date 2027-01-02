import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/simple_charts.dart';
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';

/// V3.2: the graphs of the Data page and the team's page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    FormLibrary.instance.debugSet([]);
  });

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget page(Widget chart, {bool dark = false}) => MaterialApp(
        theme: dark ? Elysium.darkTheme() : Elysium.theme(),
        home: Directionality(
          textDirection: LocaleService.instance.isHebrew
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: ListView(children: [chart]),
            ),
          ),
        ),
      );

  group('The chart', () {
    test('a missing value is a gap, a 0 is not', () {
      expect(barHeights([10, null, 5, 0], top: 10, space: 100),
          [100, null, 50, 2]);
      // Everything is 0, or nothing is known.
      expect(barHeights([0, null], top: 0, space: 100), [2, null]);
      expect(barHeights(const [], top: 0, space: 100), isEmpty);
    });

    testWidgets('its numbers can be heard', (tester) async {
      final semantics = tester.ensureSemantics();
      size(tester, 360, 700);
      await tester.pumpWidget(page(BarsChart(
        title: 'Points',
        lineLabel: 'Event average',
        bars: const [('1690', 62.31), ('254', 0), ('4590', null)],
        line: 31.155,
        note: (i) => i == 1 ? 'Only 1 match scouted' : null,
        format: shortNumber,
      )));
      expect(
        find.bySemanticsLabel(
            'Points. 1690: 62.3, 254: 0 (Only 1 match scouted), '
            '4590: No data. Event average 31.2'),
        findsOneWidget,
      );
      expect(find.text('Event average 31.2'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a tap shows the number of a bar', (tester) async {
      size(tester, 360, 700);
      await tester.pumpWidget(page(const BarsChart(
        title: 'Points',
        bars: [('1690', 62.3), ('4590', null)],
        format: shortNumber,
      )));
      final chart = tester.getRect(find.byKey(const ValueKey('bars')));
      await tester.tapAt(chart.centerLeft + const Offset(10, 0));
      await tester.pump();
      expect(find.text('1690: 62.3'), findsOneWidget);
      await tester.tapAt(chart.centerRight - const Offset(10, 0));
      await tester.pump();
      expect(find.text('4590: No data'), findsOneWidget);
    });

    testWidgets('works with one bar, and with none', (tester) async {
      size(tester, 360, 700);
      await tester.pumpWidget(
          page(const BarsChart(bars: [('Q1', 7)], format: shortNumber)));
      expect(tester.takeException(), isNull);
      await tester
          .pumpWidget(page(const BarsChart(bars: [], format: shortNumber)));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('bars')), findsNothing);
    });

    for (final language in ['en', 'he']) {
      for (final width in [360.0, 1280.0]) {
        testWidgets('60 teams fit ($language, ${width.round()})',
            (tester) async {
          size(tester, width, 800);
          await LocaleService.instance.setLocale(Locale(language));
          await tester.pumpWidget(page(
            BarsChart(
              title: 'Nectar into a Flower · AUTO, a long name',
              lineLabel: 'Event average',
              bars: [
                for (var i = 0; i < 60; i++)
                  ('${10900 + i}', i > 50 ? null : 346.7 - i * 6),
              ],
              line: 180,
              values: true,
              format: shortNumber,
            ),
            dark: true,
          ));
          expect(tester.takeException(), isNull);
          final chart = tester.getRect(find.byKey(const ValueKey('bars')));
          expect(chart.left, greaterThanOrEqualTo(16));
          expect(chart.right, lessThanOrEqualTo(width - 16));
        });
      }
    }
  });

  group('On the pages', () {
    var n = 0;
    ScoutingEntry form(int team, int match, int fuel) {
      n++;
      return ScoutingEntry.fromMap({
        'ID': 'f$n',
        'uniqueKey': 'u$n',
        'competition': 'c',
        'scouterId': 's$n',
        'scouterName': 'Scout',
        'teamNum': team,
        'matchNum': match,
        'matchLevel': 'qm',
        'matchSet': 1,
        'teleopShoot': fuel,
      });
    }

    final competition = CompetitionInfo(id: 'c', name: 'Event', teams: [
      for (var i = 101; i <= 160; i++)
        TeamInfo(number: i, name: 'Robot $i', logoUrl: ''),
    ]);
    Widget data(List<ScoutingEntry> forms) => MaterialApp(
          home: Scaffold(
            body: TeamNumbersView(
              competition: competition,
              standings: AnalyticsService.computeTeamStandings(
                competition: competition,
                scoutingEntries: forms,
                superEntries: const [],
              ),
              choice: TeamListChoice(),
              source: 'source',
            ),
          ),
        );
    BarsChart chart(WidgetTester tester) =>
        tester.widget<BarsChart>(find.byType(BarsChart));

    testWidgets('Data shows every team, the best first, and the average',
        (tester) async {
      size(tester, 360, 900);
      await tester.pumpWidget(data([
        form(101, 1, 10),
        form(102, 1, 40),
        form(102, 2, 60),
        form(103, 1, 30),
      ]));
      await tester.pump();
      expect(chart(tester).bars, [('102', 50.0), ('103', 30.0), ('101', 10.0)]);
      expect(chart(tester).line, 30);
      expect(chart(tester).note!(0), isNull);
      expect(chart(tester).note!(2), 'Only 1 match scouted');
      // While searching, the list is what matters.
      await tester.enterText(find.byType(TextField), '103');
      await tester.pumpAndSettle();
      expect(find.byType(BarsChart), findsNothing);
      expect(find.text('103 — Robot 103'), findsOneWidget);
    });

    testWidgets('the number in the graph can be chosen on a laptop',
        (tester) async {
      size(tester, 960, 900);
      await tester.pumpWidget(data([
        form(101, 1, 10),
        form(102, 1, 40),
      ]));
      await tester.pump();
      final before = chart(tester).bars;
      final other = TeamMetric.of(FormLibrary.instance.dataForm('c'))
          .firstWhere((m) => m.id != TeamMetric.points.id);
      final picker = find.byType(DropdownButton<TeamMetric>);
      // Right above the graph.
      expect(tester.getBottomLeft(picker).dy,
          lessThan(tester.getTopLeft(find.byType(BarsChart)).dy));
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text(other.label).last);
      await tester.pumpAndSettle();
      expect(tester.widget<DropdownButton<TeamMetric>>(picker).value, other);
      expect(chart(tester).bars, isNot(before));
      expect(tester.takeException(), isNull);
    });

    testWidgets('60 teams on a phone and on a laptop', (tester) async {
      for (final width in [360.0, 1280.0]) {
        size(tester, width, 900);
        await tester
            .pumpWidget(data([for (var i = 101; i <= 160; i++) form(i, 1, i)]));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(chart(tester).bars, hasLength(60));
      }
    });

    testWidgets('a team has its matches, with its own average', (tester) async {
      size(tester, 360, 3000);
      await tester.pumpWidget(data([
        form(101, 1, 10),
        form(101, 5, 30),
        form(102, 1, 40),
      ]));
      await tester.tap(find.text('101 — Robot 101'));
      await tester.pumpAndSettle();
      expect(chart(tester).bars, [('Q1', 10.0), ('Q5', 30.0)]);
      expect(chart(tester).line, 20);
      // Next to its numbers: the event, and its best and worst match.
      expect(
        find.text('Event average 30 • Best match 30, worst match 10'),
        findsWidgets,
      );
      expect(find.byType(BarWithAverage), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one match has no graph and no best match', (tester) async {
      size(tester, 360, 3000);
      await tester.pumpWidget(data([form(101, 1, 10), form(102, 1, 40)]));
      await tester.tap(find.text('101 — Robot 101'));
      await tester.pumpAndSettle();
      expect(find.byType(BarsChart), findsNothing);
      expect(find.text('Event average 25'), findsWidgets);
      expect(find.textContaining('Best match'), findsNothing);
      expect(find.textContaining('Only 1 match scouted'), findsOneWidget);
    });
  });
}
