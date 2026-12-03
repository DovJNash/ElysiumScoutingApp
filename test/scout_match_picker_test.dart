import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/scout_match_picker.dart';

TbaMatch _qual(int number, List<int> red, List<int> blue) => TbaMatch(
      key: 'practice_qm$number',
      competitionKey: 'practice',
      matchLevel: 'qm',
      matchNumber: number,
      setNumber: 1,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: null,
      redScore: null,
      blueScore: null,
    );

void main() {
  const competition = CompetitionInfo(
    id: 'practice',
    name: 'Practice',
    teams: [
      TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
    ],
  );

  setUp(() async {
    // The schedule this device saved earlier (no server in tests).
    SharedPreferences.setMockInitialValues({
      'elysium_generated_schedule_practice': json.encode([
        _qual(1, [1937, 2, 3], [4, 5, 6]).toJson(),
        _qual(2, [7, 8, 9], [10, 11, 12]).toJson(),
      ]),
    });
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  Future<void> pump(
    WidgetTester tester, {
    void Function(TbaMatch, TeamInfo)? onPick,
    VoidCallback? onManual,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScoutMatchPicker(
            competition: competition,
            onPick: onPick ?? (_, __) {},
            onManual: onManual ?? () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('choose a match, then a robot', (tester) async {
    TbaMatch? pickedMatch;
    TeamInfo? pickedTeam;
    await pump(
      tester,
      onPick: (match, team) {
        pickedMatch = match;
        pickedTeam = team;
      },
    );

    expect(find.text('Qualification 1'), findsOneWidget);
    expect(find.text('Qualification 2'), findsOneWidget);

    await tester.tap(find.text('Qualification 1'));
    await tester.pumpAndSettle();
    expect(find.text('Red alliance'), findsOneWidget);
    expect(find.text('Blue alliance'), findsOneWidget);

    await tester.tap(find.textContaining('1937'));
    await tester.pumpAndSettle();
    expect(pickedMatch?.matchNumber, 1);
    expect(pickedTeam?.number, 1937);
    expect(pickedTeam?.name, 'Elysium');
  });

  testWidgets('search by team number filters the matches', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), '10');
    await tester.pumpAndSettle();
    expect(find.text('Qualification 1'), findsNothing);
    expect(find.text('Qualification 2'), findsOneWidget);
  });

  testWidgets('a match that is not listed goes to manual entry',
      (tester) async {
    var manual = false;
    await pump(tester, onManual: () => manual = true);
    await tester.ensureVisible(find.text('Match not listed? Enter its number'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Match not listed? Enter its number'));
    expect(manual, isTrue);
  });
}
