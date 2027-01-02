import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/event_averages.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';

/// V3.2: the averages that stand next to a number.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const event = CompetitionInfo(id: '2026test', name: 'Event', teams: []);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    FormLibrary.instance.debugSet([
      FormFile.tryDecode(
          File('assets/forms/frc-2026-match.json').readAsStringSync())!,
    ]);
  });

  ScoutingEntry form(int team, int number,
      {int auto = 0,
      int teleop = 0,
      int? driver,
      int? delivered,
      String level = 'qm',
      String scout = 'Dana'}) {
    final answers = FormAnswers()
      ..setCount('shot', auto, autoPeriod)
      ..setCount('shot', teleop, teleopPeriod);
    if (driver != null) answers.set('driver', driver);
    if (delivered != null) answers.setCount('delivered', delivered);
    return matchEntry(
      FormLibrary.instance.formFor(FormKind.match, event.id)!,
      answers,
      FormStamp(
        id: '$team-$level$number-$scout',
        uniqueKey: '$team-$level$number-$scout',
        competition: event.id,
        scouterId: scout,
        scouterName: scout,
        team: team,
        seconds: 200,
        createdAt: '2026-12-24T10:00:00Z',
      ),
      (level: level, set: 1, number: number),
    );
  }

  List<TeamStandingSummary> standings(List<ScoutingEntry> forms) =>
      AnalyticsService.computeTeamStandings(
        competition: event,
        scoutingEntries: forms,
        superEntries: const [],
      );

  FormQuestion question(String key) =>
      FormLibrary.instance.dataForm(event.id).question(key)!;

  test('the event average counts every team once', () {
    final teams = standings([
      form(1, 1, teleop: 10, driver: 4),
      form(1, 2, teleop: 20, driver: 5),
      form(1, 3, teleop: 30, driver: 3),
      form(2, 1, teleop: 40, driver: 2),
      // Nobody rated the driver: this team is left out, not a 0.
      form(3, 1, teleop: 60),
    ]);
    expect(eventAverage(teams, TeamMetric.teleopFuel), 40);
    expect(eventAverage(teams, TeamMetric.driver), 3);
    expect(eventAverage(teams, TeamMetric.delivered), isNull);
    expect(eventAverage(const [], TeamMetric.points), isNull);
  });

  test('the worst and the best match', () {
    final teams = standings([
      form(1, 1, teleop: 10),
      form(1, 2, teleop: 35, driver: 2),
      form(1, 3, teleop: 20, driver: 5),
      form(2, 1, teleop: 40),
      form(2, 9, teleop: 400, level: 'pm'),
    ]);
    final one = teams.firstWhere((t) => t.teamNum == 1);
    final two = teams.firstWhere((t) => t.teamNum == 2);
    expect(matchRange(one, TeamMetric.teleopFuel), (10, 35));
    expect(matchRange(one, TeamMetric.points), (10, 35));
    expect(matchRange(one, TeamMetric.driver), (2, 5));
    expect(matchRange(one, TeamMetric.delivered), isNull);
    // One match, and a practice match that does not count.
    expect(matchRange(two, TeamMetric.teleopFuel), (40, 40));
  });

  test('the average of a team needs two forms', () {
    final teams = standings([
      form(1, 1, auto: 2, teleop: 10, driver: 4, delivered: 5),
      form(1, 2, auto: 4, teleop: 20, driver: 3),
      form(2, 1, teleop: 40, driver: 5),
      // Two scouts in one match: the middle of what they saw.
      form(3, 1, teleop: 10),
      form(3, 1, teleop: 20, scout: 'Noa'),
    ]);
    TeamStandingSummary team(int n) => teams.firstWhere((t) => t.teamNum == n);
    expect(teamAverage(team(1), question('driver')), 3.5);
    expect(teamAverage(team(1), question('shot')), 18);
    expect(teamAverage(team(1), question('shot'), autoPeriod), 3);
    expect(teamAverage(team(1), question('delivered')), 5);
    // Not a number or a rating.
    expect(teamAverage(team(1), question('climb')), isNull);
    expect(teamAverage(team(1), question('notes')), isNull);
    expect(teamAverage(team(2), question('driver')), isNull);
    expect(teamAverage(team(3), question('shot')), 15);
    expect(teamAverage(team(3), question('driver')), isNull);
  });
}
