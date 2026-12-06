import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/scouting_v4.dart';
import 'package:frc_scouting_app/models/super_scouting_v5.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_clock.dart';
import 'package:frc_scouting_app/services/nexus_service.dart';
import 'package:frc_scouting_app/widgets/data_export_sheet.dart';

void main() {
  group('match clock', () {
    test('lasts 2:40 and moves through the periods', () {
      expect(MatchClock.totalSeconds, 160);
      Duration s(int v) => Duration(seconds: v);
      expect(MatchClock.stepAt(s(0)), 1); // Autonomous
      expect(MatchClock.stepAt(s(19)), 1);
      expect(MatchClock.stepAt(s(20)), 2); // Transition
      expect(MatchClock.stepAt(s(30)), 3); // Phase 1
      expect(MatchClock.stepAt(s(55)), 4);
      expect(MatchClock.stepAt(s(80)), 5);
      expect(MatchClock.stepAt(s(105)), 6); // Phase 4
      expect(MatchClock.stepAt(s(130)), 7); // Endgame
      expect(MatchClock.stepAt(s(200)), 7);
      expect(MatchClock.format(MatchClock.remaining(s(0))), '2:40');
      expect(MatchClock.format(MatchClock.periodRemaining(s(25))), '0:05');
      expect(MatchClock.isOver(s(160)), isTrue);
      expect(MatchClock.remaining(s(170)), Duration.zero);
    });
  });

  group('Nexus', () {
    test('reads match labels', () {
      expect(NexusMatch.parseLabel('Qualification 12'), ('qm', 1, 12));
      expect(NexusMatch.parseLabel('Qualification 24 Replay'), ('qm', 1, 24));
      expect(NexusMatch.parseLabel('Playoff 8'), ('sf', 8, 1));
      expect(NexusMatch.parseLabel('Final 2'), ('f', 1, 2));
      // V1.4.1: practice matches are read too.
      expect(NexusMatch.parseLabel('Practice 4'), ('pm', 1, 4));
    });

    test('reads the start time and status', () {
      final match = NexusMatch.fromJson({
        'label': 'Qualification 3',
        'status': 'On deck',
        'redTeams': ['1937', '2', '3'],
        'blueTeams': ['4', '5', '6'],
        'times': {
          'estimatedStartTime': 1716593362045,
          'scheduledStartTime': 1716593000000,
        },
      })!;
      expect(match.startTime!.millisecondsSinceEpoch, 1716593362045);
      expect(
        NexusMatch.fromJson({
          'label': 'Qualification 4',
          'times': {'scheduledStartTime': 1716593000000},
        })!.startTime!.millisecondsSinceEpoch,
        1716593000000,
      );
      expect(match.matches('qm', 1, 3), isTrue);
      expect(match.isOnFieldOrDeck, isTrue);
      expect(match.estimatedStartTime!.millisecondsSinceEpoch, 1716593362045);
      expect(NexusMatch.fromJson({'label': 'Practice 1'})?.matchLevel, 'pm');
      expect(NexusMatch.fromJson({'label': 'Opening ceremony'}), isNull);
    });
  });

  group('Inactive phase', () {
    test('several actions can be picked, Nothing stands alone', () {
      final phase = TeleopPhaseV4(active: false)
        ..toggleAction('Defense')
        ..toggleAction('Collected balls');
      expect(phase.actions, ['Defense', 'Collected balls']);
      expect(phase.playedDefense, isTrue);
      phase.toggleAction('Nothing');
      expect(phase.actions, ['Nothing']);
      phase.toggleAction('Delivery');
      expect(phase.actions, ['Delivery']);
      expect(phase.delivered, isTrue);
    });

    test('round-trips and still reads forms with one action', () {
      final phase = TeleopPhaseV4(active: false)
        ..actions = ['Defense', 'Delivery']
        ..ballsDelivered = 7;
      final back = TeleopPhaseV4.fromJson(phase.toJson());
      expect(back.actions, ['Defense', 'Delivery']);
      expect(back.ballsDelivered, 7);
      final old = TeleopPhaseV4.fromJson({'type': 'Inactive', 'action': 'Defense'});
      expect(old.actions, ['Defense']);
    });
  });

  group('Super Scouting', () {
    test('questions can be skipped', () {
      final form = SuperV5Data();
      final back = SuperV5Data.tryDecode(form.encode())!;
      expect(back.shooting, isNull);
      expect(back.driving, isNull);
      expect(back.broke, isNull);
      expect(back.detailRows((t) => t), containsPair('Times the container was emptied', '0'));
      // V1.4: a skipped question is listed empty (shown as "Left blank").
      expect(back.detailRows((t) => t), containsPair('Shooting', ''));
      expect(back.legacyColumns()['climbCapability'], '');
    });

    test('older reports keep their answers', () {
      final old = SuperV5Data.fromJson({
        'version': 5,
        'shooting': false,
        'collectionSpeed': 4,
        'driving': 3,
      });
      expect(old.shooting, isFalse);
      expect(old.broke, isFalse);
      expect(old.collectionSpeed, 4);
      expect(old.driving, 3);
    });

    test('a turret robot is not asked about emptying its container', () {
      final form = SuperV5Data()
        ..shooterType = 'Turret'
        ..containerEmptied = 4
        ..collectionTechnique = 'Drives through the balls';
      expect(form.toJson()['containerEmptied'], 0);
      final rows = form.detailRows((t) => t);
      expect(rows.containsKey('Times the container was emptied'), isFalse);
      expect(rows['Shooter'], 'Turret');
      expect(rows['Collection technique'], 'Drives through the balls');
    });
  });

  group('data', () {
    ScoutingEntry form(int team, {String competition = 'c'}) =>
        ScoutingEntry.fromMap({
          'ID': '$team-$competition',
          'uniqueKey': '$team-$competition',
          'competition': competition,
          'scouterId': 'u',
          'scouterName': 'Scout',
          'teamNum': team,
          'matchNum': 1,
        });

    test('only teams with match forms are listed', () {
      final competition = CompetitionInfo(
        id: 'c',
        name: 'Event',
        teams: [
          for (final n in [1937, 2, 3])
            TeamInfo(number: n, name: '$n', logoUrl: ''),
        ],
      );
      final standings = AnalyticsService.computeTeamStandings(
        competition: competition,
        scoutingEntries: [form(1937), form(2, competition: 'other')],
        superEntries: const [],
      );
      expect(standings.map((t) => t.teamNum), [1937]);
    });

    test('the export has only the chosen fields', () {
      final rows = [
        {'Team': '1937', 'Notes': 'Fast, accurate', 'Synced': 'Yes'},
        {'Team': '2', 'Notes': 'said "hi"'},
      ];
      expect(DataExport.fields(rows), ['Team', 'Notes']);
      final csv = DataExport.csv(rows, ['Team', 'Notes'], (t) => t);
      expect(
        csv,
        'Team,Notes\r\n1937,"Fast, accurate"\r\n2,"said ""hi"""\r\n',
      );
    });
  });

  test('Hebrew has the V1.3.0 wording', () async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('he'));
    final t = LocaleService.instance.text;
    expect(t('Scout Ratings'), 'דירוג סקאוטרים');
    expect(t('Collection technique'), 'טכניקת איסוף');
    expect(t('All teams'), 'כל הקבוצות');
    expect(t('Matches 3 • Driver 7.5/10'), 'משחקים 3 • נהג 7.5/10');
    await LocaleService.instance.setLocale(const Locale('en'));
  });
}
