import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frc_scouting_app/models/pit_scouting_entry.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/scouting_form_config.dart';
import 'package:frc_scouting_app/models/scouting_v4.dart';
import 'package:frc_scouting_app/models/super_scouting_entry.dart';
import 'package:frc_scouting_app/models/super_scouting_v5.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/auth_screen.dart';
import 'package:frc_scouting_app/services/app_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/pit_scouting_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/pit_data_view.dart';
import 'package:frc_scouting_app/widgets/start_position_picker.dart';

void main() {
  test('dark mode changes in memory before saving the preference', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettingsService.instance;
    await settings.initialize();

    final save = settings.setDarkMode(true);
    expect(settings.isDarkMode, isTrue);
    await save;

    expect(
      (await SharedPreferences.getInstance()).getBool('elysium_dark_mode'),
      isTrue,
    );
    await settings.setDarkMode(false);
  });

  test('user model preserves team identity', () {
    const user = UserModel(
      id: 'user-1',
      name: 'Scout',
      role: 'Scouter',
      teamNumber: 1937,
      teamName: 'Elysium',
    );

    expect(UserModel.fromMap(user.toMap()).teamNumber, 1937);
    expect(UserModel.fromMap(user.toMap()).teamName, 'Elysium');
  });

  test('pit scouting unique key scopes team, competition and scouter', () {
    final key = PitScoutingEntry.buildUniqueKey(
      competition: 'DCMP',
      teamNum: 1690,
      scouterId: 'scouter-1',
    );

    expect(key, 'PIT_DCMP_1690_scouter-1');
  });

  test('scouting entry round-trips the V3 match fields and no-show state', () {
    final entry = ScoutingEntry(
      id: 'entry-1',
      uniqueKey: '2026isde1_1690_qf_1_2_scouter-1',
      competition: '2026isde1',
      scouterId: 'scouter-1',
      scouterName: 'Scout',
      teamNum: 1690,
      matchNum: 2,
      matchLevel: 'qf',
      matchSet: 1,
      startPos: '',
      exitPos: '',
      autoShoot: 0,
      autoIntake: 0,
      allianceCount: 0,
      neutralCount: 0,
      opponentCount: 0,
      teleopShoot: 0,
      teleopIntake: 0,
      robotShowed: false,
      autoCycles: 0,
      autoFuelsDelivered: 0,
      autoIntakeSpeed: 0,
      autoPerformance: 0,
      teleopCanShootMoving: false,
      teleopCycles: 0,
      teleopFuelsDelivered: 0,
      teleopIntakeSpeed: 0,
      teleopAccuracy: 0,
      teleopPerformance: 0,
      playedDefense: false,
      defenseRating: 0,
      dealtWithDefense: false,
      defenseResilience: 0,
      climbed: false,
      climbLevel: '',
      climbTimeSeconds: 0,
      doingDefence: 0,
      standDefence: 0,
      driverSkill: 0,
      notes: 'Robot did not show up.',
      durationSeconds: 60,
      createdAt: '2026-03-01T10:00:00.000Z',
      isSynced: false,
    );

    final restored = ScoutingEntry.fromMap(entry.toSqliteMap());
    expect(restored.robotShowed, isFalse);
    expect(restored.matchLevel, 'qf');
    expect(restored.matchSet, 1);
    expect(restored.notes, 'Robot did not show up.');
    expect(restored.autoPerformance, 0);
    expect(restored.toSupabaseMap()['robotShowed'], isFalse);

    final legacyMap = entry.toSqliteMap()
      ..remove('fuelCountsAreRanges');
    final legacy = ScoutingEntry.fromMap(legacyMap);
    expect(legacy.fuelCountsAreRanges, isFalse);
    expect(legacy.detailRows()['Autonomous fuels shot'], '0');

    final ranged = ScoutingEntry.fromMap({
      ...entry.toSqliteMap(),
      'fuelCountsAreRanges': 1,
      'autoShoot': 2,
    });
    expect(ranged.fuelCountsAreRanges, isTrue);
    expect(ranged.detailRows()['Autonomous fuels shot'], '50–74 fuels (50+).');
    expect(ranged.estimatedFuelValue(2), 62);
    expect(ranged.toSupabaseMap()['fuelCountsAreRanges'], isTrue);
  });

  test('fuel range bands match the requested examples', () {
    expect(ScoutingFormConfig.fuelDescription(0), contains('0–19'));
    expect(ScoutingFormConfig.fuelDescription(1), '20–49 fuels (20+).');
    expect(ScoutingFormConfig.fuelDescription(2), '50–74 fuels (50+).');
    expect(ScoutingFormConfig.fuelDescription(99), '250 or more fuels.');
  });

  test('match assignment matches event, level, set, and number', () {
    const assignment = MatchAssignment(
      competitionId: '2026isde1',
      matchLevel: 'qf',
      setNumber: 2,
      matchNumber: 1,
    );

    expect(
      assignment.matches(
        competitionId: '2026isde1',
        matchLevel: 'qf',
        setNumber: 2,
        matchNumber: 1,
      ),
      isTrue,
    );
    expect(
      assignment.matches(
        competitionId: '2026isde1',
        matchLevel: 'qm',
        setNumber: 2,
        matchNumber: 1,
      ),
      isFalse,
    );
  });

  test('TBA match parses qualification alliances and live scores', () {
    final match = TbaMatch.fromJson({
      'key': '2025isde1_qm14',
      'event_key': '2025isde1',
      'comp_level': 'qm',
      'match_number': 14,
      'set_number': 1,
      'alliances': {
        'red': {
          'team_keys': ['frc1937', 'frc1690'],
          'score': 120,
        },
        'blue': {
          'team_keys': ['frc1574', 'frc5987'],
          'score': 105,
        },
      },
    });

    expect(match.matchNumber, 14);
    expect(match.redTeams, [1937, 1690]);
    expect(match.blueTeams, [1574, 5987]);
    expect(match.redScore, 120);
    expect(match.blueScore, 105);
  });

  test('TBA unplayed match (score -1) has no score', () {
    final match = TbaMatch.fromJson({
      'key': '2027isde1_qm1',
      'event_key': '2027isde1',
      'comp_level': 'qm',
      'match_number': 1,
      'set_number': 1,
      'alliances': {
        'red': {
          'team_keys': ['frc1937'],
          'score': -1,
        },
        'blue': {
          'team_keys': ['frc1690'],
          'score': -1,
        },
      },
    });

    expect(match.redScore, isNull);
    expect(match.blueScore, isNull);
  });

  test('TBA schedule lists qualifications before playoffs', () {
    TbaMatch match(String level, int set, int number) => TbaMatch.fromJson({
          'key': '2027x_$level${set}m$number',
          'event_key': '2027x',
          'comp_level': level,
          'match_number': number,
          'set_number': set,
          'alliances': {
            'red': {'team_keys': <String>[], 'score': -1},
            'blue': {'team_keys': <String>[], 'score': -1},
          },
        });

    final list = [
      match('f', 1, 1),
      match('sf', 2, 1),
      match('qm', 1, 2),
      match('sf', 1, 1),
      match('qm', 1, 1),
    ]..sort(TbaMatch.compareSchedule);

    expect(list.map((e) => e.key).toList(), [
      '2027x_qm1m1',
      '2027x_qm1m2',
      '2027x_sf1m1',
      '2027x_sf2m1',
      '2027x_f1m1',
    ]);
  });

  test('TBA team keeps country and season avatar data for registration', () {
    final team = TbaTeam.fromJson({
      'key': 'frc1937',
      'nickname': 'Elysium',
      'country': 'Israel',
    });

    expect(team.number, 1937);
    expect(team.country, 'Israel');
    expect(team.logoUrl, contains('/avatar/2027/frc1937.png'));
    expect(TbaTeam.fromJson(team.toJson()).logoUrl, team.logoUrl);
    expect(
      TbaTeam.fromJson({'key': 'frc1690', 'name': 'Orbit Robotics'}).name,
      'Orbit Robotics',
    );
  });

  test(
    'TBA Israel district event exposes a selectable event key and label',
    () {
      final event = TbaEvent.fromJson({
        'key': '2027isde1',
        'name': 'ISR District Event #1',
        'city': 'Tel Aviv-Yafo',
      });

      expect(event.key, '2027isde1');
      expect(event.label, 'ISR District Event #1 — Tel Aviv-Yafo');
    },
  );

  test('TBA Israeli offseason event keeps country when cached', () {
    final event = TbaEvent.fromJson({
      'key': '2026isr',
      'name': 'ISR 2026 IOS',
      'city': 'Haifa',
      'country': 'Israel',
    });

    expect(TbaEvent.fromJson(event.toJson()).country, 'Israel');
    expect(event.label, 'ISR 2026 IOS — Haifa');
  });

  test(
    'Hebrew is the default and locale switching translates UI text',
    () async {
      SharedPreferences.setMockInitialValues({});
      await LocaleService.instance.initialize();

      expect(LocaleService.instance.isHebrew, isTrue);
      expect(LocaleService.instance.text('SIGN UP'), 'הרשמה');

      var changedImmediately = false;
      void listener() => changedImmediately = true;
      LocaleService.instance.addListener(listener);
      final switching = LocaleService.instance.setLocale(const Locale('en'));
      expect(changedImmediately, isTrue);
      await switching;
      LocaleService.instance.removeListener(listener);
      expect(LocaleService.instance.text('SIGN UP'), 'SIGN UP');

      await LocaleService.instance.setLocale(const Locale('he'));
      expect(LocaleService.instance.text('SIGN UP'), 'הרשמה');
    },
  );

  testWidgets(
    'registration can select a team manually when TBA is unavailable',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await LocaleService.instance.setLocale(const Locale('en'));
      await tester.binding.setSurfaceSize(const Size(900, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: AuthScreen()));
      final logoCenter = tester.getCenter(find.byType(ElysiumFullLogo));
      await tester.tap(find.byIcon(Icons.language_rounded));
      await tester.pump();
      // 'Log In' -> 'כניסה'
      expect(find.text('כניסה'), findsOneWidget);
      expect(tester.getCenter(find.byType(ElysiumFullLogo)), logoCenter);
      await tester.tap(find.byIcon(Icons.language_rounded));
      await tester.pump();
      expect(find.text('Log In'), findsOneWidget);

      await tester.tap(find.text('Create account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // V2.0: FRC or FTC first.
      expect(find.text('FRC or FTC?'), findsOneWidget);
      await tester.tap(find.text('FRC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Enter team manually'), findsOneWidget);
      await tester.tap(find.text('Enter team manually'));
      await tester.pumpAndSettle();
      // The search field is hidden while entering a team manually.
      await tester.enterText(find.byType(TextField).at(0), '1690');
      await tester.enterText(find.byType(TextField).at(1), 'Orbit');
      await tester.tap(find.text('Continue with this team'));
      await tester.pumpAndSettle();

      expect(find.text('What is your role?'), findsOneWidget);
      expect(find.text('1690 · Orbit'), findsOneWidget);
    },
  );

  testWidgets('pit data lists every team with its number of forms', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    PitScoutingEntry form(String id, String scouter, String auto) =>
        PitScoutingEntry(
          id: id,
          uniqueKey: 'PIT_2027isde1_1690_$scouter',
          competition: '2027isde1',
          scouterId: scouter,
          scouterName: scouter,
          teamNum: 1690,
          autonomousTypes: auto,
          strengths: 'Fast cycles',
          difficulties: '',
          defense: 'Plays no defense',
          otherNotes: '',
          durationSeconds: 60,
          createdAt: '2027-03-01T10:00:00.000Z',
        );

    PitScoutingService.instance.entries
      ..clear()
      ..addAll([
        form('a', 'dana', 'Two-piece auto'),
        form('b', 'omer', 'Leave only'),
      ]);
    addTearDown(PitScoutingService.instance.entries.clear);

    const competition = CompetitionInfo(
      id: '2027isde1',
      name: 'District 1',
      teams: [
        TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
        TeamInfo(number: 1574, name: 'MisCar', logoUrl: ''),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PitDataView(competition: competition)),
      ),
    );
    await tester.pumpAndSettle();

    // Every team of the competition is listed, with its form count.
    // (the number is shown in the title and inside the logo placeholder)
    expect(find.text('1690'), findsWidgets);
    expect(find.text('1574'), findsWidgets);
    expect(find.text('2 pit forms'), findsOneWidget);
    expect(find.text('No pit forms yet'), findsOneWidget);
    expect(find.text('1 of 2 teams scouted • 2 forms'), findsOneWidget);

    // Opening a team shows the data of all its forms.
    await tester.tap(find.text('1690').first);
    await tester.pumpAndSettle();
    expect(find.text('Two-piece auto'), findsOneWidget);
    expect(find.text('Leave only'), findsOneWidget);
  });

  group('Scouting form V4', () {
    ScoutingV4Data buildForm({required bool allianceWon}) {
      final active = [
        TeleopPhaseV4(active: true)
          ..scored = true
          ..ballsShot = 20
          ..facedDefense = true
          ..defenseHandling = 4,
        TeleopPhaseV4(active: true)
          ..scored = true
          ..ballsShot = 51,
      ];
      final inactive = [
        TeleopPhaseV4(active: false)
          ..actions = ['Defense']
          ..defenseEffectiveness = 4,
        TeleopPhaseV4(active: false)
          ..actions = ['Delivery']
          ..ballsDelivered = 21,
      ];
      var a = 0;
      var i = 0;
      return ScoutingV4Data(
        startZone: 'Hub',
        auto: AutoV4()
          ..moved = true
          ..cycles = 2
          ..ballsShot = 41
          ..climbed = true
          ..climbLevel = 'L2'
          ..allianceWon = allianceWon,
        phases: [
          for (final isActive
              in ScoutingV4Data.phaseOrder(allianceWon: allianceWon))
            isActive ? active[a++] : inactive[i++],
        ],
        endgame: EndgameV4()
          ..shot = true
          ..ballsShot = 7
          ..climbed = true
          ..climbLevel = 'L3',
      );
    }

    test('teleop order depends on the autonomous result', () {
      expect(ScoutingV4Data.phaseOrder(allianceWon: true),
          [false, true, false, true]);
      expect(ScoutingV4Data.phaseOrder(allianceWon: false),
          [true, false, true, false]);
      expect(buildForm(allianceWon: true).sequenceLabel,
          'Transition, Inactive, Active, Inactive, Active, Endgame');
      expect(buildForm(allianceWon: false).sequenceLabel,
          'Transition, Active, Inactive, Active, Inactive, Endgame');
    });

    test('form data round-trips through JSON and fills the legacy values', () {
      final form = buildForm(allianceWon: true);
      final back = ScoutingV4Data.tryDecode(form.encode())!;
      expect(back.encode(), form.encode());
      expect(back.autoBallsShot, 41);
      expect(back.teleopBallsShot, 20 + 51 + 7);
      expect(back.teleopBallsDelivered, 21);
      expect(back.playedDefense, isTrue);
      expect(back.defenseRating, 4);
      expect(back.facedDefense, isTrue);
      expect(back.endgameClimbLevel, 'L3');
      expect(ScoutingV4Data.tryDecode(''), isNull);
      expect(ScoutingV4Data.tryDecode('not json'), isNull);
    });

    test('answers hidden by a "No" are not stored', () {
      final auto = AutoV4()
        ..moved = false
        ..ballsShot = 99
        ..climbed = true;
      expect(auto.toJson()['ballsShot'], 0);
      expect(auto.toJson()['climbed'], isFalse);
    });

    test('scouting entry keeps the V4 data and shows it in the details', () {
      final form = buildForm(allianceWon: false);
      final entry = ScoutingEntry.fromMap({
        'ID': 'v4-1',
        'uniqueKey': 'k',
        'competition': '2027isde1',
        'scouterId': 's',
        'scouterName': 'Scout',
        'teamNum': 1937,
        'matchNum': 3,
        'v4Data': form.encode(),
      });
      expect(entry.isV4, isTrue);
      expect(entry.toSupabaseMap()['v4Data'], form.encode());
      // V1.4.7: forms with shifts are shown with one Teleop step.
      expect(entry.detailRows()['Teleop · Hub active · Scored'], 'Yes');
      expect(entry.detailRows()['Endgame · Climb level'], 'L3');
      expect(
        ScoutingEntry.fromMap({'ID': 'old', 'uniqueKey': 'k2'}).isV4,
        isFalse,
      );
    });

    test('tapping the field image picks the labelled zone', () {
      StartZone? at(double x, double y) =>
          StartPositionPicker.zoneAt(Offset(x, y));
      expect(at(150, 200)?.name, 'Right Trench');
      expect(at(290, 500)?.name, 'Right Bump');
      expect(at(290, 760)?.name, 'Hub');
      expect(at(290, 1020)?.name, 'Left Bump');
      expect(at(150, 1300)?.name, 'Left Trench');
      expect(at(700, 700), isNull); // empty part of the field
    });

    test('Hebrew uses the requested wording', () async {
      SharedPreferences.setMockInitialValues({});
      await LocaleService.instance.setLocale(const Locale('he'));
      final he = LocaleService.instance;
      expect(he.text('Qualification 5'), 'קוואל 5');
      expect(he.text('How many cycles did the robot do?'),
          'כמה סייקלים הרובוט ביצע?');
      expect(he.text('3 fuels'), '3 Fuel');
      expect(he.text('Phase 2 · Active · Balls shot'),
          'שיפט 2 · פעיל · Fuel שנורו');
      expect(he.text('Endgame · Climb level'), 'אנדגיים · רמת טיפוס');
    });
  });

  group('Fixes & Changes V5', () {
    test('an assignment keeps the robot the scouter has to watch', () {
      const assignment = MatchAssignment(
        competitionId: '2027isde1',
        matchLevel: 'qm',
        setNumber: 1,
        matchNumber: 2,
        teamNumber: 7845,
      );
      expect(assignment.hasTeam, isTrue);
      final back = MatchAssignment.fromMap(assignment.toMap());
      expect(back.teamNumber, 7845);
      // Older assignments only named the match.
      final legacy = MatchAssignment.fromMap({
        'competition_id': '2027isde1',
        'match_level': 'qm',
        'set_number': 1,
        'match_number': 3,
      });
      expect(legacy.teamNumber, 0);
      expect(legacy.hasTeam, isFalse);
    });

    test('Super Scouting V5 round-trips and fills the older columns', () {
      final form = SuperV5Data()
        ..shooting = true
        ..bps = 4
        ..accuracy = 2
        ..climbing = true
        ..climbLevel = 'L2'
        ..containerEmptied = 3
        ..broke = true
        ..brokeNote = 'Intake chain snapped.';
      final back = SuperV5Data.tryDecode(form.encode())!;
      expect(back.encode(), form.encode());
      final legacy = back.legacyColumns();
      expect(legacy['bps'], startsWith('12.5'));
      expect(legacy['missPercent'], startsWith('70%'));
      expect(legacy['climbCapability'], 'Yes, L2');
      // Answers hidden behind a "No" are not stored.
      expect(SuperV5Data().toJson()['bps'], 0);
      expect(SuperV5Data.tryDecode(''), isNull);
    });

    test('a Super Scouting report shows the V5 answers in the details', () {
      final form = SuperV5Data()
        ..shooting = true
        ..bps = 3;
      final entry = SuperScoutingEntry.fromMap({
        'ID': 's1',
        'uniqueKey': 'k',
        'competition': '2027isde1',
        'scouterId': 'u',
        'scouterName': 'Scout',
        'teamNum': 1937,
        'v5Data': form.encode(),
      });
      expect(entry.toSupabaseMap()['v5Data'], form.encode());
      expect(entry.detailRows()['Shooting'], 'Yes');
      expect(entry.detailRows().containsKey('Shooting rate (BPS)'), isTrue);
    });

    test('a pit form keeps its short paragraphs', () {
      final answers = {
        'ballsInContainer': '40, loaded from the top',
        'bps': '8 sustained',
        'climbing': 'L1 and L2',
      };
      final entry = PitScoutingEntry.fromMap({
        'id': 'p1',
        'uniqueKey': 'k',
        'competition': '2027isde1',
        'scouterId': 'u',
        'scouterName': 'Scout',
        'teamNum': 1937,
        'v5Data': PitScoutingEntry.encodeV5(answers),
      });
      expect(entry.v5Fields!['bps'], '8 sustained');
      expect(entry.v5Fields!['autonomous'], '');
      expect(entry.detailRows()['BPS (balls per second)'], '8 sustained');
      expect(entry.toSupabaseMap()['v5Data'], entry.v5Data);
      // Forms from older versions have no V5 answers.
      expect(
        PitScoutingEntry.fromMap({'id': 'old', 'uniqueKey': 'k2'}).v5Fields,
        isNull,
      );
    });

    test('pit form: swerve type is only kept for a swerve drive', () {
      Map<String, String> read(String drive) => PitScoutingEntry.fromMap({
            'id': 'p',
            'uniqueKey': 'k',
            'v5Data': PitScoutingEntry.encodeV5({
              'driveType': drive,
              'swerveType': 'MK4i',
              'driveMotors': 'Kraken, NEO',
              'climbing': 'L1, L2',
              'crossBump': 'Yes',
            }),
          }).v5Fields!;
      expect(read('Tank')['swerveType'], '');
      expect(read('Swerve')['swerveType'], 'MK4i');
      final tank = PitScoutingEntry.fromMap({
        'id': 'p',
        'uniqueKey': 'k',
        'v5Data': PitScoutingEntry.encodeV5({'driveType': 'Tank'}),
      });
      expect(tank.detailRows().containsKey('Which swerve type?'), isFalse);
      expect(tank.detailRows()['Drive type'], 'Tank');
    });

    test('every season in the pickers is one the TBA proxy allows', () {
      expect(CompetitionRepository.seasons, [2026, 2027]);
    });

    test('the official ranking is read with the columns TBA reports', () {
      final rankings = TbaRankings.fromJson({
        'rankings': [
          {
            'rank': 2,
            'team_key': 'frc1937',
            'dq': 0,
            'matches_played': 6,
            'record': {'wins': 4, 'losses': 2, 'ties': 0},
            'sort_orders': [2.5, 30.25],
            'extra_stats': [15],
          },
          {
            'rank': 1,
            'team_key': 'frc254',
            'dq': 1,
            'matches_played': 6,
            'record': {'wins': 6, 'losses': 0, 'ties': 0},
            'sort_orders': [3.0, 41.5],
            'extra_stats': [18],
          },
        ],
        'sort_order_info': [
          {'name': 'Ranking Score', 'precision': 2},
          {'name': 'Avg Match', 'precision': 2},
        ],
        'extra_stats_info': [
          {'name': 'Total Ranking Points', 'precision': 0},
        ],
      });
      expect(rankings.sortColumns, ['Ranking Score', 'Avg Match']);
      expect(rankings.extraColumns, ['Total Ranking Points']);
      expect(rankings.rows.first.teamNumber, 254); // sorted by rank
      expect(rankings.rows.first.sortValues, ['3.00', '41.50']);
      expect(rankings.rows.last.record, '4-2-0');
      expect(rankings.rows.last.extraValues, ['15']);
    });

    test('Hebrew has the V5 wording', () async {
      SharedPreferences.setMockInitialValues({});
      await LocaleService.instance.setLocale(const Locale('he'));
      final he = LocaleService.instance;
      expect(he.text('Quals 2'), 'קוואל 2');
      expect(he.text('Official data'), 'נתונים רשמיים');
      expect(he.text('Scouting data'), 'נתוני סקאוטינג');
      expect(he.text('Home'), 'בית');
      expect(
        he.text('Does the robot shoot?'),
        'האם הרובוט יורה?',
      );
    });
  });
}
