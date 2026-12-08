import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/scouting_form_config.dart';
import 'package:frc_scouting_app/models/scouting_v4.dart';
import 'package:frc_scouting_app/models/super_scouting_v5.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/widgets/assigned_match_card.dart';
import 'package:frc_scouting_app/widgets/responsive_counter_pad.dart';

/// A form from before V1.4.7: the Transition and four shifts.
ScoutingV4Data shiftForm() {
  final transition = TeleopPhaseV4(active: true)
    ..scored = true
    ..ballsShot = 4
    ..collectSources = ['Neutral Zone'];
  final a1 = TeleopPhaseV4(active: true)
    ..scored = true
    ..ballsShot = 10
    ..collectSources = ['Alliance Zone']
    ..facedDefense = true
    ..defenseHandling = 2;
  final i1 = TeleopPhaseV4(active: false)..actions = ['Nothing'];
  final a2 = TeleopPhaseV4(active: true)
    ..scored = true
    ..ballsShot = 6
    ..facedDefense = true
    ..defenseHandling = 4;
  final i2 = TeleopPhaseV4(active: false)
    ..actions = ['Delivery', 'Defense']
    ..ballsDelivered = 7
    ..defenseEffectiveness = 5;
  return ScoutingV4Data(
    startZone: 'Hub',
    auto: AutoV4()
      ..moved = true
      ..ballsShot = 3
      ..climbed = true
      ..climbLevel = 'L1',
    transition: transition,
    phases: [a1, i1, a2, i2],
    endgame: EndgameV4()
      ..climbed = true
      ..climbLevel = 'L2',
  );
}

void main() {
  group('V1.4.7 additions', () {
    test('a typed counter value is a whole number from 0 to 9999', () {
      expect(ResponsiveCounterPad.parseTyped('37'), 37);
      expect(ResponsiveCounterPad.parseTyped(' 0 '), 0);
      expect(ResponsiveCounterPad.parseTyped('12000'), 9999);
      expect(ResponsiveCounterPad.parseTyped(''), isNull);
      expect(ResponsiveCounterPad.parseTyped('-3'), isNull);
      expect(ResponsiveCounterPad.parseTyped('4.5'), isNull);
    });

    test('fuel can be collected in the other alliance zone', () {
      expect(
        ScoutingFormConfig.collectSources,
        contains('Opponent Alliance Zone'),
      );
    });

    test('Super Scouting keeps its conclusions', () {
      final form = SuperV5Data()..conclusions = '  A good partner  ';
      final back = SuperV5Data.tryDecode(form.encode())!;
      expect(back.conclusions, 'A good partner');
      expect(back.detailRows((s) => s)['Conclusions'], 'A good partner');
      expect(
        back.legacyColumns()['DriverTechnique'],
        'Conclusions: A good partner',
      );
    });

    test('assigned matches in a row are one shift', () {
      expect(AssignedMatchesPage.shiftNumbers([]), isEmpty);
      expect(
        AssignedMatchesPage.shiftNumbers([0, 1, 2, 5, 6, 9]),
        [1, 1, 1, 2, 2, 3],
      );
    });

    test('a form with shifts opens with one Teleop step, same totals', () {
      final old = shiftForm();
      final combined = old.asCombined();
      expect(combined.combinedTeleop, isTrue);
      expect(combined.phases, hasLength(2));
      expect(combined.teleopBallsShot, old.teleopBallsShot);
      expect(combined.teleopBallsShot, 20);
      expect(combined.teleopBallsDelivered, old.teleopBallsDelivered);
      final active = combined.teleopActive;
      expect(active.collectSources, ['Alliance Zone', 'Neutral Zone']);
      expect(active.facedDefense, isTrue);
      expect(active.defenseHandling, 3);
      final inactive = combined.teleopInactive;
      expect(inactive.actions, ['Defense', 'Delivery']); // "Nothing" left out
      expect(inactive.defenseEffectiveness, 5);
      // A form that already has one Teleop step stays as it is.
      expect(identical(combined.asCombined(), combined), isTrue);
    });

    test('team points count fuel and climbs', () {
      final entry = ScoutingEntry.fromMap({
        'ID': 'x',
        'uniqueKey': 'x',
        'competition': 'c',
        'scouterId': 'a',
        'scouterName': 'a',
        'teamNum': 1937,
        'matchNum': 1,
        'matchLevel': 'qm',
        'v4Data': shiftForm().encode(),
      });
      final facts = FormFacts.of(entry);
      // 3 auto fuel + 20 teleop fuel + 15 auto climb + 20 (L2).
      expect(facts.points, 58);
      expect(facts.collectedFrom, {'Alliance Zone', 'Neutral Zone'});
      final standings = AnalyticsService.computeTeamStandings(
        competition: CompetitionInfo(
          id: 'c',
          name: 'Event',
          teams: [TeamInfo(number: 1937, name: 'Elysium', logoUrl: '')],
        ),
        scoutingEntries: [entry],
        superEntries: const [],
      );
      final team = standings.single;
      expect(team.compositeRating, 58);
      expect(team.climbRate, 1);
      expect(team.commonClimbLevel, 'L2');
      expect(team.collectRates['Opponent Alliance Zone'], 0);
      expect(team.collectRates['Alliance Zone'], 1);
    });
  });
}
