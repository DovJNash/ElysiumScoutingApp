import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';

/// V2.2.3: a match on the team page opens the form of that match.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> signIn(String role) async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(id: 'me', name: 'Me', role: role, teamNumber: 1937).toMap(),
      ),
    });
    await AuthService.instance.restoreSession();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    DataRepository.instance.scouting = [];
  });

  ScoutingEntry form(
    String id,
    int match, {
    String scouter = 'Noa',
    int fuel = 0,
    String notes = '',
  }) =>
      ScoutingEntry.fromMap({
        'ID': id,
        'uniqueKey': id,
        'competition': 'c',
        'scouterId': 's-$scouter',
        'scouterName': scouter,
        'teamNum': 101,
        'matchNum': match,
        'matchLevel': 'qm',
        'matchSet': 1,
        'teleopShoot': fuel,
        'notes': notes,
        'createdAt': '2026-12-07T10:30:00',
      });

  const competition = CompetitionInfo(
    id: 'c',
    name: 'Event',
    teams: [TeamInfo(number: 101, name: 'Robot 1', logoUrl: '')],
  );

  Widget page(List<ScoutingEntry> forms, TeamListChoice choice) => MaterialApp(
        home: Scaffold(
          body: TeamNumbersView(
            competition: competition,
            standings: AnalyticsService.computeTeamStandings(
              competition: competition,
              scoutingEntries: forms,
              superEntries: const [],
            ),
            choice: choice,
            source: 'source',
          ),
        ),
      );

  Future<void> openTeam(WidgetTester tester, List<ScoutingEntry> forms,
      {double width = 400}) async {
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page(forms, TeamListChoice()));
    await tester.tap(find.text('101 — Robot 1'));
    await tester.pumpAndSettle();
  }

  test('each match keeps its own forms', () {
    final team = AnalyticsService.computeTeamStandings(
      competition: competition,
      scoutingEntries: [form('a', 4), form('b', 2), form('c', 4)],
      superEntries: const [],
    ).single;
    expect([
      for (final m in team.matches) [for (final e in m.entries) e.id],
    ], [
      ['b'],
      ['a', 'c'],
    ]);
  });

  testWidgets('tapping a match opens the form of that match', (tester) async {
    await signIn(UserRole.strategy);
    await openTeam(tester, [
      form('a', 1, notes: 'Broke down'),
      form('b', 4, notes: 'Very fast'),
    ]);
    await tester.tap(find.text('Qualification 4'));
    await tester.pumpAndSettle();
    expect(find.text('Very fast'), findsOneWidget);
    expect(find.text('Broke down'), findsNothing);
    expect(find.textContaining('Noa'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('several scouts: first choose whose form', (tester) async {
    await signIn(UserRole.strategy);
    await openTeam(tester, [
      form('a', 4, notes: 'From Noa'),
      form('b', 4, scouter: 'Dan', notes: 'From Dan'),
    ]);
    await tester.tap(find.text('Qualification 4'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Noa'), findsOneWidget);
    await tester.tap(find.textContaining('Dan'));
    await tester.pumpAndSettle();
    expect(find.text('From Dan'), findsOneWidget);
    expect(find.text('From Noa'), findsNothing);
  });

  testWidgets('a Leader can correct a form of our team', (tester) async {
    await signIn(UserRole.leader);
    final ours = form('a', 4);
    DataRepository.instance.scouting = [ours];
    await openTeam(tester, [ours]);
    await tester.tap(find.text('Qualification 4'));
    await tester.pumpAndSettle();
    expect(find.text('Match form'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Leader can only read a form of another team', (tester) async {
    await signIn(UserRole.leader);
    await openTeam(tester, [form('x', 4, scouter: 'Team 5987')]);
    await tester.tap(find.text('Qualification 4'));
    await tester.pumpAndSettle();
    expect(find.text('Match form'), findsOneWidget);
    expect(find.textContaining('Team 5987'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('the open team page follows a corrected form', (tester) async {
    await signIn(UserRole.leader);
    await openTeam(tester, [form('a', 4, fuel: 10)]);
    expect(find.text('77'), findsNothing);
    await tester.pumpWidget(page([form('a', 4, fuel: 77)], TeamListChoice()));
    await tester.pumpAndSettle();
    expect(find.text('77'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Hebrew on a phone: translated, nothing cut', (tester) async {
    await LocaleService.instance.setLocale(const Locale('he'));
    await signIn(UserRole.strategy);
    await openTeam(tester, [form('a', 4), form('b', 4, scouter: 'Dan')],
        width: 360);
    expect(find.textContaining('לחצו על משחק'), findsOneWidget);
    expect(find.textContaining('Tap a match'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
