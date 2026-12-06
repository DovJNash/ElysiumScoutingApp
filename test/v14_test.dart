import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/super_scouting_entry.dart';
import 'package:frc_scouting_app/models/super_scouting_v5.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match13_service.dart';
import 'package:frc_scouting_app/widgets/entry_detail_dialog.dart';
import 'package:frc_scouting_app/widgets/scout_match_picker.dart';
import 'package:frc_scouting_app/widgets/super_scouting_page.dart';

void main() {
  group('match13', () {
    test('reads match predictions by match key', () {
      final predictions = Match13Service.parsePredictions({
        'matches': [
          {
            'key': '2026isde1_qm12',
            'pred': {'winProb': 0.68, 'redScore': 158.4, 'blueScore': 117.2},
          },
          {'key': '2026isde1_qm13', 'pred': null},
          'junk',
        ],
      });
      expect(predictions.keys, ['2026isde1_qm12']);
      final p = predictions['2026isde1_qm12']!;
      expect(p.summary, 'Red 68% · 158–117');
      expect(
        const Match13Prediction(redWinProb: 0.2, redScore: 90, blueScore: 120)
            .summary,
        'Blue 80% · 90–120',
      );
      expect(Match13Service.parsePredictions(null), isEmpty);
    });

    test('reads team ratings with the event simulation, best first', () {
      final teams = Match13Service.parseTeams(
        {
          'teams': [
            {'teamNumber': 1937, 'xpEnd': 40.5, 'xAuto': 10, 'xTele': 25, 'xEnd': 5.5, 'xpStart': 38},
            {'teamNumber': 5990, 'xpEnd': 52.0, 'xAuto': 12, 'xTele': 30, 'xEnd': 10},
          ],
        },
        {
          'teams': [
            {'teamNumber': 1937, 'meanRank': 4.2, 'p5': 1, 'p95': 9},
          ],
        },
      );
      expect(teams.map((t) => t.team), [5990, 1937]);
      expect(teams.last.simRank, 4.2);
      expect(teams.last.simRankWorst, 9);
      expect(teams.last.xpStart, 38);
      expect(teams.first.simRank, isNull);
      expect(Match13Service.parseTeams(null, null), isEmpty);
    });

    test('only Israeli events are sent to match13', () {
      expect(Match13Service.supports('2026isde1'), isTrue);
      expect(Match13Service.supports('2026iscmp'), isTrue);
      expect(Match13Service.supports('2026casj'), isFalse);
      expect(Match13Service.supports('custom_123'), isFalse);
    });
  });

  group('Super Scouting V1.4', () {
    test('fouls and the new notes survive a round trip', () {
      final data = SuperV5Data()
        ..defenseNotes = 'Blocks the Hub well'
        ..drivingNotes = 'Smooth'
        ..fouls = 'Yes'
        ..foulsNote = 'Pinning';
      final back = SuperV5Data.fromJson(data.toJson());
      expect(back.defenseNotes, 'Blocks the Hub well');
      expect(back.drivingNotes, 'Smooth');
      expect(back.fouls, 'Yes');
      expect(back.committedFouls, isTrue);
      expect(back.foulsNote, 'Pinning');
    });

    test('every question is listed, skipped ones empty', () {
      final rows = SuperV5Data().detailRows((s) => s);
      expect(rows['Shooting'], '');
      expect(rows['Driving'], '');
      expect(rows['Fouls'], '');
      expect(rows['Defense notes'], '');
      expect(rows.containsKey('Fouls · Description'), isFalse);
    });

    test('blank answers are recognised', () {
      expect(isBlankAnswer(''), isTrue);
      expect(isBlankAnswer('  '), isTrue);
      expect(isBlankAnswer('-'), isTrue);
      expect(isBlankAnswer('No'), isFalse);
    });
  });

  testWidgets('the scout picks how to choose a match', (tester) async {
    ScoutPickMode? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScoutModeSwitch(
          mode: ScoutPickMode.assigned,
          onChanged: (m) => picked = m,
        ),
      ),
    ));
    final t = LocaleService.instance.text;
    expect(find.text(t('Assigned')), findsOneWidget);
    expect(find.text(t('By match')), findsOneWidget);
    await tester.tap(find.text(t('By team')));
    await tester.pump();
    expect(picked, ScoutPickMode.byTeam);
  });

  testWidgets('a Leader sees a Super report as it was filled in', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final data = SuperV5Data()
      ..matchLevel = 'qm'
      ..matchNumber = 12
      ..drivingNotes = 'Very smooth driver'
      ..fouls = 'No';
    final entry = SuperScoutingEntry(
      id: 'x1',
      uniqueKey: 'k1',
      competition: '2026isde1',
      scouterId: 'u1',
      scouterName: 'Noa',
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
      v5Data: data.encode(),
      durationSeconds: 0,
      createdAt: '2026-03-10T10:30:00',
    );
    await tester.pumpWidget(MaterialApp(
      home: SuperScoutingPage(
        competition: const CompetitionInfo(id: '2026isde1', name: 'ISR 1', teams: []),
        review: entry,
        canEdit: true,
      ),
    ));
    await tester.pump();
    final t = LocaleService.instance.text;
    expect(find.textContaining('Noa'), findsOneWidget);
    expect(find.text('Very smooth driver'), findsOneWidget);
    expect(find.text(t('Left blank')), findsWidgets);
    expect(find.text(t('Save changes')), findsNothing);
    await tester.tap(find.text(t('Edit')));
    await tester.pump();
    expect(find.text(t('Save changes')), findsOneWidget);
  });
}
