import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/pit_scouting_entry.dart';

import 'package:frc_scouting_app/models/scouting_form_config.dart';
import 'package:frc_scouting_app/models/scouting_v4.dart';
import 'package:frc_scouting_app/models/super_scouting_entry.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/models/super_scouting_v5.dart';
import 'package:frc_scouting_app/services/quals_generator.dart';
import 'package:frc_scouting_app/services/tba_service.dart';

List<int> teams(int n) => [for (var i = 0; i < n; i++) 1000 + i];

void main() {
  group('Quals generator', () {
    test('needs at least 12 teams', () {
      expect(
        () => QualsGenerator().generate(teams(11)),
        throwsArgumentError,
      );
      expect(QualsGenerator().generate(teams(12)), isNotEmpty);
    });

    for (final n in [12, 13, 14, 17, 24, 31, 40]) {
      test('$n teams: every team plays exactly 10 counted matches', () {
        final schedule =
            QualsGenerator(random: Random(n)).generate(teams(n), attempts: 20);
        expect(schedule.length, QualsGenerator.matchCount(n));

        final counted = <int, int>{};
        var surrogateSlots = 0;
        for (final (index, match) in schedule.indexed) {
          expect(match.matchNumber, index + 1);
          expect(match.red.length, 3);
          expect(match.blue.length, 3);
          // nobody plays twice in the same match
          expect(match.teams.toSet().length, 6);
          for (final t in match.teams) {
            expect(teams(n), contains(t));
            if (!match.surrogates.contains(t)) {
              counted[t] = (counted[t] ?? 0) + 1;
            }
          }
          surrogateSlots += match.surrogates.length;
        }
        expect(counted.keys.toSet(), teams(n).toSet());
        expect(counted.values.toSet(), {10});
        expect(surrogateSlots, schedule.length * 6 - n * 10);
      });
    }

    test('teams are not scheduled back to back', () {
      final schedule =
          QualsGenerator(random: Random(7)).generate(teams(18), attempts: 30);
      final last = <int, int>{};
      var backToBack = 0;
      for (var m = 0; m < schedule.length; m++) {
        for (final t in schedule[m].teams) {
          if (last[t] == m - 1) backToBack++;
          last[t] = m;
        }
      }
      expect(backToBack, 0);
    });

    test('schedules are random', () {
      final a = QualsGenerator(random: Random(1)).generate(teams(20));
      final b = QualsGenerator(random: Random(2)).generate(teams(20));
      expect(
        a.map((m) => m.teams.join(',')).join('|'),
        isNot(b.map((m) => m.teams.join(',')).join('|')),
      );
    });
  });

  test('TBA match keeps generated surrogates through the cache', () {
    const match = TbaMatch(
      key: 'c_qm34',
      competitionKey: 'c',
      matchLevel: 'qm',
      matchNumber: 34,
      setNumber: 1,
      redTeams: [1, 2, 3],
      blueTeams: [4, 5, 6],
      scheduledAt: null,
      redScore: null,
      blueScore: null,
      surrogateTeams: [2, 6],
    );
    final copy = TbaMatch.fromJson(match.toJson());
    expect(copy.surrogateTeams, [2, 6]);
    expect(copy.allTeams, [1, 2, 3, 4, 5, 6]);
    expect(copy.title, 'Qualification 34');
  });

  test('super scouting reports are kept per match', () {
    expect(
      SuperScoutingEntry.buildUniqueKey(
        competition: 'C',
        teamNum: 1937,
        scouterId: 's',
      ),
      'SUPER_C_1937_s',
    );
    expect(
      SuperScoutingEntry.buildUniqueKey(
        competition: 'C',
        teamNum: 1937,
        scouterId: 's',
        matchNumber: 12,
      ),
      'SUPER_C_1937_s_qm_1_12',
    );

    final form = SuperV5Data()
      ..matchLevel = 'qm'
      ..matchSet = 1
      ..matchNumber = 12;
    final decoded = SuperV5Data.tryDecode(form.encode())!;
    expect(decoded.matchTitle, 'Qualification 12');

    final entry = SuperScoutingEntry(
      id: '1',
      uniqueKey: 'k',
      competition: 'C',
      scouterId: 's',
      scouterName: 'S',
      teamNum: 1937,
      auto: '',
      bps: '',
      shootingLimits: '',
      missPercent: '',
      intakeSpeed: '',
      robotCap: '',
      robotLimits: '',
      driverSkills: '',
      penalties: '',
      bumpSpeed: '',
      driverTechnique: '',
      defenceStyle: '',
      v5Data: form.encode(),
      durationSeconds: 60,
      createdAt: '2026-12-01T00:00:00Z',
    );
    expect(
      entry.isForMatch(matchLevel: 'qm', matchSet: 1, matchNumber: 12),
      isTrue,
    );
    expect(
      entry.isForMatch(matchLevel: 'qm', matchSet: 1, matchNumber: 13),
      isFalse,
    );
  });

  test('match form keeps the Transition phase, active defense and fouls', () {
    final transition = TeleopPhaseV4(active: true)
      ..scored = true
      ..ballsShot = 7
      ..defendedWhileActive = true
      ..defenseEffectiveness = 4;
    final data = ScoutingV4Data(
      startZone: 'Hub',
      auto: AutoV4()..allianceWon = false,
      transition: transition,
      phases: [
        TeleopPhaseV4(active: true)
          ..scored = true
          ..ballsShot = 5,
        TeleopPhaseV4(active: false),
        TeleopPhaseV4(active: true),
        TeleopPhaseV4(active: false),
      ],
      endgame: EndgameV4(),
      fouls: 'Yes',
      foulsNote: 'Pinned for too long',
    );
    final copy = ScoutingV4Data.tryDecode(data.encode())!;
    expect(copy.transition!.ballsShot, 7);
    expect(copy.transition!.defendedWhileActive, isTrue);
    // the Transition counts in the older numeric columns
    expect(copy.teleopBallsShot, 12);
    expect(copy.playedDefense, isTrue);
    expect(copy.defenseRating, 4);
    expect(copy.fouls, 'Yes');
    final rows = copy.detailRows((s) => s);
    expect(rows['Transition · Played defense'], 'Yes');
    expect(rows['Fouls · Description'], 'Pinned for too long');

    // A "No" answer drops the description.
    final none = ScoutingV4Data.fromJson(
      ScoutingV4Data(
        startZone: '',
        auto: AutoV4(),
        phases: const [],
        endgame: EndgameV4(),
        fouls: 'No',
        foulsNote: 'ignored',
      ).toJson(),
    );
    expect(none.foulsNote, '');
    expect(ScoutingFormConfig.foulAnswers, ['Yes', 'No', 'Unsure']);
    expect(ScoutingFormConfig.ballDeltas, [-10, -5, 5, 10]);
  });

  test('older match forms without a Transition still read', () {
    final old = ScoutingV4Data.tryDecode(
      '{"version":4,"startZone":"","auto":{},"phases":[],"endgame":{}}',
    )!;
    expect(old.transition, isNull);
    expect(old.fouls, '');
    expect(old.detailRows((s) => s).containsKey('Fouls'), isFalse);
  });

  test('assignments remember match scouting vs Super Scouting', () {
    const superAssignment = MatchAssignment(
      competitionId: 'C',
      matchLevel: 'qm',
      setNumber: 1,
      matchNumber: 4,
      teamNumber: 1937,
      kind: MatchAssignment.superScouting,
    );
    final copy = MatchAssignment.fromMap(superAssignment.toMap());
    expect(copy.isSuper, isTrue);
    expect(copy.teamNumber, 1937);
    // Rows from before the kind existed are match scouting.
    final legacy = MatchAssignment.fromMap({
      'competition_id': 'C',
      'match_level': 'qm',
      'set_number': 1,
      'match_number': 4,
      'team_number': 1937,
    });
    expect(legacy.isSuper, isFalse);
  });

  test('pit shooter type and transport mechanism are single choice', () {
    final byKey = {
      for (final f in PitScoutingV5Config.fields) f.key: f.kind,
    };
    expect(byKey['shooterType'], PitFieldKind.single);
    expect(byKey['conveyance'], PitFieldKind.single);
  });

  test('pit asks what kind of shooter once a shooter type is picked', () {
    final kind = PitScoutingV5Config.fields.firstWhere(
      (f) => f.key == 'shooterKind',
    );
    expect(kind.required, isFalse);
    expect(PitScoutingEntry.isAsked(kind, {}), isFalse);
    expect(PitScoutingEntry.isAsked(kind, {'shooterType': 'Double'}), isTrue);
    expect(PitScoutingEntry.isAsked(kind, {'shooterType': 'Turret'}), isTrue);
  });
}
